import '../features/monitoring/live_monitoring_controller.dart';
import '../features/overview/overview_controller.dart';
import '../services/monitoring/live_models.dart';
import '../services/monitoring/monitoring_snapshot.dart';
import '../services/monitoring/runtime_mode.dart';
import '../services/runtime/connection_attempt_controller.dart';
import '../shared/widgets/widgets.dart';

enum ConnectionOverallStatus {
  online,
  degraded,
  offline,
  probing,
  recovering,
  fallback,
  timedOut,
}

enum ConnectionSourceId { agentApi, liveStream, runtime }

enum ConnectionDisplayPhase {
  online,
  reconnecting,
  serviceRecovery,
  degraded,
  disconnected,
  timedOut,
}

enum ConnectionEndpointState {
  online,
  degraded,
  unreachable,
  probing,
  recovering,
}

class ConnectionSourceSummary {
  const ConnectionSourceSummary({
    required this.id,
    required this.status,
    required this.tone,
    this.detail,
  });

  final ConnectionSourceId id;
  final ConnectionOverallStatus status;
  final StatusTone tone;
  final String? detail;
}

class ConnectionDisplayState {
  const ConnectionDisplayState({
    required this.phase,
    required this.overallStatus,
    required this.tone,
    required this.controlsLocked,
    required this.commandReady,
    required this.sourceRows,
    this.diagnosticText,
  });

  final ConnectionDisplayPhase phase;
  final ConnectionOverallStatus overallStatus;
  final StatusTone tone;
  final bool controlsLocked;
  final bool commandReady;
  final List<ConnectionSourceSummary> sourceRows;
  final String? diagnosticText;

  bool get busy =>
      phase == ConnectionDisplayPhase.reconnecting ||
      phase == ConnectionDisplayPhase.serviceRecovery;
}

class ConnectionAuthoritySnapshot {
  const ConnectionAuthoritySnapshot({
    required this.agentApi,
    required this.daemonApi,
    required this.liveStream,
    required this.runtimeMode,
    required this.overall,
    required this.controlsLocked,
    required this.commandReady,
    required this.daemonStartAvailable,
    required this.criticalRecovery,
    required this.degradedRecovery,
    required this.sourceRows,
    this.diagnostics,
  });

  final ConnectionEndpointState agentApi;
  final ConnectionEndpointState daemonApi;
  final ConnectionEndpointState liveStream;
  final RuntimeMode runtimeMode;
  final ConnectionOverallStatus overall;
  final bool controlsLocked;
  final bool commandReady;
  final bool daemonStartAvailable;
  final bool criticalRecovery;
  final bool degradedRecovery;
  final List<ConnectionSourceSummary> sourceRows;
  final String? diagnostics;
}

class ConnectionSummary {
  const ConnectionSummary({
    required this.overall,
    required this.tone,
    required this.sources,
    required this.display,
    required this.authority,
    this.detail,
  });

  final ConnectionOverallStatus overall;
  final StatusTone tone;
  final List<ConnectionSourceSummary> sources;
  final ConnectionDisplayState display;
  final ConnectionAuthoritySnapshot authority;
  final String? detail;

  ConnectionSourceSummary source(ConnectionSourceId id) {
    return sources.firstWhere((source) => source.id == id);
  }
}

ConnectionSummary buildConnectionSummary({
  required OverviewState overviewState,
  required LiveMonitoringState liveState,
  required RuntimeMode runtimeMode,
  bool initializing = false,
  bool backendReady = true,
  ConnectionAttemptSnapshot? connectionAttempt,
}) {
  final criticalRecovery = _criticalRecoveryActive(overviewState);
  final api = _apiSource(overviewState, initializing);
  final live = _liveSource(liveState);
  final runtime = _runtimeSource(
    runtimeMode,
    recovering:
        overviewState.recoveryMode == OverviewRecoveryMode.daemonRestart ||
        overviewState.recoveryMode == OverviewRecoveryMode.agentRestart ||
        (criticalRecovery &&
            (overviewState.recoveringEndpointIds.contains('daemon.status') ||
                overviewState.confirmedFailedEndpointIds.contains(
                  'daemon.status',
                ))),
  );
  final authority = _authoritySnapshot(
    overviewState: overviewState,
    api: api,
    live: live,
    runtime: runtime,
    runtimeMode: runtimeMode,
    initializing: initializing,
    backendReady: backendReady,
  );
  final display = _displayState(
    overviewState: overviewState,
    authority: authority,
    initializing: initializing,
    backendReady: backendReady,
    connectionAttempt: connectionAttempt,
  );

  return ConnectionSummary(
    overall: display.overallStatus,
    tone: display.tone,
    sources: display.sourceRows,
    display: display,
    authority: authority,
    detail: display.diagnosticText,
  );
}

