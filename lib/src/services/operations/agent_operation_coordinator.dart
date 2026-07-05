import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../endpoints/agent_catalog.dart';
import '../endpoints/endpoint_spec.dart';
import '../http/reachy_http_client.dart';
import 'agent_operation.dart';

class AgentOperationSnapshot {
  const AgentOperationSnapshot({
    required this.operationId,
    required this.kind,
    required this.status,
    required this.startedAt,
    required this.updatedAt,
    this.resourceKey,
    this.result,
    this.error,
    this.finishedAt,
  });

  final String operationId;
  final String kind;
  final String status;
  final String? resourceKey;
  final Map<String, Object?>? result;
  final Map<String, Object?>? error;
  final DateTime startedAt;
  final DateTime updatedAt;
  final DateTime? finishedAt;

  bool get terminal =>
      status == 'succeeded' || status == 'failed' || status == 'timeout';

  AgentOperationSnapshot copyWith({
    String? status,
    String? resourceKey,
    Map<String, Object?>? result,
    Map<String, Object?>? error,
    DateTime? updatedAt,
    DateTime? finishedAt,
  }) {
    return AgentOperationSnapshot(
      operationId: operationId,
      kind: kind,
      status: status ?? this.status,
      resourceKey: resourceKey ?? this.resourceKey,
      result: result ?? this.result,
      error: error ?? this.error,
      startedAt: startedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      finishedAt: finishedAt ?? this.finishedAt,
    );
  }
}

class AgentOperationOutcome {
  const AgentOperationOutcome({
    required this.initialResponse,
    required this.response,
    this.accepted,
    this.status,
    this.errorMessage,
  });

  final ApiResult<Object?> initialResponse;
  final ApiResult<Object?> response;
  final AgentOperationAccepted? accepted;
  final AgentOperationStatus? status;
  final String? errorMessage;

  bool get fromOperation => accepted != null;
  bool get succeeded {
    if (!fromOperation) {
      return response.ok && apiEnvelopeErrorLabel(response.data) == null;
    }
    return response.ok && status?.succeeded == true;
  }

  Map<String, Object?>? get resultData => status?.result;

  String get errorLabel {
    return errorMessage ??
        status?.errorLabel ??
        apiEnvelopeErrorLabel(response.data, fallback: response.error) ??
        'operation_failed';
  }
}

class AgentOperationCoordinator extends ChangeNotifier {
  AgentOperationCoordinator({
    required this.httpClient,
    required this.eventLog,
    this.pollInterval = const Duration(milliseconds: 500),
    this.requestTimeout = const Duration(seconds: 5),
    this.retainedCompleted = 50,
  });

  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  final Duration pollInterval;
  final Duration requestTimeout;
  final int retainedCompleted;

  final Map<String, Future<AgentOperationPollResult>> _polls =
      <String, Future<AgentOperationPollResult>>{};
  final Map<String, AgentOperationSnapshot> _operations =
      <String, AgentOperationSnapshot>{};

  List<AgentOperationSnapshot> get recentOperations =>
      List<AgentOperationSnapshot>.unmodifiable(_operations.values);

  AgentOperationSnapshot? operation(String operationId) {
    return _operations[operationId];
  }

  Future<AgentOperationOutcome> resolve({
    required AppConfig config,
    required ApiResult<Object?> initialResponse,
    required Duration timeout,
    required String label,
    required List<String> tags,
  }) async {
    final accepted = AgentOperationAccepted.fromEnvelope(initialResponse.data);
    if (accepted == null) {
      _logSynchronousResult(initialResponse, label: label, tags: tags);
      return AgentOperationOutcome(
        initialResponse: initialResponse,
        response: initialResponse,
      );
    }

    final poll = await _polls.putIfAbsent(accepted.operationId, () {
      final now = DateTime.now();
      _operations[accepted.operationId] = AgentOperationSnapshot(
        operationId: accepted.operationId,
        kind: accepted.kind,
        status: accepted.status,
        resourceKey: accepted.resourceKey,
        startedAt: now,
        updatedAt: now,
      );
      notifyListeners();
      eventLog.info(
        '$label queued',
        tags: tags,
        details: _operationDetails(accepted),
      );
      return _pollOperation(
        config: config,
        accepted: accepted,
        timeout: timeout,
        label: label,
        tags: tags,
      ).whenComplete(() {
        _polls.remove(accepted.operationId);
        _trimCompleted();
      });
    });

    return AgentOperationOutcome(
      initialResponse: initialResponse,
      response: _responseForPoll(initialResponse, poll),
      accepted: accepted,
      status: poll.status,
      errorMessage: poll.succeeded ? null : poll.errorLabel,
    );
  }

