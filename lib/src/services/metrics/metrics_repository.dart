import '../../core/config/app_config.dart';
import '../../core/result/api_result.dart';
import '../endpoints/agent_catalog.dart';
import '../endpoints/endpoint_spec.dart';
import '../http/reachy_http_client.dart';
import 'metrics_models.dart';

abstract class MetricsRepository {
  Future<MetricsPayload> fetchRecent(
    AppConfig config, {
    required MetricsView view,
    required MetricsRange range,
    String step = 'auto',
  });

  Future<MetricsPayload> fetchSummary(AppConfig config);
}

class HttpMetricsRepository implements MetricsRepository {
  HttpMetricsRepository(this._httpClient);

  final ReachyHttpClient _httpClient;

  @override
  Future<MetricsPayload> fetchRecent(
    AppConfig config, {
    required MetricsView view,
    required MetricsRange range,
    String step = 'auto',
  }) async {
    final query = Uri(
      queryParameters: {'view': view.value, 'range': range.value, 'step': step},
    ).query;
    final result = await _httpClient.requestEndpoint(
      config,
      EndpointSpec(
        id: 'agent.metrics_recent',
        source: EndpointSource.agent,
        method: HttpVerb.get,
        path: '${AgentEndpoints.metricsRecent}?$query',
        label: 'Netdata recent metrics',
        group: 'Metrics',
        risk: EndpointRisk.read,
        poll: PollKind.inventory,
      ),
      timeout: const Duration(seconds: 10),
    );
    return _payloadFromResult(result, view: view, range: range);
  }

  @override
  Future<MetricsPayload> fetchSummary(AppConfig config) async {
    final result = await _httpClient.requestEndpoint(
      config,
      const EndpointSpec(
        id: 'agent.metrics_summary',
        source: EndpointSource.agent,
        method: HttpVerb.get,
        path: AgentEndpoints.metricsSummary,
        label: 'Netdata metrics summary',
        group: 'Metrics',
        risk: EndpointRisk.read,
        poll: PollKind.inventory,
      ),
      timeout: const Duration(seconds: 10),
    );
    return _payloadFromResult(
      result,
      view: MetricsView.overview,
      range: MetricsRange.live,
    );
  }

  MetricsPayload _payloadFromResult(
    ApiResult<Object?> result, {
    required MetricsView view,
    required MetricsRange range,
  }) {
    final body = _record(result.data);
    if (!result.ok) {
      return MetricsPayload.empty(
        view: view,
        range: range,
        errorCode: _errorCode(result, body),
        error:
            _errorMessage(result, body) ??
            result.error ??
            'metrics request failed',
      );
    }
    if (body == null) {
      return MetricsPayload.empty(
        view: view,
        range: range,
        errorCode: _errorCode(result, body),
        error: result.error ?? 'metrics request failed',
      );
    }
    if (body['ok'] == true) {
      return MetricsPayload.fromJson(
        body['data'],
        fallbackView: view,
        fallbackRange: range,
      );
    }
    final error = _record(body['error']);
    return MetricsPayload.empty(
      view: view,
      range: range,
      errorCode: error?['code']?.toString() ?? 'metrics_upstream_error',
      error: error?['message']?.toString() ?? body['error']?.toString(),
    );
  }
}

String _errorCode(ApiResult<Object?> result, Map<String, Object?>? body) {
  final error = _record(body?['error']);
  final explicit = error?['code']?.toString();
  if (explicit != null && explicit.isNotEmpty) return explicit;
  if (result.status != null) return 'metrics_http_${result.status}';
  return 'metrics_request_failed';
}

String? _errorMessage(ApiResult<Object?> result, Map<String, Object?>? body) {
  if (result.status == 404) {
    return 'Control Agent metrics endpoint not found: /api/v2/metrics/recent';
  }
  final error = _record(body?['error']);
  final detail = body?['detail'];
  return error?['message']?.toString() ??
      error?['detail']?.toString() ??
      detail?.toString();
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}