ConnectionSourceSummary _apiSource(OverviewState state, bool initializing) {
  final agentRecovering =
      state.recoveringEndpointIds.contains('agent.health') ||
      state.recoveryMode == OverviewRecoveryMode.agentRestart;
  if (agentRecovering) {
    return ConnectionSourceSummary(
      id: ConnectionSourceId.agentApi,
      status: ConnectionOverallStatus.recovering,
      tone: _toneFor(ConnectionOverallStatus.recovering),
      detail: state.recoveryLabel ?? state.errorMessage,
    );
  }
  if (initializing || state.snapshot == null) {
    return const ConnectionSourceSummary(
      id: ConnectionSourceId.agentApi,
      status: ConnectionOverallStatus.probing,
      tone: StatusTone.info,
    );
  }
  if (state.pollInFlight && state.snapshot != null) {
    final status = _statusFromSnapshot(state.snapshot!);
    return ConnectionSourceSummary(
      id: ConnectionSourceId.agentApi,
      status: status,
      tone: _toneFor(status),
      detail: state.errorMessage,
    );
  }
  final agentHealth = state.snapshot?.result('agent.health');
  if (agentHealth != null) {
    final status = agentHealth.ok
        ? ConnectionOverallStatus.online
        : ConnectionOverallStatus.offline;
    return ConnectionSourceSummary(
      id: ConnectionSourceId.agentApi,
      status: status,
      tone: _toneFor(status),
      detail: agentHealth.error ?? state.errorMessage,
    );
  }
  final status = switch (state.status) {
    OverviewPollingStatus.idle => ConnectionOverallStatus.offline,
    OverviewPollingStatus.polling => ConnectionOverallStatus.probing,
    OverviewPollingStatus.ready => ConnectionOverallStatus.online,
    OverviewPollingStatus.recovering => ConnectionOverallStatus.probing,
    OverviewPollingStatus.offline => ConnectionOverallStatus.offline,
    OverviewPollingStatus.error => ConnectionOverallStatus.degraded,
  };
  return ConnectionSourceSummary(
    id: ConnectionSourceId.agentApi,
    status: status,
    tone: _toneFor(status),
    detail: state.errorMessage,
  );
}

ConnectionDisplayState _displayState({
  required OverviewState overviewState,
  required ConnectionAuthoritySnapshot authority,
  required bool initializing,
  required bool backendReady,
  ConnectionAttemptSnapshot? connectionAttempt,
}) {
  final diagnosticText = authority.diagnostics;
  if (connectionAttempt?.manualRetryRequired == true) {
    return ConnectionDisplayState(
      phase: ConnectionDisplayPhase.timedOut,
      overallStatus: ConnectionOverallStatus.timedOut,
      tone: StatusTone.bad,
      controlsLocked: true,
      commandReady: false,
      sourceRows: authority.sourceRows,
      diagnosticText: connectionAttempt?.errorCode ?? diagnosticText,
    );
  }
  if (connectionAttempt?.active == true) {
    return ConnectionDisplayState(
      phase: ConnectionDisplayPhase.reconnecting,
      overallStatus: ConnectionOverallStatus.recovering,
      tone: StatusTone.info,
      controlsLocked: true,
      commandReady: false,
      sourceRows: authority.sourceRows,
      diagnosticText: diagnosticText,
    );
  }
  if (!backendReady &&
      (connectionAttempt == null ||
          connectionAttempt.status == ConnectionAttemptStatus.idle)) {
    return ConnectionDisplayState(
      phase: ConnectionDisplayPhase.disconnected,
      overallStatus: ConnectionOverallStatus.offline,
      tone: StatusTone.bad,
      controlsLocked: true,
      commandReady: false,
      sourceRows: authority.sourceRows,
      diagnosticText: 'computer backend stopped',
    );
  }
  final serviceRecovery =
      overviewState.recoveryMode == OverviewRecoveryMode.daemonRestart ||
      overviewState.recoveryMode == OverviewRecoveryMode.agentRestart;
  final reconnecting = initializing || authority.criticalRecovery;

  if (serviceRecovery || reconnecting) {
    final phase = serviceRecovery
        ? ConnectionDisplayPhase.serviceRecovery
        : ConnectionDisplayPhase.reconnecting;
    return ConnectionDisplayState(
      phase: phase,
      overallStatus: ConnectionOverallStatus.recovering,
      tone: StatusTone.info,
      controlsLocked: authority.controlsLocked,
      commandReady: authority.commandReady,
      sourceRows: authority.sourceRows,
      diagnosticText: diagnosticText,
    );
  }

  final rawOverall = authority.overall;
  final disconnected = rawOverall == ConnectionOverallStatus.offline;
  final degraded =
      rawOverall == ConnectionOverallStatus.degraded ||
      rawOverall == ConnectionOverallStatus.fallback ||
      overviewState.status == OverviewPollingStatus.error;
  final phase = disconnected
      ? ConnectionDisplayPhase.disconnected
      : degraded
      ? ConnectionDisplayPhase.degraded
      : ConnectionDisplayPhase.online;
  return ConnectionDisplayState(
    phase: phase,
    overallStatus: rawOverall,
    tone: _toneFor(rawOverall),
    controlsLocked: authority.controlsLocked,
    commandReady: authority.commandReady,
    sourceRows: authority.sourceRows,
    diagnosticText: diagnosticText,
  );
}