  Future<AgentOperationPollResult> _pollOperation({
    required AppConfig config,
    required AgentOperationAccepted accepted,
    required Duration timeout,
    required String label,
    required List<String> tags,
  }) async {
    final started = DateTime.now();
    while (true) {
      _markRunning(accepted);
      final response = await httpClient.requestEndpoint(
        config,
        EndpointSpec(
          id: 'agent.operation_status.${accepted.operationId}',
          source: EndpointSource.agent,
          method: HttpVerb.get,
          path:
              accepted.pollUrl ??
              AgentEndpoints.operationStatus(accepted.operationId),
          label: 'Operation status',
          group: 'Agent',
          risk: EndpointRisk.read,
          poll: PollKind.manual,
        ),
        timeout: requestTimeout,
      );

      if (!response.ok) {
        final poll = AgentOperationPollResult(
          ok: false,
          accepted: accepted,
          response: response,
          errorMessage: response.error ?? 'operation_status_unavailable',
        );
        _finish(
          accepted,
          status: 'failed',
          error: {'message': poll.errorLabel},
          label: label,
          tags: tags,
        );
        return poll;
      }

      final status = AgentOperationStatus.fromEnvelope(response.data);
      if (status == null) {
        final poll = AgentOperationPollResult(
          ok: false,
          accepted: accepted,
          response: response,
          errorMessage:
              apiEnvelopeErrorLabel(response.data) ??
              'operation_status_invalid',
        );
        _finish(
          accepted,
          status: 'failed',
          error: {'message': poll.errorLabel},
          label: label,
          tags: tags,
        );
        return poll;
      }

      _updateFromStatus(accepted, status);

      if (status.succeeded) {
        final poll = AgentOperationPollResult(
          ok: true,
          accepted: accepted,
          status: status,
          response: response,
        );
        _finish(
          accepted,
          status: 'succeeded',
          result: status.result,
          label: label,
          tags: tags,
        );
        return poll;
      }

      if (status.failed) {
        final poll = AgentOperationPollResult(
          ok: false,
          accepted: accepted,
          status: status,
          response: response,
          errorMessage: status.errorLabel ?? 'operation_failed',
        );
        _finish(
          accepted,
          status: 'failed',
          error: status.error,
          label: label,
          tags: tags,
        );
        return poll;
      }

      final elapsed = DateTime.now().difference(started);
      final remaining = timeout - elapsed;
      if (remaining <= Duration.zero) {
        final poll = AgentOperationPollResult(
          ok: false,
          accepted: accepted,
          status: status,
          response: response,
          errorMessage: 'operation_timeout',
        );
        _finish(
          accepted,
          status: 'timeout',
          error: const {'code': 'operation_timeout'},
          label: label,
          tags: tags,
        );
        return poll;
      }

      await Future<void>.delayed(
        remaining < pollInterval ? remaining : pollInterval,
      );
    }
  }

  void _markRunning(AgentOperationAccepted accepted) {
    final snapshot = _operations[accepted.operationId];
    if (snapshot == null || snapshot.terminal || snapshot.status == 'running') {
      return;
    }
    _operations[accepted.operationId] = snapshot.copyWith(
      status: 'running',
      updatedAt: DateTime.now(),
    );
    notifyListeners();
  }

  void _updateFromStatus(
    AgentOperationAccepted accepted,
    AgentOperationStatus status,
  ) {
    final snapshot = _operations[accepted.operationId];
    if (snapshot == null) return;
    _operations[accepted.operationId] = snapshot.copyWith(
      status: status.status,
      resourceKey: status.resourceKey,
      result: status.result,
      error: status.error,
      updatedAt: _parseDate(status.updatedAt) ?? DateTime.now(),
      finishedAt: _parseDate(status.finishedAt),
    );
    notifyListeners();
  }

