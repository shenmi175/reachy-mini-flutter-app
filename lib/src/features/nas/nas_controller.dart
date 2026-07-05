import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/endpoints/endpoint_catalog.dart';
import '../../services/http/reachy_http_client.dart';
import '../../services/operations/agent_operation_coordinator.dart';
import 'nas_models.dart';

class NasState {
  const NasState({
    required this.refreshing,
    required this.busy,
    this.config,
    this.status,
    this.discovery,
    this.testResult,
    this.configResult,
    this.statusResult,
    this.operationResult,
    this.lastUpdated,
    this.errorMessage,
    this.testConfigSignature,
  });

  factory NasState.initial() {
    return const NasState(refreshing: false, busy: false);
  }

  final bool refreshing;
  final bool busy;
  final NasConfig? config;
  final NasStatus? status;
  final NasStatus? discovery;
  final NasTestResult? testResult;
  final ApiResult<Object?>? configResult;
  final ApiResult<Object?>? statusResult;
  final ApiResult<Object?>? operationResult;
  final DateTime? lastUpdated;
  final String? errorMessage;
  final String? testConfigSignature;

  NasConfig get effectiveConfig =>
      config ?? status?.config ?? NasConfig.defaults();

  bool hasValidTestFor(NasConfig config, bool mounted) {
    return mounted &&
        testResult?.ok == true &&
        testConfigSignature == config.signature;
  }

  NasState copyWith({
    bool? refreshing,
    bool? busy,
    NasConfig? config,
    NasStatus? status,
    NasStatus? discovery,
    NasTestResult? testResult,
    ApiResult<Object?>? configResult,
    ApiResult<Object?>? statusResult,
    ApiResult<Object?>? operationResult,
    DateTime? lastUpdated,
    String? errorMessage,
    String? testConfigSignature,
    bool clearError = false,
    bool clearTestResult = false,
  }) {
    return NasState(
      refreshing: refreshing ?? this.refreshing,
      busy: busy ?? this.busy,
      config: config ?? this.config,
      status: status ?? this.status,
      discovery: discovery ?? this.discovery,
      testResult: clearTestResult ? null : testResult ?? this.testResult,
      configResult: configResult ?? this.configResult,
      statusResult: statusResult ?? this.statusResult,
      operationResult: operationResult ?? this.operationResult,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      testConfigSignature: clearTestResult
          ? null
          : testConfigSignature ?? this.testConfigSignature,
    );
  }
}

class NasController extends ChangeNotifier {
  NasController({
    required this.httpClient,
    required this.eventLog,
    AgentOperationCoordinator? operationCoordinator,
  }) : operationCoordinator =
           operationCoordinator ??
           AgentOperationCoordinator(
             httpClient: httpClient,
             eventLog: eventLog,
           );

  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  final AgentOperationCoordinator operationCoordinator;
  bool _disposed = false;
  NasState _state = NasState.initial();

  NasState get state => _state;

  Future<void> refresh(AppConfig config) async {
    if (_disposed || _state.refreshing) return;
    _setState(_state.copyWith(refreshing: true, clearError: true));
    final configSpec = endpointById('agent.nas_config');
    final statusSpec = endpointById('agent.nas_status');
    final results = await Future.wait([
      httpClient.requestEndpoint(
        config,
        configSpec,
        timeout: const Duration(seconds: 5),
      ),
      httpClient.requestEndpoint(
        config,
        statusSpec,
        timeout: const Duration(seconds: 8),
      ),
    ]);
    if (_disposed) return;
    final parsedConfig = _parseConfig(results[0]);
    final parsedStatus = _parseStatus(results[1]);
    _logStatus(results[1], parsedStatus);
    _setState(
      _state.copyWith(
        refreshing: false,
        config: parsedConfig,
        status: parsedStatus,
        configResult: results[0],
        statusResult: results[1],
        lastUpdated: DateTime.now(),
        errorMessage: _errorLabel(results[0]) ?? _errorLabel(results[1]),
        clearTestResult: _shouldClearTest(parsedStatus),
      ),
    );
  }

  Future<bool> updateConfig(AppConfig appConfig, NasConfig nasConfig) async {
    return _operation(
      appConfig,
      'agent.nas_config_update',
      body: nasConfig.toJson(),
      operationLabel: 'NAS config',
      successMessage: 'NAS config saved',
      onSuccess: (data) {
        final config = _parseConfigData(data);
        if (config != null) {
          _setState(
            _state.copyWith(
              config: config,
              clearTestResult: config.signature != _state.testConfigSignature,
            ),
          );
        }
      },
    );
  }

  Future<void> discoverWithConfig(
    AppConfig appConfig,
    NasConfig nasConfig,
  ) async {
    final saved = await updateConfig(appConfig, nasConfig);
    if (saved) await discover(appConfig);
  }

  Future<void> discover(AppConfig config) async {
    await _operation(
      config,
      'agent.nas_discover',
      operationLabel: 'NAS discovery',
      successMessage: 'NAS discovery completed',
      onSuccess: (data) {
        final status = _parseStatusData(data);
        if (status != null) {
          _setState(
            _state.copyWith(
              discovery: status,
              status: status,
              clearTestResult: _shouldClearTest(status),
            ),
          );
        }
      },
    );
  }

  Future<void> mountWithConfig(AppConfig appConfig, NasConfig nasConfig) async {
    final saved = await updateConfig(appConfig, nasConfig);
    if (saved) await mount(appConfig);
  }

