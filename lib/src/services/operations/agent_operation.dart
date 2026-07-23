import 'dart:async';

import '../../core/config/app_config.dart';
import '../../core/result/api_result.dart';
import '../endpoints/agent_catalog.dart';
import '../endpoints/endpoint_spec.dart';
import '../http/reachy_http_client.dart';

class AgentOperationAccepted {
  const AgentOperationAccepted({
    required this.operationId,
    required this.kind,
    required this.status,
    this.module,
    this.resourceKey,
    this.pollUrl,
  });

  factory AgentOperationAccepted.fromData(Map<String, Object?> data) {
    return AgentOperationAccepted(
      operationId: _string(data['operationId']) ?? '',
      module: _string(data['module']),
      kind: _string(data['kind']) ?? '',
      status: _string(data['status']) ?? 'queued',
      resourceKey: _string(data['resourceKey']),
      pollUrl: _string(data['pollUrl']),
    );
  }

  static AgentOperationAccepted? fromEnvelope(Object? value) {
    final root = _record(value);
    if (root == null || root['ok'] == false) return null;
    final data = _record(root['data']);
    if (data == null) return null;
    final accepted = data['accepted'] == true || data['pollUrl'] is String;
    final operationId = _string(data['operationId']);
    if (!accepted || operationId == null || operationId.isEmpty) return null;
    return AgentOperationAccepted.fromData(data);
  }

  final String operationId;
  final String? module;
  final String kind;
  final String status;
  final String? resourceKey;
  final String? pollUrl;
}

class AgentOperationStatus {
  const AgentOperationStatus({
    required this.operationId,
    required this.kind,
    required this.status,
    this.resourceKey,
    this.result,
    this.error,
    this.startedAt,
    this.updatedAt,
    this.finishedAt,
  });

  factory AgentOperationStatus.fromData(Map<String, Object?> data) {
    return AgentOperationStatus(
      operationId: _string(data['operationId']) ?? '',
      kind: _string(data['kind']) ?? '',
      status: _string(data['status']) ?? 'queued',
      resourceKey: _string(data['resourceKey']),
      result: _record(data['result']),
      error: _record(data['error']),
      startedAt: _string(data['startedAt']),
      updatedAt: _string(data['updatedAt']),
      finishedAt: _string(data['finishedAt']),
    );
  }

  static AgentOperationStatus? fromEnvelope(Object? value) {
    final root = _record(value);
    if (root == null || root['ok'] == false) return null;
    final data = _record(root['data']);
    if (data == null) return null;
    final operationId = _string(data['operationId']);
    final status = _string(data['status']);
    const taskStatuses = {'queued', 'running', 'succeeded', 'failed'};
    // Edge media controls also return an operationId, but they are synchronous
    // control acknowledgements rather than Agent background tasks. Requiring an
    // explicit task status prevents those responses from being reported as the
    // fabricated "queued/unknown" state.
    if (operationId == null ||
        operationId.isEmpty ||
        status == null ||
        !taskStatuses.contains(status)) {
      return null;
    }
    return AgentOperationStatus.fromData(data);
  }

  final String operationId;
  final String kind;
  final String status;
  final String? resourceKey;
  final Map<String, Object?>? result;
  final Map<String, Object?>? error;
  final String? startedAt;
  final String? updatedAt;
  final String? finishedAt;

  bool get terminal => status == 'succeeded' || status == 'failed';
  bool get succeeded => status == 'succeeded';
  bool get failed => status == 'failed';

  String? get errorLabel => agentOperationErrorLabel(error);
}

class AgentOperationPollResult {
  const AgentOperationPollResult({
    required this.ok,
    required this.accepted,
    this.status,
    this.response,
    this.errorMessage,
  });

  final bool ok;
  final AgentOperationAccepted accepted;
  final AgentOperationStatus? status;
  final ApiResult<Object?>? response;
  final String? errorMessage;

  bool get succeeded => ok && status?.succeeded == true;
  Map<String, Object?>? get resultData => status?.result;

  String get errorLabel {
    return errorMessage ??
        status?.errorLabel ??
        apiEnvelopeErrorLabel(response?.data, fallback: response?.error) ??
        'operation_failed';
  }
}

Future<AgentOperationPollResult> waitForAgentOperation({
  required ReachyHttpClient httpClient,
  required AppConfig config,
  required AgentOperationAccepted accepted,
  required Duration timeout,
  Duration interval = const Duration(milliseconds: 500),
  Duration requestTimeout = const Duration(seconds: 5),
}) async {
  final started = DateTime.now();
  while (true) {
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
      return AgentOperationPollResult(
        ok: false,
        accepted: accepted,
        response: response,
        errorMessage: response.error ?? 'operation_status_unavailable',
      );
    }

    final status = AgentOperationStatus.fromEnvelope(response.data);
    if (status == null) {
      return AgentOperationPollResult(
        ok: false,
        accepted: accepted,
        response: response,
        errorMessage:
            apiEnvelopeErrorLabel(response.data) ?? 'operation_status_invalid',
      );
    }

    if (status.succeeded) {
      return AgentOperationPollResult(
        ok: true,
        accepted: accepted,
        status: status,
        response: response,
      );
    }

    if (status.failed) {
      return AgentOperationPollResult(
        ok: false,
        accepted: accepted,
        status: status,
        response: response,
        errorMessage: status.errorLabel ?? 'operation_failed',
      );
    }

    final elapsed = DateTime.now().difference(started);
    final remaining = timeout - elapsed;
    if (remaining <= Duration.zero) {
      return AgentOperationPollResult(
        ok: false,
        accepted: accepted,
        status: status,
        response: response,
        errorMessage: 'operation_timeout',
      );
    }

    await Future<void>.delayed(remaining < interval ? remaining : interval);
  }
}

String? apiEnvelopeErrorLabel(Object? value, {String? fallback}) {
  final root = _record(value);
  final error = _record(root?['error']);
  return agentOperationErrorLabel(error, fallback: fallback);
}

String? agentOperationErrorLabel(
  Map<String, Object?>? error, {
  String? fallback,
}) {
  final code = _string(error?['code']);
  final message = _string(error?['message']);
  if (code != null && message != null) return '$code: $message';
  return message ?? code ?? fallback;
}

Map<String, Object?>? agentOperationRecord(Object? value) {
  return _record(value);
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return null;
}

String? _string(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  return null;
}
