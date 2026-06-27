import '../../core/result/api_result.dart';

enum PollBucket { agent, daemon, testbench, inventory }

class MonitoringSnapshot {
  const MonitoringSnapshot({required this.timestamp, required this.results});

  final DateTime timestamp;
  final Map<String, ApiResult<Object?>> results;

  ApiResult<Object?>? result(String endpointId) => results[endpointId];

  MonitoringSnapshot merge(MonitoringSnapshot next) {
    return MonitoringSnapshot(
      timestamp: next.timestamp,
      results: {...results, ...next.results},
    );
  }
}

ApiResult<Object?> okSnapshotResult(
  Object? data, {
  DateTime? timestamp,
  int status = 200,
  int latencyMs = 0,
}) {
  return ApiResult<Object?>(
    ok: true,
    status: status,
    data: data,
    text: data?.toString(),
    latencyMs: latencyMs,
    timestamp: timestamp ?? DateTime.now(),
  );
}

ApiResult<Object?> failedSnapshotResult(
  String message, {
  DateTime? timestamp,
  int latencyMs = 0,
  int? status,
}) {
  return ApiResult<Object?>(
    ok: false,
    status: status,
    error: message,
    latencyMs: latencyMs,
    timestamp: timestamp ?? DateTime.now(),
  );
}
