import '../../core/result/api_result.dart';
import 'monitoring_snapshot.dart';

class AgentSnapshotView {
  const AgentSnapshotView({
    required this.timestamp,
    required this.agentOk,
    required this.raw,
    this.agentVersion,
    this.agentMessage,
    this.daemonReachable,
    this.robotState,
    this.robotReady,
    this.runningMoves = const [],
    this.media,
    this.camera,
    this.bluetooth,
    this.audio,
    this.audioMixer,
    this.diagnostics,
  });

  final DateTime timestamp;
  final bool agentOk;
  final Object? raw;
  final String? agentVersion;
  final String? agentMessage;
  final bool? daemonReachable;
  final String? robotState;
  final bool? robotReady;
  final List<Object?> runningMoves;
  final Object? media;
  final Object? camera;
  final Object? bluetooth;
  final Object? audio;
  final Object? audioMixer;
  final Map<String, Object?>? diagnostics;
}

AgentSnapshotView normalizeAgentSnapshot(Object? value) {
  final root = _record(_unwrap(value, const ['payload', 'data', 'snapshot']));
  final source = root ?? const <String, Object?>{};
  final agent = _record(source['agent']) ?? _record(source['status']) ?? source;
  final robot =
      _record(source['robot']) ??
      _record(source['daemon']) ??
      _record(source['state']);
  final diagnostics = _record(source['diagnostics']);
  final timestamp = _readTimestamp(source) ?? DateTime.now();
  final agentOk =
      _readBool(agent, const ['ok', 'healthy', 'reachable', 'connected']) ??
      true;
  final explicitDaemonReachable =
      _readBool(agent, const ['daemonReachable', 'daemon_reachable']) ??
      _readBool(source, const ['daemonReachable', 'daemon_reachable']);

  return AgentSnapshotView(
    timestamp: timestamp,
    agentOk: agentOk,
    agentVersion: _readString(agent, const [
      'version',
      'agent_version',
      'build',
    ]),
    agentMessage: _readString(agent, const [
      'message',
      'error',
      'detail',
      'status',
    ]),
    daemonReachable:
        explicitDaemonReachable ?? _inferDaemonReachableFromRobot(robot),
    robotState: _readString(robot, const ['state', 'status', 'mode']),
    robotReady: _readBool(robot, const ['ready', 'running', 'is_running']),
    runningMoves: _readList(robot, const ['runningMoves', 'running_moves']),
    media: source['media'],
    camera: source['camera'] ?? source['cameras'],
    bluetooth: source['bluetooth'],
    audio: source['audio'],
    audioMixer: source['audioMixer'] ?? source['audio_mixer'],
    diagnostics: diagnostics,
    raw: value,
  );
}

bool? _inferDaemonReachableFromRobot(Map<String, Object?>? robot) {
  if (robot == null || robot.isEmpty) return null;

  final explicit = _readBool(robot, const [
    'daemonReachable',
    'daemon_reachable',
  ]);
  if (explicit != null) return explicit;

  final state = _readString(robot, const ['state', 'status', 'mode']);
  if (state != null) {
    final normalized = state.toLowerCase().trim();
    if (const [
      'offline',
      'unreachable',
      'disconnected',
      'connection_error',
    ].contains(normalized)) {
      return false;
    }
    return true;
  }

  const daemonIdentityKeys = {
    'hardware_id',
    'wlan_ip',
    'version',
    'pose',
    'head_pose',
    'body_yaw',
    'raw',
    'control_mode',
  };
  return robot.keys.any(daemonIdentityKeys.contains) ? true : null;
}

