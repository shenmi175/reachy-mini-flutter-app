import '../../core/result/api_result.dart';
import 'agent_snapshot_view.dart';
import 'live_models.dart';
import 'monitoring_snapshot.dart';

MonitoringSnapshot mergeLiveSnapshot(
  MonitoringSnapshot? current,
  LiveEventEnvelope envelope,
) {
  final next = _snapshotForLiveEvent(envelope);
  if (next.results.isEmpty) return current ?? next;
  return current?.merge(next) ?? next;
}

MonitoringSnapshot _snapshotForLiveEvent(LiveEventEnvelope envelope) {
  final timestamp = envelope.timestamp ?? DateTime.now();
  final type = envelope.type?.toLowerCase() ?? '';
  if (type.contains('error')) {
    final message = _errorMessage(envelope.payload) ?? 'live stream error';
    final result = failedSnapshotResult(message, timestamp: timestamp);
    final topic = envelope.topic?.value ?? 'stream';
    return MonitoringSnapshot(
      timestamp: timestamp,
      results: {'agent.live.$topic.error': result},
    );
  }

  final results = <String, ApiResult<Object?>>{};
  results['agent.health'] = okSnapshotResult({
    'ok': true,
    'source': 'live',
    if (envelope.topic != null) 'topic': envelope.topic!.value,
  }, timestamp: timestamp);

  final payload = envelope.payload;
  final payloadRecord = _record(payload);
  if (envelope.topic == null ||
      type.contains('snapshot') ||
      _looksLikeAgentSnapshot(payloadRecord)) {
    final view = normalizeAgentSnapshot(payload);
    final snapshot = agentSnapshotToMonitoringSnapshot(view);
    results.addAll(snapshot.results);
    results['agent.snapshot'] = okSnapshotResult(view, timestamp: timestamp);
    _copyKnownLiveSections(results, payloadRecord, timestamp);
  } else {
    _copyTopicPayload(results, envelope.topic!, payload, timestamp);
  }

  return MonitoringSnapshot(timestamp: timestamp, results: results);
}

void _copyKnownLiveSections(
  Map<String, ApiResult<Object?>> results,
  Map<String, Object?>? record,
  DateTime timestamp,
) {
  if (record == null) return;
  final system = record['system'] ?? record['stats'] ?? record['metrics'];
  if (system != null) {
    results['agent.system'] = okSnapshotResult(system, timestamp: timestamp);
  }
  final processes = record['processes'];
  if (processes != null) {
    results['agent.processes'] = okSnapshotResult(
      processes,
      timestamp: timestamp,
    );
  }
  final robot = record['robot'] ?? record['daemon'];
  if (robot != null) {
    results['agent.robot'] = okSnapshotResult(robot, timestamp: timestamp);
  }
  final moves = record['moves'] ?? record['running_moves'];
  if (moves != null) {
    results['agent.moves'] = okSnapshotResult(moves, timestamp: timestamp);
  }
}

void _copyTopicPayload(
  Map<String, ApiResult<Object?>> results,
  LiveTopic topic,
  Object? payload,
  DateTime timestamp,
) {
  results['agent.live.${topic.value}'] = okSnapshotResult(
    payload,
    timestamp: timestamp,
  );

  switch (topic) {
    case LiveTopic.system:
    case LiveTopic.stats:
      results['agent.system'] = okSnapshotResult(payload, timestamp: timestamp);
    case LiveTopic.processes:
      results['agent.processes'] = okSnapshotResult(
        payload,
        timestamp: timestamp,
      );
    case LiveTopic.robot:
    case LiveTopic.look:
      results['agent.robot'] = okSnapshotResult(payload, timestamp: timestamp);
      final daemonStatus = _daemonStatusFrom(payload);
      if (daemonStatus != null) {
        results['daemon.status'] = okSnapshotResult(
          daemonStatus,
          timestamp: timestamp,
        );
      }
    case LiveTopic.media:
      results['daemon.media'] = okSnapshotResult(payload, timestamp: timestamp);
    case LiveTopic.camera:
      results['daemon.camera'] = okSnapshotResult(
        payload,
        timestamp: timestamp,
      );
    case LiveTopic.moves:
      results['agent.moves'] = okSnapshotResult(payload, timestamp: timestamp);
      final runningMoves = _runningMovesFrom(payload);
      if (runningMoves != null) {
        results['daemon.running_moves'] = okSnapshotResult(
          runningMoves,
          timestamp: timestamp,
        );
      }
    case LiveTopic.apps:
      results['agent.apps'] = okSnapshotResult(payload, timestamp: timestamp);
    case LiveTopic.bluetooth:
      results['agent.bluetooth'] = okSnapshotResult(
        payload,
        timestamp: timestamp,
      );
      results['agent.bluetooth_status'] = okSnapshotResult(
        payload,
        timestamp: timestamp,
      );
    case LiveTopic.audio:
      results['agent.audio'] = okSnapshotResult(payload, timestamp: timestamp);
      results['agent.audio_routes'] = okSnapshotResult(
        payload,
        timestamp: timestamp,
      );
    case LiveTopic.events:
      results['agent.events'] = okSnapshotResult(payload, timestamp: timestamp);
    case LiveTopic.visionMetadata:
      results['agent.vision_metadata'] = okSnapshotResult(
        payload,
        timestamp: timestamp,
      );
  }
}

Map<String, Object?>? _daemonStatusFrom(Object? value) {
  final record = _record(value);
  if (record == null) return null;
  final state = record['state'] ?? record['status'] ?? record['mode'];
  final reachable =
      _readBool(record, const ['daemonReachable', 'daemon_reachable']) ??
      (state == null
          ? _readBool(record, const ['running', 'is_running'])
          : true);
  final ready = _readBool(record, const ['ready']);
  if (state == null && reachable == null && ready == null) return null;
  final status = <String, Object?>{};
  if (state != null) status['state'] = state;
  if (reachable != null) status['running'] = reachable;
  if (ready != null) status['ready'] = ready;
  return status;
}

Object? _runningMovesFrom(Object? value) {
  if (value is List) return value;
  final record = _record(value);
  if (record == null) return null;
  return record['runningMoves'] ??
      record['running_moves'] ??
      record['active'] ??
      record['moves'];
}

bool _looksLikeAgentSnapshot(Map<String, Object?>? record) {
  if (record == null) return false;
  return record.containsKey('agent') ||
      record.containsKey('robot') ||
      record.containsKey('daemon') ||
      record.containsKey('diagnostics') ||
      record.containsKey('media') ||
      record.containsKey('camera') ||
      record.containsKey('system') ||
      record.containsKey('stats');
}

String? _errorMessage(Object? value) {
  if (value == null) return null;
  if (value is String && value.trim().isNotEmpty) return value.trim();
  final record = _record(value);
  if (record == null) return value.toString();
  for (final key in const ['message', 'error', 'detail']) {
    final text = record[key]?.toString().trim();
    if (text != null && text.isNotEmpty) return text;
  }
  return value.toString();
}

bool? _readBool(Map<String, Object?> record, List<String> keys) {
  for (final key in keys) {
    final value = record[key];
    if (value is bool) return value;
    if (value is num) return value > 0;
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if (const [
        'true',
        'yes',
        'ok',
        'running',
        'ready',
        'connected',
      ].contains(normalized)) {
        return true;
      }
      if (const [
        'false',
        'no',
        'error',
        'offline',
        'stopped',
      ].contains(normalized)) {
        return false;
      }
    }
  }
  return null;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}