  void _finish(
    AgentOperationAccepted accepted, {
    required String status,
    required String label,
    required List<String> tags,
    Map<String, Object?>? result,
    Map<String, Object?>? error,
  }) {
    final now = DateTime.now();
    final snapshot = _operations[accepted.operationId];
    _operations[accepted.operationId] =
        (snapshot ??
                AgentOperationSnapshot(
                  operationId: accepted.operationId,
                  kind: accepted.kind,
                  status: status,
                  resourceKey: accepted.resourceKey,
                  startedAt: now,
                  updatedAt: now,
                ))
            .copyWith(
              status: status,
              result: result,
              error: error,
              updatedAt: now,
              finishedAt: now,
            );
    notifyListeners();

    final details = {..._operationDetails(accepted), 'status': status};
    final errorCode = _errorCode(error);
    if (errorCode != null) details['errorCode'] = errorCode;
    if (result != null) details['result'] = result;
    if (error != null) details['error'] = error;
    if (status == 'succeeded') {
      eventLog.info('$label succeeded', tags: tags, details: details);
    } else if (status == 'timeout') {
      eventLog.warn('$label timeout', tags: tags, details: details);
    } else {
      final errorLabel = agentOperationErrorLabel(error);
      eventLog.error(
        errorLabel == null ? '$label failed' : '$label failed: $errorLabel',
        tags: tags,
        details: details,
      );
    }
  }

  ApiResult<Object?> _responseForPoll(
    ApiResult<Object?> initialResponse,
    AgentOperationPollResult poll,
  ) {
    if (poll.succeeded) return poll.response ?? initialResponse;
    final error =
        poll.status?.error ??
        <String, Object?>{
          'code': poll.errorLabel == 'operation_timeout'
              ? 'operation_timeout'
              : 'operation_failed',
          'message': poll.errorLabel,
        };
    return ApiResult<Object?>(
      ok: false,
      status: poll.response?.status,
      data: {'ok': false, 'error': error},
      error: poll.errorLabel,
      latencyMs: poll.response?.latencyMs ?? initialResponse.latencyMs,
      timestamp: poll.response?.timestamp ?? initialResponse.timestamp,
    );
  }

  void _trimCompleted() {
    final completed = _operations.entries
        .where((entry) => entry.value.terminal)
        .map((entry) => entry.key)
        .toList(growable: false);
    final excess = completed.length - retainedCompleted;
    if (excess <= 0) return;
    for (final key in completed.take(excess)) {
      if (!_polls.containsKey(key)) _operations.remove(key);
    }
    notifyListeners();
  }

  void _logSynchronousResult(
    ApiResult<Object?> response, {
    required String label,
    required List<String> tags,
  }) {
    final errorLabel = apiEnvelopeErrorLabel(
      response.data,
      fallback: response.error,
    );
    final errorCode = _apiEnvelopeErrorCode(response.data);
    final details = <String, Object?>{
      'status': response.status,
      'latencyMs': response.latencyMs,
      'error': response.error,
      'operationMode': 'synchronous',
    };
    if (errorCode != null) details['errorCode'] = errorCode;
    if (errorLabel != null) details['errorLabel'] = errorLabel;
    if (response.ok && errorLabel == null) {
      eventLog.info('$label succeeded', tags: tags, details: details);
    } else {
      eventLog.error(
        errorLabel == null ? '$label failed' : '$label failed: $errorLabel',
        tags: tags,
        details: details,
      );
    }
  }
}

String? _apiEnvelopeErrorCode(Object? value) {
  final root = agentOperationRecord(value);
  return _errorCode(agentOperationRecord(root?['error']));
}

String? _errorCode(Map<String, Object?>? error) {
  final code = error?['code'];
  if (code is String && code.isNotEmpty) return code;
  return null;
}

Map<String, Object?> _operationDetails(AgentOperationAccepted accepted) {
  final details = <String, Object?>{
    'operationId': accepted.operationId,
    'kind': accepted.kind,
  };
  if (accepted.module != null) {
    details['module'] = accepted.module;
  }
  if (accepted.resourceKey != null) {
    details['resourceKey'] = accepted.resourceKey;
  }
  return details;
}

DateTime? _parseDate(String? value) {
  if (value == null || value.isEmpty) return null;
  return DateTime.tryParse(value);
}