bool _agentHealthOk(OverviewState state) {
  final edge = _edgeStatus(state);
  final connections = _record(edge?['connections']);
  final machineAgent = _record(connections?['machineAgent']);
  if (machineAgent != null) return machineAgent['state'] == 'online';
  final agentHealth = state.snapshot?.result('agent.health');
  if (agentHealth != null) return agentHealth.ok;
  return state.status == OverviewPollingStatus.ready ||
      state.status == OverviewPollingStatus.error;
}

String? _diagnosticText(OverviewState state, ConnectionSourceSummary api) {
  final edge = _edgeStatus(state);
  final issues = edge?['issues'];
  if (issues is List) {
    for (final value in issues) {
      final issue = _record(value);
      if (issue == null) continue;
      final code = issue['code']?.toString();
      final summary = issue['summary']?.toString();
      final blocking = issue['blockingCapabilities'];
      final blocksVideo =
          blocking is List &&
          blocking.any((value) => value.toString().contains('video'));
      if (blocksVideo ||
          code == 'edge_native_video_publish_failed' ||
          code == 'edge_livekit_track_missing') {
        final detail = [
          if (code != null && code.isNotEmpty) code,
          if (summary != null && summary.isNotEmpty) summary,
        ].join(': ');
        return 'Control online; live video publishing failed${detail.isEmpty ? '' : ': $detail'}';
      }
      if (code != null && code.isNotEmpty) {
        return summary == null || summary.isEmpty ? code : '$code: $summary';
      }
    }
  }
  if (state.confirmedFailedEndpointIds.isNotEmpty) {
    final endpoints = state.confirmedFailedEndpointIds.toList(growable: false)
      ..sort();
    return 'confirmed failure: ${endpoints.join(', ')}';
  }
  if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
    return state.errorMessage;
  }
  return api.detail;
}

ConnectionAuthoritySnapshot _authoritySnapshot({
  required OverviewState overviewState,
  required ConnectionSourceSummary api,
  required ConnectionSourceSummary live,
  required ConnectionSourceSummary runtime,
  required RuntimeMode runtimeMode,
  required bool initializing,
  required bool backendReady,
}) {
  final agentApi = _endpointStateFor(api.status);
  final daemonApi = _daemonEndpointState(overviewState, runtimeMode);
  final liveStream = _endpointStateFor(live.status);
  final serviceRecovery =
      overviewState.recoveryMode == OverviewRecoveryMode.daemonRestart ||
      overviewState.recoveryMode == OverviewRecoveryMode.agentRestart;
  final criticalRecovery = _criticalRecoveryActive(overviewState);
  final degradedRecovery =
      overviewState.isRecovering && !serviceRecovery && !criticalRecovery;
  final controlsLocked =
      initializing || !backendReady || serviceRecovery || criticalRecovery;
  final commandReady = _agentHealthOk(overviewState) && !controlsLocked;
  final daemonStartAvailable =
      commandReady &&
      daemonApi == ConnectionEndpointState.unreachable &&
      runtimeMode == RuntimeMode.daemonUnreachable;
  // Edge is the authority for robot connectivity. The optional telemetry
  // WebSocket must never appear as a third, conflicting connection source.
  final sourceRows = [api, runtime];
  final overall = !backendReady
      ? ConnectionOverallStatus.offline
      : _authorityOverall(
          overviewState: overviewState,
          api: api,
          live: live,
          runtime: runtime,
          agentApi: agentApi,
          daemonApi: daemonApi,
          initializing: initializing,
          criticalRecovery: serviceRecovery || criticalRecovery,
          degradedRecovery: degradedRecovery,
        );
  return ConnectionAuthoritySnapshot(
    agentApi: agentApi,
    daemonApi: daemonApi,
    liveStream: liveStream,
    runtimeMode: runtimeMode,
    overall: overall,
    controlsLocked: controlsLocked,
    commandReady: commandReady,
    daemonStartAvailable: daemonStartAvailable,
    criticalRecovery: serviceRecovery || criticalRecovery,
    degradedRecovery: degradedRecovery,
    sourceRows: sourceRows,
    diagnostics: _diagnosticText(overviewState, api),
  );
}

