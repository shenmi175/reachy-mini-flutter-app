import '../features/monitoring/live_monitoring_controller.dart';
import '../features/overview/overview_controller.dart';
import '../services/monitoring/live_models.dart';
import '../services/monitoring/monitoring_snapshot.dart';
import '../services/monitoring/runtime_mode.dart';
import '../shared/widgets/widgets.dart';

enum ConnectionOverallStatus {
  online,
  degraded,
  offline,
  probing,
  recovering,
  fallback,
}

enum ConnectionSourceId { agentApi, liveStream, runtime }

enum ConnectionDisplayPhase {
  online,
  reconnecting,
  serviceRecovery,
  degraded,
  disconnected,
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
  );
  final display = _displayState(
    overviewState: overviewState,
    authority: authority,
    initializing: initializing,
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
}) {
  final diagnosticText = authority.diagnostics;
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
  final agentHealth = state.snapshot?.result('agent.health');
  if (agentHealth != null) return agentHealth.ok;
  return state.status == OverviewPollingStatus.ready ||
      state.status == OverviewPollingStatus.error;
}

String? _diagnosticText(
  OverviewState state,
  ConnectionSourceSummary api,
  ConnectionSourceSummary live,
) {
  if (state.confirmedFailedEndpointIds.isNotEmpty) {
    final endpoints = state.confirmedFailedEndpointIds.toList(growable: false)
      ..sort();
    return 'confirmed failure: ${endpoints.join(', ')}';
  }
  if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
    return state.errorMessage;
  }
  return _overallDetail(api, live);
}

ConnectionAuthoritySnapshot _authoritySnapshot({
  required OverviewState overviewState,
  required ConnectionSourceSummary api,
  required ConnectionSourceSummary live,
  required ConnectionSourceSummary runtime,
  required RuntimeMode runtimeMode,
  required bool initializing,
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
  final controlsLocked = initializing || serviceRecovery || criticalRecovery;
  final commandReady = _agentHealthOk(overviewState) && !controlsLocked;
  final daemonStartAvailable =
      commandReady &&
      daemonApi == ConnectionEndpointState.unreachable &&
      runtimeMode == RuntimeMode.daemonUnreachable;
  final sourceRows = [api, live, runtime];
  final overall = _authorityOverall(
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
    diagnostics: _diagnosticText(overviewState, api, live),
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
  if (live.status == ConnectionOverallStatus.fallback &&
      agentApi != ConnectionEndpointState.unreachable) {
    return ConnectionOverallStatus.fallback;
  }
  if (agentApi == ConnectionEndpointState.unreachable &&
      live.status == ConnectionOverallStatus.offline) {
    return ConnectionOverallStatus.offline;
  }
  if (api.status == ConnectionOverallStatus.probing ||
      live.status == ConnectionOverallStatus.probing ||
      runtime.status == ConnectionOverallStatus.probing) {
    return ConnectionOverallStatus.probing;
  }
  if (agentApi == ConnectionEndpointState.online &&
      daemonApi == ConnectionEndpointState.online &&
      live.status == ConnectionOverallStatus.online &&
      overviewState.status != OverviewPollingStatus.error &&
      !degradedRecovery) {
    return ConnectionOverallStatus.online;
  }
  if (live.status == ConnectionOverallStatus.fallback) {
    return ConnectionOverallStatus.fallback;
  }
  return ConnectionOverallStatus.degraded;
}

bool _criticalRecoveryActive(OverviewState state) {
  if (state.recoveryMode == OverviewRecoveryMode.daemonRestart ||
      state.recoveryMode == OverviewRecoveryMode.agentRestart) {
    return true;
  }
  if (state.recoveryMode == OverviewRecoveryMode.automaticReconnect) {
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
          RuntimeMode.testbenchOffline => ConnectionOverallStatus.degraded,
        };
  return ConnectionSourceSummary(
    id: ConnectionSourceId.runtime,
    status: status,
    tone: _toneFor(status),
  );
}

String? _overallDetail(
  ConnectionSourceSummary api,
  ConnectionSourceSummary live,
) {
  if (api.detail != null && api.detail!.isNotEmpty) return api.detail;
  if (live.detail != null && live.detail!.isNotEmpty) return live.detail;
  return null;
}

StatusTone _toneFor(ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => StatusTone.good,
    ConnectionOverallStatus.degraded => StatusTone.warn,
    ConnectionOverallStatus.offline => StatusTone.bad,
    ConnectionOverallStatus.probing => StatusTone.info,
    ConnectionOverallStatus.recovering => StatusTone.info,
    ConnectionOverallStatus.fallback => StatusTone.warn,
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
