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
      PollBucket.inventory => collectEndpointBucket(config, bucket),
    };
  }

  Future<MonitoringSnapshot> collectEndpointBucket(
    AppConfig config,
    PollBucket bucket,
  ) async {
    final specs = readEndpointCatalog
        .where((spec) => _collectsEndpoint(bucket, spec))
        .toList(growable: false);
    if (specs.isEmpty) {
      return MonitoringSnapshot(timestamp: DateTime.now(), results: const {});
    }
    final entries = await Future.wait(
      specs.map((spec) async {
        final result = await httpClient.requestEndpoint(
          config,
          spec,
          timeout: agentTimeout,
        );
        return MapEntry(spec.id, result);
      }),
    );
    return MonitoringSnapshot(
      timestamp: DateTime.now(),
      results: Map<String, ApiResult<Object?>>.fromEntries(entries),
    );
  }

  Future<MonitoringSnapshot> collectAgentSnapshot(AppConfig config) async {
    final healthSpec = endpointById('agent.health');
    final healthResult = await httpClient.requestEndpoint(
      config,
      healthSpec,
      timeout: agentTimeout,
    );
    if (!healthResult.ok) {
      return MonitoringSnapshot(
        timestamp: DateTime.now(),
        results: {'agent.health': healthResult, 'agent.snapshot': healthResult},
      );
    }

    final snapshotSpec = endpointById('agent.snapshot');
    final result = await httpClient.requestEndpoint(
      config,
      snapshotSpec,
      timeout: agentTimeout,
    );
    if (!result.ok) {
      return MonitoringSnapshot(
        timestamp: DateTime.now(),
        results: {
          'agent.health': _resultWithData(
            healthResult,
            _unwrapEnvelope(healthResult.data),
          ),
          'agent.snapshot': result,
        },
      );
    }

    final agentSnapshot = normalizeAgentSnapshot(result.data);
    final snapshot = agentSnapshotToMonitoringSnapshot(agentSnapshot);
    return MonitoringSnapshot(
      timestamp: snapshot.timestamp,
      results: {
        ...snapshot.results,
        'agent.health': _resultWithData(
          healthResult,
          _unwrapEnvelope(healthResult.data),
        ),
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

bool _collectsEndpoint(PollBucket bucket, EndpointSpec spec) {
  if (spec.risk != EndpointRisk.read || spec.method != HttpVerb.get) {
    return false;
  }
  return switch (bucket) {
    PollBucket.agent => false,
    PollBucket.daemon =>
      spec.source == EndpointSource.daemon && spec.poll == PollKind.core,
    PollBucket.testbench =>
      spec.source == EndpointSource.testbench && spec.poll == PollKind.core,
    PollBucket.inventory =>
      spec.poll == PollKind.inventory ||
          (spec.poll == PollKind.manual && spec.risk == EndpointRisk.read),
  };
}

Object? _unwrapEnvelope(Object? value) {
  final record = _record(value);
  if (record == null) return value;
  return record['data'] ?? record['payload'] ?? value;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}
