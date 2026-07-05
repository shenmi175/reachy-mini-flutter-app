import 'agent_snapshot_view.dart';
import 'monitoring_snapshot.dart';

enum RuntimeMode { active, deepStandby, daemonUnreachable, testbenchOffline }

RuntimeMode inferRuntimeMode(MonitoringSnapshot? snapshot) {
  if (snapshot == null || snapshot.results.isEmpty) return RuntimeMode.active;

  if (_snapshotHasReleasedMedia(snapshot)) {
    return RuntimeMode.deepStandby;
  }

  final agentHealth = snapshot.result('agent.health');
  if (agentHealth != null && agentHealth.failed) {
    return RuntimeMode.daemonUnreachable;
  }

  final daemonStatus = snapshot.result('daemon.status');
  if (daemonStatus != null) {
    if (daemonStatus.failed) return RuntimeMode.daemonUnreachable;
    final daemonMode = _modeFromRecord(_record(daemonStatus.data));
    if (daemonMode != null) return daemonMode;
    return RuntimeMode.active;
  }

  final snapshotMode = _modeFromAgentSnapshot(
    snapshot.result('agent.snapshot')?.data,
  );
  if (snapshotMode != null) return snapshotMode;

  final media = _record(snapshot.result('daemon.media')?.data);
  if (_readBool(media, const ['released', 'media_released']) == true) {
    return RuntimeMode.deepStandby;
  }

  final testbench = snapshot.result('testbench.connection');
  if (testbench != null && testbench.failed) {
    return RuntimeMode.testbenchOffline;
  }

  return RuntimeMode.active;
}

bool _snapshotHasReleasedMedia(MonitoringSnapshot snapshot) {
  for (final endpointId in const [
    'agent.snapshot',
    'agent.health',
    'daemon.status',
    'daemon.media',
  ]) {
    final result = snapshot.result(endpointId);
    if (result == null || result.failed) continue;
    final mediaContext = endpointId == 'daemon.media';
    if (_hasReleasedMediaSignal(result.data, mediaContext: mediaContext)) {
      return true;
    }
  }
  return false;
}

RuntimeMode? _modeFromAgentSnapshot(Object? value) {
  if (value is AgentSnapshotView) {
    final mode = _modeFromRecord(_record(value.raw));
    if (mode != null) return mode;
    final state = value.robotState?.toLowerCase();
    if (state != null && _isDeepStandbyText(state)) {
      return RuntimeMode.deepStandby;
    }
    if (value.daemonReachable == false) return RuntimeMode.daemonUnreachable;
    return null;
  }
  return _modeFromRecord(_record(value));
}

RuntimeMode? _modeFromRecord(Map<String, Object?>? record) {
  if (record == null) return null;
  final explicit = _readString(record, const [
    'runtimeMode',
    'runtime_mode',
    'runtime',
    'mode',
    'state',
    'status',
  ]);
  if (explicit != null) {
    final normalized = explicit.toLowerCase();
    if (_isDeepStandbyText(normalized)) return RuntimeMode.deepStandby;
    if (normalized.contains('unreachable') || normalized.contains('offline')) {
      return RuntimeMode.daemonUnreachable;
    }
    if (_isActiveText(normalized)) return RuntimeMode.active;
  }

  for (final key in const ['agent', 'robot', 'daemon', 'state', 'status']) {
    final childMode = _modeFromRecord(_record(record[key]));
    if (childMode != null) return childMode;
  }

  final daemonReachable = _readBool(record, const [
    'daemonReachable',
    'daemon_reachable',
  ]);
  if (daemonReachable == false) return RuntimeMode.daemonUnreachable;
  return null;
}

bool _isDeepStandbyText(String value) {
  return value.contains('deep_standby') ||
      value.contains('standby') ||
      value.contains('stopped');
}

bool _isActiveText(String value) {
  return value.contains('running') ||
      value.contains('active') ||
      value.contains('ready') ||
      value.contains('connected');
}

bool _hasReleasedMediaSignal(
  Object? value, {
  bool mediaContext = false,
  int depth = 0,
}) {
  if (depth > 8) return false;
  if (value is AgentSnapshotView) {
    return _hasReleasedMediaSignal(
          value.media,
          mediaContext: true,
          depth: depth + 1,
        ) ||
        _hasReleasedMediaSignal(value.raw, depth: depth + 1);
  }
  final record = _record(value);
  if (record == null) return false;

  if (_readBool(record, const ['media_released', 'mediaReleased']) == true) {
    return true;
  }
  if (mediaContext && _readBool(record, const ['released']) == true) {
    return true;
  }

  for (final key in const [
    'media',
    'daemonMedia',
    'daemon_media',
    'data',
    'payload',
    'snapshot',
    'sources',
    'daemon',
    'status',
  ]) {
    if (!record.containsKey(key)) continue;
    final childMediaContext =
        mediaContext ||
        key == 'media' ||
        key == 'daemonMedia' ||
        key == 'daemon_media';
    if (_hasReleasedMediaSignal(
      record[key],
      mediaContext: childMediaContext,
      depth: depth + 1,
    )) {
      return true;
    }
  }
  return false;
}

String? _readString(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value == null) continue;
    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return null;
}

bool? _readBool(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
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
