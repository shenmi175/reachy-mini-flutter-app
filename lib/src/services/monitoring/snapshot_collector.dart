import '../../core/config/app_config.dart';
import '../../core/result/api_result.dart';
import '../endpoints/endpoint_catalog.dart';
import '../http/reachy_http_client.dart';
import 'agent_snapshot_view.dart';
import 'monitoring_snapshot.dart';

abstract interface class SnapshotCollector {
  Future<MonitoringSnapshot> collect(AppConfig config, PollBucket bucket);
}

class HttpSnapshotCollector implements SnapshotCollector {
  HttpSnapshotCollector(
    this.httpClient, {
    this.agentTimeout = const Duration(seconds: 5),
  });

  final ReachyHttpClient httpClient;
  final Duration agentTimeout;

  @override
  Future<MonitoringSnapshot> collect(AppConfig config, PollBucket bucket) {
    return switch (bucket) {
      PollBucket.agent => collectAgentSnapshot(config),
      PollBucket.daemon ||
      PollBucket.testbench ||
      PollBucket.inventory => Future.value(
        MonitoringSnapshot(timestamp: DateTime.now(), results: const {}),
      ),
    };
  }

  Future<MonitoringSnapshot> collectAgentSnapshot(AppConfig config) async {
    final spec = endpointById('agent.snapshot');
    final result = await httpClient.requestEndpoint(
      config,
      spec,
      timeout: agentTimeout,
    );
    if (!result.ok) {
      return MonitoringSnapshot(
        timestamp: DateTime.now(),
        results: {'agent.health': result, 'agent.snapshot': result},
      );
    }

    final agentSnapshot = normalizeAgentSnapshot(result.data);
    final snapshot = agentSnapshotToMonitoringSnapshot(agentSnapshot);
    return MonitoringSnapshot(
      timestamp: snapshot.timestamp,
      results: {
        ...snapshot.results,
        'agent.snapshot': _resultWithData(result, agentSnapshot),
      },
    );
  }

  ApiResult<Object?> _resultWithData(ApiResult<Object?> result, Object? data) {
    return ApiResult<Object?>(
      ok: result.ok,
      status: result.status,
      data: data,
      text: result.text,
      error: result.error,
      ignored: result.ignored,
      ignoredReason: result.ignoredReason,
      latencyMs: result.latencyMs,
      timestamp: result.timestamp,
    );
  }
}
