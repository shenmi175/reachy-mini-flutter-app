import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import 'edge_service_recovery.dart';

enum EdgeRuntimeStatus {
  checking,
  online,
  degraded,
  offline,
  startingRuntime,
  startingLiveKit,
  startingEdge,
  stopping,
  partial,
  faulted,
}

class EdgeRuntimeState {
  const EdgeRuntimeState({
    required this.status,
    this.code,
    this.message,
    this.observedAt,
    this.desiredState = 'off',
    this.phase = '',
    this.revision = 0,
    this.components = const <String, Object?>{},
    this.operation,
    this.ownership = const <String, Object?>{},
    this.recovery = const <String, Object?>{},
    this.runtimeProvider = 'unknown',
    this.startupPolicy = const <String, Object?>{},
    this.processes = const <Map<String, Object?>>[],
    this.retryFromStage,
    this.connectionAttempt = const <String, Object?>{},
  });

  const EdgeRuntimeState.checking()
    : status = EdgeRuntimeStatus.checking,
      code = null,
      message = null,
      observedAt = null,
      desiredState = 'off',
      phase = 'checking',
      revision = 0,
      components = const <String, Object?>{},
      operation = null,
      ownership = const <String, Object?>{},
      recovery = const <String, Object?>{},
      runtimeProvider = 'unknown',
      startupPolicy = const <String, Object?>{},
      processes = const <Map<String, Object?>>[],
      retryFromStage = null,
      connectionAttempt = const <String, Object?>{};

  final EdgeRuntimeStatus status;
  final String? code;
  final String? message;
  final DateTime? observedAt;
  final String desiredState;
  final String phase;
  final int revision;
  final Map<String, Object?> components;
  final BackendOperationSnapshot? operation;
  final Map<String, Object?> ownership;
  final Map<String, Object?> recovery;
  final String runtimeProvider;
  final Map<String, Object?> startupPolicy;
  final List<Map<String, Object?>> processes;
  final String? retryFromStage;
  final Map<String, Object?> connectionAttempt;

  bool get online =>
      status == EdgeRuntimeStatus.online ||
      status == EdgeRuntimeStatus.degraded;
  bool get desiredOn => desiredState == 'on';
  bool get needsRecovery =>
      status == EdgeRuntimeStatus.offline ||
      status == EdgeRuntimeStatus.partial ||
      status == EdgeRuntimeStatus.faulted;
  bool get busy =>
      status == EdgeRuntimeStatus.checking ||
      status == EdgeRuntimeStatus.startingRuntime ||
      status == EdgeRuntimeStatus.startingLiveKit ||
      status == EdgeRuntimeStatus.startingEdge ||
      status == EdgeRuntimeStatus.stopping;
  bool get starting =>
      status == EdgeRuntimeStatus.startingRuntime ||
      status == EdgeRuntimeStatus.startingLiveKit ||
      status == EdgeRuntimeStatus.startingEdge;
}

abstract interface class EdgeHealthProbe {
  Future<bool> isHealthy(AppConfig config);

  void close();
}

