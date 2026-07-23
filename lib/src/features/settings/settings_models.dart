import '../../core/result/api_result.dart';
import '../../services/monitoring/monitoring_snapshot.dart';
import '../../services/runtime/edge_runtime_controller.dart';

enum SettingsConnectionStatus {
  checking,
  connected,
  degraded,
  disconnected,
  faulted,
  unknown;

  bool get usable =>
      this == SettingsConnectionStatus.connected ||
      this == SettingsConnectionStatus.degraded;
}

class SettingsViewData {
  const SettingsViewData({
    this.robotName,
    this.hardwareId,
    this.wlanIp,
    this.daemonVersion,
    this.agentVersion,
    this.edgeVersion,
    this.daemonConnection = SettingsConnectionStatus.unknown,
    this.agentConnection = SettingsConnectionStatus.unknown,
    this.edgeConnection = SettingsConnectionStatus.unknown,
    this.daemonUrl,
    this.agentUrl,
    this.daemonLatencyMs,
    this.agentLatencyMs,
    this.outputVolume,
    this.microphoneVolume,
    this.motorMode,
    this.activeAppName,
    this.runningMoveCount = 0,
    this.controlLockState,
    this.controlLockHolder,
    this.observedAt,
    this.lastKnown = false,
  });

  factory SettingsViewData.fromSnapshot(MonitoringSnapshot? snapshot) {
    final edgeResult = snapshot?.result('edge.status');
    return SettingsViewData._parse(
      snapshot: snapshot,
      edgeResult: edgeResult,
      edgeConnection: _connectionFromRaw(
        _string(
          _record(_unwrapRecord(edgeResult?.data)?['service'])?['status'],
        ),
      ),
      forceDisconnected: false,
      lastKnown: false,
    );
  }

  factory SettingsViewData.fromSources({
    required MonitoringSnapshot? snapshot,
    required EdgeRuntimeState runtime,
    ApiResult<Object?>? latestEdgeResult,
    bool edgeStale = false,
  }) {
    final stableResult = snapshot?.result('edge.status');
    final probeResult = latestEdgeResult ?? stableResult;
    final runtimeDisconnected = switch (runtime.status) {
      EdgeRuntimeStatus.offline ||
      EdgeRuntimeStatus.partial ||
      EdgeRuntimeStatus.faulted ||
      EdgeRuntimeStatus.stopping => true,
      _ => false,
    };
    final runtimeChecking = switch (runtime.status) {
      EdgeRuntimeStatus.checking ||
      EdgeRuntimeStatus.startingRuntime ||
      EdgeRuntimeStatus.startingLiveKit ||
      EdgeRuntimeStatus.startingEdge => true,
      _ => false,
    };
    final probeFailed = probeResult?.failed == true;
    final edgePayload = probeResult?.ok == true
        ? probeResult
        : stableResult?.ok == true
        ? stableResult
        : null;
    final edge = _unwrapRecord(edgePayload?.data);
    final rawEdgeState = _string(_record(edge?['service'])?['status']);
    final edgeConnection = runtimeDisconnected || probeFailed
        ? SettingsConnectionStatus.disconnected
        : runtimeChecking
        ? SettingsConnectionStatus.checking
        : runtime.status == EdgeRuntimeStatus.degraded
        ? SettingsConnectionStatus.degraded
        : _connectionFromRaw(rawEdgeState);
    final lastKnown =
        runtimeDisconnected ||
        probeFailed ||
        edgeStale ||
        edgePayload != probeResult;

    return SettingsViewData._parse(
      snapshot: snapshot,
      edgeResult: edgePayload,
      edgeConnection: edgeConnection,
      forceDisconnected:
          edgeConnection == SettingsConnectionStatus.disconnected,
      forceChecking: edgeConnection == SettingsConnectionStatus.checking,
      lastKnown: lastKnown,
    );
  }