ConnectionEndpointState _endpointStateFor(ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => ConnectionEndpointState.online,
    ConnectionOverallStatus.degraded => ConnectionEndpointState.degraded,
    ConnectionOverallStatus.offline => ConnectionEndpointState.unreachable,
    ConnectionOverallStatus.probing => ConnectionEndpointState.probing,
    ConnectionOverallStatus.recovering => ConnectionEndpointState.recovering,
    ConnectionOverallStatus.fallback => ConnectionEndpointState.degraded,
    ConnectionOverallStatus.timedOut => ConnectionEndpointState.unreachable,
  };
}

ConnectionEndpointState _daemonEndpointState(
  OverviewState state,
  RuntimeMode runtimeMode,
) {
  if (state.recoveryMode == OverviewRecoveryMode.daemonRestart ||
      state.recoveringEndpointIds.contains('daemon.status')) {
    return ConnectionEndpointState.recovering;
  }
  final edge = _edgeStatus(state);
  final connections = _record(edge?['connections']);
  final robotDaemon = _record(connections?['robotDaemon']);
  if (robotDaemon != null) {
    return robotDaemon['state'] == 'online'
        ? ConnectionEndpointState.online
        : ConnectionEndpointState.unreachable;
  }
  final daemonStatus = state.snapshot?.result('daemon.status');
  if (daemonStatus != null) {
    if (!daemonStatus.ok || _daemonStatusUnreachable(daemonStatus.data)) {
      return ConnectionEndpointState.unreachable;
    }
    return ConnectionEndpointState.online;
  }
  final snapshot = state.snapshot?.result('agent.snapshot');
  if (snapshot != null &&
      snapshot.ok &&
      _agentSnapshotDaemonReachable(snapshot.data) == false) {
    return ConnectionEndpointState.unreachable;
  }
  if (runtimeMode == RuntimeMode.daemonUnreachable) {
    return ConnectionEndpointState.unreachable;
  }
  if (state.snapshot == null || state.status == OverviewPollingStatus.polling) {
    return ConnectionEndpointState.probing;
  }
  return ConnectionEndpointState.degraded;
}

ConnectionOverallStatus _authorityOverall({
  required OverviewState overviewState,
  required ConnectionSourceSummary api,
  required ConnectionSourceSummary live,
  required ConnectionSourceSummary runtime,
  required ConnectionEndpointState agentApi,
  required ConnectionEndpointState daemonApi,
  required bool initializing,
  required bool criticalRecovery,
  required bool degradedRecovery,
}) {
  if (initializing) return ConnectionOverallStatus.probing;
  if (criticalRecovery) return ConnectionOverallStatus.recovering;
  final edgeOverall = _edgeOverallStatus(overviewState);
  if (edgeOverall != null) return edgeOverall;
  if (agentApi == ConnectionEndpointState.unreachable) {
    return ConnectionOverallStatus.offline;
  }
  if (api.status == ConnectionOverallStatus.probing ||
      runtime.status == ConnectionOverallStatus.probing) {
    return ConnectionOverallStatus.probing;
  }
  if (agentApi == ConnectionEndpointState.online &&
      daemonApi == ConnectionEndpointState.online &&
      overviewState.status != OverviewPollingStatus.error &&
      !degradedRecovery) {
    return ConnectionOverallStatus.online;
  }
  return ConnectionOverallStatus.degraded;
}