  Future<void> mount(AppConfig config) async {
    await _operation(
      config,
      'agent.nas_mount',
      operationLabel: 'NAS mount',
      successMessage: 'NAS mount completed',
      onSuccess: (data) {
        final status = _parseStatusData(data);
        if (status != null) {
          _setState(
            _state.copyWith(
              status: status,
              clearTestResult: _shouldClearTest(status),
            ),
          );
        }
      },
    );
  }

  Future<void> unmount(AppConfig config) async {
    await _operation(
      config,
      'agent.nas_unmount',
      operationLabel: 'NAS unmount',
      successMessage: 'NAS unmount completed',
      onSuccess: (data) {
        final status = _parseStatusData(data);
        if (status != null) {
          _setState(
            _state.copyWith(
              status: status,
              clearTestResult: _shouldClearTest(status),
            ),
          );
        }
      },
    );
  }

  Future<void> readWriteTest(AppConfig config) async {
    await _operation(
      config,
      'agent.nas_test',
      operationLabel: 'NAS read/write test',
      successMessage: 'NAS read/write test passed',
      onSuccess: (data) {
        final test = _parseTestData(data);
        if (test != null) {
          final signature =
              (_state.status?.config ?? _state.effectiveConfig).signature;
          _setState(
            _state.copyWith(testResult: test, testConfigSignature: signature),
          );
        }
      },
    );
  }

  Future<bool> _operation(
    AppConfig config,
    String endpointId, {
    Object? body,
    required String operationLabel,
    required String successMessage,
    void Function(Map<String, Object?> data)? onSuccess,
  }) async {
    if (_disposed || _state.busy) return false;
    _setState(_state.copyWith(busy: true, clearError: true));
    final result = await httpClient.requestEndpoint(
      config,
      endpointById(endpointId),
      body: body,
      timeout: const Duration(seconds: 45),
    );
    if (_disposed) return false;
    var finalResult = result;
    final outcome = await operationCoordinator.resolve(
      config: config,
      initialResponse: result,
      timeout: const Duration(seconds: 60),
      label: operationLabel,
      tags: const ['nas'],
    );
    if (_disposed) return false;
    finalResult = outcome.response;
    var envelope = NasEnvelope.fromResult(finalResult);
    if (outcome.fromOperation) {
      if (outcome.succeeded) {
        var data = outcome.resultData;
        if (data == null && _needsStatusFallback(endpointId)) {
          data = await _fetchStatusData(config);
        }
        envelope = NasEnvelope(ok: true, data: data);
      } else {
        envelope = NasEnvelope(ok: false, errorMessage: outcome.errorLabel);
      }
    }
    if (envelope.ok) {
      final data = envelope.data;
      if (data != null) onSuccess?.call(data);
    }
    _setState(
      _state.copyWith(
        busy: false,
        operationResult: finalResult,
        lastUpdated: DateTime.now(),
        errorMessage: envelope.ok
            ? null
            : envelope.errorCode ?? envelope.errorMessage ?? finalResult.error,
      ),
    );
    return envelope.ok;
  }

  Future<Map<String, Object?>?> _fetchStatusData(AppConfig config) async {
    final statusResult = await httpClient.requestEndpoint(
      config,
      endpointById('agent.nas_status'),
      timeout: const Duration(seconds: 8),
    );
    if (_disposed) return null;
    final status = _parseStatus(statusResult);
    _logStatus(statusResult, status);
    _setState(
      _state.copyWith(
        statusResult: statusResult,
        status: status ?? _state.status,
        lastUpdated: DateTime.now(),
      ),
    );
    return NasEnvelope.fromResult(statusResult).data;
  }

  bool _needsStatusFallback(String endpointId) {
    return endpointId == 'agent.nas_mount' || endpointId == 'agent.nas_unmount';
  }

  NasConfig? _parseConfig(ApiResult<Object?> result) {
    final envelope = NasEnvelope.fromResult(result);
    return envelope.data == null ? null : NasConfig.fromJson(envelope.data!);
  }

  NasStatus? _parseStatus(ApiResult<Object?> result) {
    final envelope = NasEnvelope.fromResult(result);
    return envelope.data == null ? null : NasStatus.fromJson(envelope.data!);
  }

  NasConfig? _parseConfigData(Map<String, Object?> data) {
    return NasConfig.fromJson(data);
  }

  NasStatus? _parseStatusData(Map<String, Object?> data) {
    return NasStatus.fromJson(data);
  }

  NasTestResult? _parseTestData(Map<String, Object?> data) {
    return NasTestResult.fromJson(data);
  }

  void _logStatus(ApiResult<Object?> result, NasStatus? status) {
    if (!result.ok) {
      eventLog.warn(
        'NAS status request failed: ${result.error ?? result.status ?? 'unknown'}',
        tags: const ['nas'],
        details: {'status': result.status, 'error': result.error},
      );
      return;
    }
    final error = status?.primaryError;
    if (error != null) {
      eventLog.warn(
        'NAS status blocked: ${error.code}',
        tags: const ['nas'],
        details: {'message': error.message, 'detail': error.detail},
      );
    }
  }

  String? _errorLabel(ApiResult<Object?> result) {
    final envelope = NasEnvelope.fromResult(result);
    if (!envelope.ok) {
      return envelope.errorCode ?? envelope.errorMessage ?? result.error;
    }
    return null;
  }

  bool _shouldClearTest(NasStatus? status) {
    if (status == null || !status.mounted) return true;
    final signature = _state.testConfigSignature;
    return signature != null && signature != status.config.signature;
  }

  void _setState(NasState next) {
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