class HttpEdgeHealthProbe implements EdgeHealthProbe {
  HttpEdgeHealthProbe({
    http.Client? client,
    this.timeout = const Duration(seconds: 2),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  @override
  Future<bool> isHealthy(AppConfig config) async {
    try {
      final base = Uri.parse(
        config.edgeBaseUrl.endsWith('/')
            ? config.edgeBaseUrl
            : '${config.edgeBaseUrl}/',
      );
      final response = await _client
          .get(
            base.resolve('api/v1/health'),
            headers: const {'Cache-Control': 'no-store'},
          )
          .timeout(timeout);
      if (response.statusCode != 200) return false;
      final payload = jsonDecode(response.body);
      if (payload is! Map) return false;
      final data = payload['data'];
      return payload['ok'] == true &&
          data is Map &&
          data['service'] == 'windows-edge-backend';
    } catch (_) {
      return false;
    }
  }

  @override
  void close() => _client.close();
}

class EdgeRuntimeController extends ChangeNotifier {
  EdgeRuntimeController({
    EdgeHealthProbe? healthProbe,
    EdgeServiceRecovery? serviceRecovery,
    this.pollInterval = const Duration(seconds: 5),
    this.transitionPollInterval = const Duration(seconds: 2),
  }) : _healthProbe = healthProbe ?? HttpEdgeHealthProbe(),
       _serviceRecovery = serviceRecovery ?? createEdgeServiceRecovery();

  final EdgeHealthProbe _healthProbe;
  final EdgeServiceRecovery _serviceRecovery;
  final Duration pollInterval;
  final Duration transitionPollInterval;

  AppConfig _config = AppConfig.defaults();
  EdgeRuntimeState _state = const EdgeRuntimeState.checking();
  Timer? _timer;
  bool _pollInFlight = false;
  bool _disposed = false;
  Future<EdgeServiceStartResult>? _operationInFlight;
  String? _operationCommand;

  EdgeRuntimeState get state => _state;
  bool get recoverySupported => _serviceRecovery.supported;

  void start(AppConfig config) {
    if (_disposed) return;
    _config = config;
    _timer?.cancel();
    unawaited(refresh());
  }

  Future<void> refresh() async {
    if (_disposed || _pollInFlight) return;
    _pollInFlight = true;
    try {
      if (_serviceRecovery.supported) {
        final snapshot = await _serviceRecovery.status();
        if (_disposed) return;
        _setState(_stateFromSnapshot(snapshot));
      } else {
        final healthy = await _healthProbe.isHealthy(_config);
        if (_disposed) return;
        _setState(
          EdgeRuntimeState(
            status: healthy
                ? EdgeRuntimeStatus.online
                : EdgeRuntimeStatus.offline,
            code: healthy ? null : 'backend_offline',
            message: healthy ? null : 'The computer backend is not reachable.',
            observedAt: DateTime.now(),
            desiredState: healthy ? 'on' : 'off',
            phase: healthy ? 'running' : 'off',
          ),
        );
      }
    } catch (error) {
      if (!_disposed) {
        _setState(
          EdgeRuntimeState(
            status: EdgeRuntimeStatus.faulted,
            code: 'backend_status_unavailable',
            message: error.toString(),
            observedAt: DateTime.now(),
            desiredState: _state.desiredState,
            phase: 'faulted',
          ),
        );
      }
    } finally {
      _pollInFlight = false;
      _scheduleNextPoll();
    }
  }

  Future<EdgeServiceStartResult> recover() => startBackend();

  Future<EdgeServiceStartResult> startBackend() {
    if (_disposed) return Future.value(_disposedResult());
    return _singleFlight('start', () async {
      _setState(
        EdgeRuntimeState(
          status: EdgeRuntimeStatus.startingRuntime,
          code: 'backend_starting',
          message: 'Starting the computer backend.',
          observedAt: DateTime.now(),
          desiredState: 'on',
          phase: 'starting_livekit',
          revision: _state.revision,
          components: _state.components,
          operation: _state.operation,
          ownership: _state.ownership,
          recovery: _state.recovery,
        ),
      );
      var result = await _serviceRecovery.startService();
      if (result.ok && !result.completed && result.operationId != null) {
        result = await _waitForOperation(result);
      }
      await refresh();
      return result;
    });
  }

  Future<EdgeServiceStartResult> stopBackend({
    bool allowRecordingStop = false,
    bool force = false,
  }) {
    if (_disposed) return Future.value(_disposedResult());
    return _singleFlight('stop', () async {
      _setState(
        EdgeRuntimeState(
          status: EdgeRuntimeStatus.stopping,
          code: 'backend_stopping',
          message: 'Stopping the computer backend.',
          observedAt: DateTime.now(),
          desiredState: 'off',
          phase: 'stopping_media',
          revision: _state.revision,
          components: _state.components,
          operation: _state.operation,
          ownership: _state.ownership,
          recovery: _state.recovery,
        ),
      );
      var result = await _serviceRecovery.stopService(
        allowRecordingStop: allowRecordingStop,
        force: force,
      );
      if (result.ok && !result.completed && result.operationId != null) {
        result = await _waitForOperation(result);
      }
      await refresh();
      return result;
    });
  }

  Future<EdgeServiceStartResult> restartBackend({
    bool allowRecordingStop = false,
  }) {
    if (_disposed) return Future.value(_disposedResult());
    return _singleFlight('restart', () async {
      var result = await _serviceRecovery.restartService(
        allowRecordingStop: allowRecordingStop,
      );
      if (result.ok && !result.completed && result.operationId != null) {
        result = await _waitForOperation(result);
      }
      await refresh();
      return result;
    });
  }

  Future<EdgeServiceStartResult> retryFromStage(String stage) {
    if (_disposed) return Future.value(_disposedResult());
    return _singleFlight('retry-from-$stage', () async {
      final retryingLiveKit = stage == 'livekit';
      _setState(
        EdgeRuntimeState(
          status: retryingLiveKit
              ? EdgeRuntimeStatus.startingLiveKit
              : EdgeRuntimeStatus.startingEdge,
          code: null,
          message: retryingLiveKit
              ? 'Retrying the native LiveKit stage.'
              : 'Retrying the Edge stage.',
          observedAt: DateTime.now(),
          desiredState: 'on',
          phase: retryingLiveKit ? 'starting_livekit' : 'starting_edge',
          revision: _state.revision,
          components: _state.components,
          operation: _state.operation,
          ownership: _state.ownership,
          recovery: _state.recovery,
          runtimeProvider: _state.runtimeProvider,
          startupPolicy: _state.startupPolicy,
          processes: _state.processes,
          retryFromStage: stage,
          connectionAttempt: _state.connectionAttempt,
        ),
      );
      var result = await _serviceRecovery.retryFromStage(stage);
      if (result.ok && !result.completed && result.operationId != null) {
        result = await _waitForOperation(result);
      }
      if (result.ok && result.code == 'backend_online') {
        // The controller only returns backend_online after validating both
        // service ownership and health.  Adopt that terminal result
        // immediately so a slower diagnostic status inventory cannot consume
        // the remainder of the 30 second connection-stage budget.
        final components = Map<String, Object?>.from(_state.components);
        components['livekitService'] = <String, Object?>{
          ...?_componentMap(components['livekitService']),
          'state': 'running',
        };
        components['livekitRuntime'] = <String, Object?>{
          ...?_componentMap(components['livekitRuntime']),
          'ready': true,
        };
        components['edgeService'] = <String, Object?>{
          ...?_componentMap(components['edgeService']),
          'state': 'running',
        };
        components['edgeRuntime'] = <String, Object?>{
          ...?_componentMap(components['edgeRuntime']),
          'ready': true,
        };
        _setState(
          EdgeRuntimeState(
            status: EdgeRuntimeStatus.online,
            observedAt: DateTime.now(),
            desiredState: 'on',
            phase: 'running',
            revision: _state.revision,
            components: components,
            operation: _state.operation,
            ownership: _state.ownership,
            recovery: _state.recovery,
            runtimeProvider: _state.runtimeProvider,
            startupPolicy: _state.startupPolicy,
            processes: _state.processes,
            retryFromStage: stage,
            connectionAttempt: _state.connectionAttempt,
          ),
        );
        unawaited(refresh());
      } else {
        await refresh();
      }
      return result;
    });
  }

  Future<EdgeServiceStartResult> repairStartupPolicy() {
    if (_disposed) return Future.value(_disposedResult());
    return _singleFlight('repair-startup-policy', () async {
      final result = await _serviceRecovery.repairStartupPolicy();
      await refresh();
      return result;
    });
  }

  Future<EdgeServiceStartResult> _singleFlight(
    String command,
    Future<EdgeServiceStartResult> Function() action,
  ) {
    final existing = _operationInFlight;
    if (existing != null) {
      if (_operationCommand == command) return existing;
      return Future.value(
        const EdgeServiceStartResult(
          ok: false,
          code: 'backend_operation_conflict',
          message: 'A conflicting computer backend operation is in progress.',
        ),
      );
    }
    late final Future<EdgeServiceStartResult> future;
    future = () async {
      try {
        return await action();
      } finally {
        if (identical(_operationInFlight, future)) {
          _operationInFlight = null;
          _operationCommand = null;
        }
      }
    }();
    _operationCommand = command;
    _operationInFlight = future;
    return future;
  }

  Future<EdgeServiceStartResult> _waitForOperation(
    EdgeServiceStartResult accepted,
  ) async {
    final operationId = accepted.operationId!;
    while (!_disposed) {
      final snapshot = await _serviceRecovery.status();
      if (_disposed) return _disposedResult();
      _setState(_stateFromSnapshot(snapshot));
      final operation = snapshot.operation;
      if (operation?.id != operationId) {
        return const EdgeServiceStartResult(
          ok: false,
          code: 'backend_operation_conflict',
          message:
              'The active backend operation identity changed unexpectedly.',
        );
      }
      if (operation?.active != true) {
        final ok =
            snapshot.actualState == 'running' || snapshot.actualState == 'off';
        return EdgeServiceStartResult(
          ok: ok,
          code: ok
              ? snapshot.actualState == 'running'
                    ? 'backend_online'
                    : 'backend_offline'
              : snapshot.errorCode ?? 'backend_operation_failed',
          message: ok
              ? snapshot.actualState == 'running'
                    ? 'The computer backend is online.'
                    : 'The computer backend is stopped.'
              : snapshot.errorMessage ??
                    'The computer backend operation failed.',
          detail: snapshot.errorDetail,
          operationId: operationId,
          attached: accepted.attached,
        );
      }
      final deadline = operation?.deadlineAt;
      if (deadline != null && !DateTime.now().isBefore(deadline)) {
        return EdgeServiceStartResult(
          ok: false,
          code: 'backend_operation_timeout',
          message: 'The computer backend operation exceeded its deadline.',
          operationId: operationId,
          attached: accepted.attached,
        );
      }
      await Future<void>.delayed(transitionPollInterval);
    }
    return _disposedResult();
  }

  EdgeRuntimeState _stateFromSnapshot(BackendControllerSnapshot snapshot) {
    final transitioning =
        snapshot.actualState == 'starting' ||
        snapshot.actualState == 'stopping';
    final status = switch (snapshot.actualState) {
      'running' => EdgeRuntimeStatus.online,
      'degraded' => EdgeRuntimeStatus.degraded,
      'off' => EdgeRuntimeStatus.offline,
      'partial' => EdgeRuntimeStatus.partial,
      'faulted' => EdgeRuntimeStatus.faulted,
      'stopping' => EdgeRuntimeStatus.stopping,
      'starting' => switch (snapshot.phase) {
        'starting_livekit' => EdgeRuntimeStatus.startingLiveKit,
        'starting_edge' => EdgeRuntimeStatus.startingEdge,
        _ => EdgeRuntimeStatus.startingRuntime,
      },
      _ => EdgeRuntimeStatus.faulted,
    };
    return EdgeRuntimeState(
      status: status,
      // A service can expose its port before WinSW identity observation has
      // caught up. Controller operations remain authoritative until their
      // lease reaches a terminal state, so never render a transient topology
      // observation as an operation failure.
      code: transitioning ? null : snapshot.errorCode,
      message: transitioning ? null : snapshot.errorMessage,
      observedAt: DateTime.now(),
      desiredState: snapshot.desiredState,
      phase: snapshot.phase,
      revision: snapshot.revision,
      components: snapshot.components,
      operation: snapshot.operation,
      ownership: snapshot.ownership,
      recovery: snapshot.recovery,
      runtimeProvider: snapshot.runtimeProvider,
      startupPolicy: snapshot.startupPolicy,
      processes: snapshot.processes,
      retryFromStage: snapshot.retryFromStage,
      connectionAttempt: snapshot.connectionAttempt,
    );
  }

  EdgeServiceStartResult _disposedResult() {
    return const EdgeServiceStartResult(
      ok: false,
      code: 'backend_runtime_disposed',
      message: 'The computer backend controller is no longer available.',
    );
  }

  void _scheduleNextPoll() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(_state.busy ? transitionPollInterval : pollInterval, () {
      unawaited(refresh());
    });
  }

  void _setState(EdgeRuntimeState next) {
    if (_disposed) return;
    final changed =
        _state.status != next.status ||
        _state.code != next.code ||
        _state.message != next.message ||
        _state.desiredState != next.desiredState ||
        _state.phase != next.phase ||
        _state.revision != next.revision ||
        _state.runtimeProvider != next.runtimeProvider ||
        jsonEncode(_state.components) != jsonEncode(next.components) ||
        jsonEncode(_state.startupPolicy) != jsonEncode(next.startupPolicy) ||
        jsonEncode(_state.processes) != jsonEncode(next.processes) ||
        _state.retryFromStage != next.retryFromStage ||
        jsonEncode(_state.connectionAttempt) !=
            jsonEncode(next.connectionAttempt) ||
        _state.operation?.id != next.operation?.id ||
        _state.operation?.phase != next.operation?.phase;
    _state = next;
    if (changed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _healthProbe.close();
    super.dispose();
  }
}

Map<String, Object?>? _componentMap(Object? value) =>
    value is Map ? Map<String, Object?>.from(value) : null;