  factory SettingsViewData._parse({
    required MonitoringSnapshot? snapshot,
    required ApiResult<Object?>? edgeResult,
    required SettingsConnectionStatus edgeConnection,
    required bool forceDisconnected,
    bool forceChecking = false,
    required bool lastKnown,
  }) {
    final edge = _unwrapRecord(edgeResult?.data);
    final service = _record(edge?['service']);
    final connections = _record(edge?['connections']);
    final daemonConnection = _record(connections?['robotDaemon']);
    final agentConnection = _record(connections?['machineAgent']);
    final agentHealth = _record(agentConnection?['health']);
    final agentSnapshot = _record(agentConnection?['snapshot']);
    final robot = _record(agentSnapshot?['robot']);
    final apps = _record(agentSnapshot?['apps']);
    final daemonSource = _record(
      _record(_record(agentHealth?['sources'])?['daemon'])?['status'],
    );
    final media = _record(edge?['media']);
    final audio = _record(media?['audio']);
    final output = _record(audio?['outputVolume']);
    final microphone = _record(audio?['microphoneVolume']);
    final moves = _record(agentSnapshot?['moves']);
    final moveStatus = _record(moves?['status']);
    final runningMoves = moveStatus?['running'];
    final diagnostics = _record(agentSnapshot?['diagnostics']);
    final daemonDiagnostics = _record(diagnostics?['daemon']);
    final appLockDiagnostic = _record(daemonDiagnostics?['app_lock']);
    final appLock = _record(appLockDiagnostic?['payload']);

    return SettingsViewData(
      robotName:
          _string(robot?['name']) ?? _string(daemonSource?['robot_name']),
      hardwareId:
          _string(robot?['hardware_id']) ??
          _string(daemonSource?['hardware_id']),
      wlanIp: _string(robot?['wlan_ip']) ?? _string(daemonSource?['wlan_ip']),
      daemonVersion:
          _string(robot?['version']) ?? _string(daemonSource?['version']),
      agentVersion:
          _string(agentHealth?['version']) ??
          _string(_record(agentSnapshot?['meta'])?['version']),
      edgeVersion: _string(service?['version']),
      daemonConnection: forceDisconnected
          ? SettingsConnectionStatus.disconnected
          : forceChecking
          ? SettingsConnectionStatus.checking
          : _connectionFromRaw(
              _string(daemonConnection?['state']) ??
                  _string(daemonSource?['state']),
            ),
      agentConnection: forceDisconnected
          ? SettingsConnectionStatus.disconnected
          : forceChecking
          ? SettingsConnectionStatus.checking
          : _connectionFromRaw(_string(agentConnection?['state'])),
      edgeConnection: edgeConnection,
      daemonUrl: _string(daemonConnection?['url']),
      agentUrl: _string(agentConnection?['url']),
      daemonLatencyMs: _integer(daemonConnection?['latencyMs']),
      agentLatencyMs: _integer(agentConnection?['latencyMs']),
      outputVolume: _volume(output?['volume']),
      microphoneVolume: _volume(microphone?['volume']),
      motorMode:
          _string(robot?['motor_control_mode']) ??
          _string(
            _record(daemonSource?['backend_status'])?['motor_control_mode'],
          ),
      activeAppName: _activeAppName(apps?['current']),
      runningMoveCount: runningMoves is List ? runningMoves.length : 0,
      controlLockState: _string(appLock?['state']),
      controlLockHolder: _string(appLock?['holder_name']),
      observedAt: _date(edge?['observedAt']) ?? snapshot?.timestamp,
      lastKnown: lastKnown,
    );
  }

  final String? robotName;
  final String? hardwareId;
  final String? wlanIp;
  final String? daemonVersion;
  final String? agentVersion;
  final String? edgeVersion;
  final SettingsConnectionStatus daemonConnection;
  final SettingsConnectionStatus agentConnection;
  final SettingsConnectionStatus edgeConnection;
  final String? daemonUrl;
  final String? agentUrl;
  final int? daemonLatencyMs;
  final int? agentLatencyMs;
  final int? outputVolume;
  final int? microphoneVolume;
  final String? motorMode;
  final String? activeAppName;
  final int runningMoveCount;
  final String? controlLockState;
  final String? controlLockHolder;
  final DateTime? observedAt;
  final bool lastKnown;
}

SettingsConnectionStatus _connectionFromRaw(String? value) {
  return switch (value?.trim().toLowerCase()) {
    'online' || 'running' || 'ready' => SettingsConnectionStatus.connected,
    'degraded' || 'partial' => SettingsConnectionStatus.degraded,
    'offline' ||
    'stopped' ||
    'unreachable' ||
    'disconnected' => SettingsConnectionStatus.disconnected,
    'faulted' || 'error' || 'failed' => SettingsConnectionStatus.faulted,
    'checking' ||
    'probing' ||
    'starting' ||
    'recovering' => SettingsConnectionStatus.checking,
    null || '' => SettingsConnectionStatus.unknown,
    _ => SettingsConnectionStatus.unknown,
  };
}

String? _activeAppName(Object? value) {
  final current = _record(value);
  if (current == null || current.isEmpty) return null;
  final state = _string(current['state'])?.toLowerCase();
  if (state == 'idle' || state == 'stopped' || state == 'offline') return null;
  return _string(current['name']) ??
      _string(_record(current['info'])?['app_name']);
}

Map<String, Object?>? _unwrapRecord(Object? value) {
  final record = _record(value);
  if (record == null) return null;
  return _record(record['data']) ?? record;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

String? _string(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

int? _integer(Object? value) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.round();
  return int.tryParse(value?.toString() ?? '');
}

int? _volume(Object? value) {
  final number = _integer(value);
  return number?.clamp(0, 100);
}

DateTime? _date(Object? value) {
  if (value is num) {
    final milliseconds = value > 100000000000
        ? value.round()
        : (value * 1000).round();
    return DateTime.fromMillisecondsSinceEpoch(milliseconds);
  }
  return DateTime.tryParse(value?.toString() ?? '');
}