ConnectionOverallStatus? _edgeOverallStatus(OverviewState state) {
  final value = _edgeStatus(state)?['overall']?.toString().toLowerCase();
  return switch (value) {
    'ready' => ConnectionOverallStatus.online,
    'degraded' || 'faulted' => ConnectionOverallStatus.degraded,
    'offline' => ConnectionOverallStatus.offline,
    _ => null,
  };
}

Map<String, Object?>? _edgeStatus(OverviewState state) {
  final result = state.snapshot?.result('edge.status');
  if (result == null || result.failed) return null;
  return _record(result.data);
}

bool _criticalRecoveryActive(OverviewState state) {
  if (state.recoveryMode == OverviewRecoveryMode.daemonRestart ||
      state.recoveryMode == OverviewRecoveryMode.agentRestart) {
    return true;
  }
  if (state.recoveryMode == OverviewRecoveryMode.automaticReconnect) {
    final edge = _edgeStatus(state);
    final connections = _record(edge?['connections']);
    final agent = _record(connections?['machineAgent']);
    final daemon = _record(connections?['robotDaemon']);
    if (agent?['state'] == 'online' && daemon?['state'] == 'online') {
      return false;
    }
    return _hasCriticalEndpoint(state.recoveringEndpointIds) ||
        _hasCriticalEndpoint(state.confirmedFailedEndpointIds);
  }
  return state.status == OverviewPollingStatus.recovering &&
      _hasCriticalEndpoint(state.recoveringEndpointIds);
}

bool _hasCriticalEndpoint(Set<String> endpointIds) {
  return endpointIds.contains('agent.health') ||
      endpointIds.contains('daemon.status');
}

bool _daemonStatusUnreachable(Object? value) {
  final record = _record(value);
  final reachable = _readBool(record, const [
    'daemonReachable',
    'daemon_reachable',
    'running',
    'ready',
    'is_running',
  ]);
  return reachable == false;
}

bool? _agentSnapshotDaemonReachable(Object? value) {
  final record = _record(value);
  return _readBool(record, const ['daemonReachable', 'daemon_reachable']);
}

ConnectionOverallStatus _statusFromSnapshot(MonitoringSnapshot snapshot) {
  if (snapshot.results.isEmpty) return ConnectionOverallStatus.offline;
  final failed = snapshot.results.values
      .where((result) => result.failed)
      .length;
  if (failed == 0) return ConnectionOverallStatus.online;
  if (failed == snapshot.results.length) return ConnectionOverallStatus.offline;
  return ConnectionOverallStatus.degraded;
}

ConnectionSourceSummary _liveSource(LiveMonitoringState state) {
  final status = switch (state.connection.status) {
    LiveConnectionStatus.idle => ConnectionOverallStatus.offline,
    LiveConnectionStatus.connecting => ConnectionOverallStatus.probing,
    LiveConnectionStatus.live => ConnectionOverallStatus.online,
    LiveConnectionStatus.fallback => ConnectionOverallStatus.fallback,
    LiveConnectionStatus.offline => ConnectionOverallStatus.offline,
    LiveConnectionStatus.error => ConnectionOverallStatus.degraded,
    LiveConnectionStatus.timedOut => ConnectionOverallStatus.timedOut,
  };
  return ConnectionSourceSummary(
    id: ConnectionSourceId.liveStream,
    status: status,
    tone: _toneFor(status),
    detail: state.connection.errorDetail,
  );
}

ConnectionSourceSummary _runtimeSource(
  RuntimeMode mode, {
  required bool recovering,
}) {
  final status = recovering
      ? ConnectionOverallStatus.recovering
      : switch (mode) {
          RuntimeMode.active => ConnectionOverallStatus.online,
          RuntimeMode.deepStandby => ConnectionOverallStatus.degraded,
          RuntimeMode.daemonUnreachable => ConnectionOverallStatus.offline,
        };
  return ConnectionSourceSummary(
    id: ConnectionSourceId.runtime,
    status: status,
    tone: _toneFor(status),
  );
}

StatusTone _toneFor(ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => StatusTone.good,
    ConnectionOverallStatus.degraded => StatusTone.warn,
    ConnectionOverallStatus.offline => StatusTone.bad,
    ConnectionOverallStatus.probing => StatusTone.info,
    ConnectionOverallStatus.recovering => StatusTone.info,
    ConnectionOverallStatus.fallback => StatusTone.warn,
    ConnectionOverallStatus.timedOut => StatusTone.bad,
  };
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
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
        'unreachable',
      ].contains(normalized)) {
        return false;
      }
    }
  }
  return null;
}