MonitoringSnapshot agentSnapshotToMonitoringSnapshot(
  AgentSnapshotView snapshot,
) {
  final timestamp = snapshot.timestamp;
  final results = <String, ApiResult<Object?>>{
    'agent.health': snapshot.agentOk
        ? okSnapshotResult({
            'ok': true,
            if (snapshot.agentVersion != null) 'version': snapshot.agentVersion,
            if (snapshot.agentMessage != null) 'message': snapshot.agentMessage,
            if (snapshot.daemonReachable != null)
              'daemonReachable': snapshot.daemonReachable,
          }, timestamp: timestamp)
        : failedSnapshotResult(
            snapshot.agentMessage ?? 'agent unavailable',
            timestamp: timestamp,
          ),
  };

  if (snapshot.robotState != null ||
      snapshot.robotReady != null ||
      snapshot.daemonReachable != null) {
    results['daemon.status'] = okSnapshotResult({
      'running':
          snapshot.daemonReachable ??
          snapshot.robotReady ??
          snapshot.robotState?.toLowerCase().contains('run') ??
          false,
      if (snapshot.robotState != null) 'state': snapshot.robotState,
      if (snapshot.robotReady != null) 'ready': snapshot.robotReady,
    }, timestamp: timestamp);
    results['daemon.running_moves'] = okSnapshotResult(
      snapshot.runningMoves,
      timestamp: timestamp,
    );
  }

  if (snapshot.media != null) {
    results['daemon.media'] = okSnapshotResult(
      snapshot.media,
      timestamp: timestamp,
    );
  }
  if (snapshot.camera != null) {
    results['daemon.camera'] = okSnapshotResult(
      snapshot.camera,
      timestamp: timestamp,
    );
  }
  if (snapshot.bluetooth != null) {
    results['agent.bluetooth_status'] = okSnapshotResult(
      snapshot.bluetooth,
      timestamp: timestamp,
    );
  }
  if (snapshot.audio != null) {
    results['agent.audio_routes'] = okSnapshotResult(
      snapshot.audio,
      timestamp: timestamp,
    );
  }
  if (snapshot.audioMixer != null) {
    results['daemon.audio_mixer'] = okSnapshotResult(
      snapshot.audioMixer,
      timestamp: timestamp,
    );
  }

  final testbench = _record(snapshot.diagnostics?['testbench']);
  final daemonDiagnostics = _record(snapshot.diagnostics?['daemon']);
  final outputVolume = daemonDiagnostics?['output_volume'];
  if (outputVolume != null) {
    results['daemon.output_volume'] = okSnapshotResult(
      outputVolume,
      timestamp: timestamp,
    );
  }
  final microphoneVolume = daemonDiagnostics?['microphone_volume'];
  if (microphoneVolume != null) {
    results['daemon.microphone_volume'] = okSnapshotResult(
      microphoneVolume,
      timestamp: timestamp,
    );
  }

  if (testbench != null) {
    final reachable = _readBool(testbench, const [
      'reachable',
      'ok',
      'success',
    ]);
    results['testbench.connection'] = reachable == false
        ? failedSnapshotResult(
            _readString(testbench, const ['message', 'error', 'detail']) ??
                'testbench diagnostics unavailable',
            timestamp: timestamp,
          )
        : okSnapshotResult(testbench, timestamp: timestamp);
  }

  final continuousMove =
      snapshot.diagnostics?['continuous_move'] ?? testbench?['continuous_move'];
  if (continuousMove != null) {
    results['testbench.continuous_move'] = okSnapshotResult(
      continuousMove,
      timestamp: timestamp,
    );
  }

  return MonitoringSnapshot(timestamp: timestamp, results: results);
}

Object? _unwrap(Object? value, List<String> keys) {
  var current = value;
  for (var i = 0; i < 6; i += 1) {
    final record = _record(current);
    if (record == null) return current;
    var moved = false;
    for (final key in keys) {
      final next = record[key];
      if (next != null) {
        current = next;
        moved = true;
        break;
      }
    }
    if (!moved) return current;
  }
  return current;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

DateTime? _readTimestamp(Map<String, Object?> record) {
  final value = record['timestamp'] ?? record['time'] ?? record['ts'];
  if (value is int) return _dateFromNumber(value);
  if (value is double && value.isFinite) return _dateFromNumber(value.round());
  if (value is String) return DateTime.tryParse(value);
  return null;
}

DateTime _dateFromNumber(int value) {
  final milliseconds = value < 100000000000 ? value * 1000 : value;
  return DateTime.fromMillisecondsSinceEpoch(milliseconds);
}

String? _readString(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num || value is bool) return value.toString();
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
      if ([
        'true',
        'yes',
        'ok',
        'running',
        'ready',
        'connected',
      ].contains(normalized)) {
        return true;
      }
      if (['false', 'no', 'error', 'offline', 'stopped'].contains(normalized)) {
        return false;
      }
    }
  }
  return null;
}

List<Object?> _readList(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return const [];
  for (final key in keys) {
    final value = record[key];
    if (value is List) return List<Object?>.from(value);
  }
  return const [];
}
