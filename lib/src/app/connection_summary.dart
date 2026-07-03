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

class ConnectionSummary {
  const ConnectionSummary({
    required this.overall,
    required this.tone,
    required this.sources,
    required this.display,
    this.detail,
  });

  final ConnectionOverallStatus overall;
  final StatusTone tone;
  final List<ConnectionSourceSummary> sources;
  final ConnectionDisplayState display;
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
  final api = _apiSource(overviewState, initializing);
  final live = _liveSource(liveState);
  final runtime = _runtimeSource(
    runtimeMode,
    recovering: overviewState.isRecovering,
  );
  final display = _displayState(
    overviewState: overviewState,
    api: api,
    live: live,
    runtime: runtime,
    initializing: initializing,
  );

  return ConnectionSummary(
    overall: display.overallStatus,
    tone: display.tone,
    sources: display.sourceRows,
    display: display,
    detail: display.diagnosticText,
  );
}

ConnectionSourceSummary _apiSource(OverviewState state, bool initializing) {
  if (state.isRecovering) {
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
  final status = switch (state.status) {
    OverviewPollingStatus.idle => ConnectionOverallStatus.offline,
    OverviewPollingStatus.polling => ConnectionOverallStatus.probing,
    OverviewPollingStatus.ready => ConnectionOverallStatus.online,
    OverviewPollingStatus.recovering => ConnectionOverallStatus.recovering,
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
  required ConnectionSourceSummary api,
  required ConnectionSourceSummary live,
  required ConnectionSourceSummary runtime,
  required bool initializing,
}) {
  final rawSources = [api, live, runtime];
  final diagnosticText = _diagnosticText(overviewState, api, live);
  final serviceRecovery =
      overviewState.recoveryMode == OverviewRecoveryMode.daemonRestart ||
      overviewState.recoveryMode == OverviewRecoveryMode.agentRestart;
  final reconnecting =
      initializing ||
      overviewState.recoveryMode == OverviewRecoveryMode.automaticReconnect ||
      (overviewState.status == OverviewPollingStatus.recovering &&
          !serviceRecovery);

  if (serviceRecovery || reconnecting) {
    final phase = serviceRecovery
        ? ConnectionDisplayPhase.serviceRecovery
        : ConnectionDisplayPhase.reconnecting;
    return ConnectionDisplayState(
      phase: phase,
      overallStatus: ConnectionOverallStatus.recovering,
      tone: StatusTone.info,
      controlsLocked: true,
      commandReady: false,
      sourceRows: _recoveringSourceRows(
        apiDetail: overviewState.recoveryLabel ?? api.detail,
        liveDetail: live.detail,
      ),
      diagnosticText: diagnosticText,
    );
  }

  final rawOverall = _overallStatus(api, live, initializing);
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
    controlsLocked: false,
    commandReady: _agentHealthOk(overviewState),
    sourceRows: rawSources,
    diagnosticText: diagnosticText,
  );
}

List<ConnectionSourceSummary> _recoveringSourceRows({
  String? apiDetail,
  String? liveDetail,
}) {
  return [
    ConnectionSourceSummary(
      id: ConnectionSourceId.agentApi,
      status: ConnectionOverallStatus.recovering,
      tone: StatusTone.info,
      detail: apiDetail,
    ),
    ConnectionSourceSummary(
      id: ConnectionSourceId.liveStream,
      status: ConnectionOverallStatus.recovering,
      tone: StatusTone.info,
      detail: liveDetail,
    ),
    const ConnectionSourceSummary(
      id: ConnectionSourceId.runtime,
      status: ConnectionOverallStatus.recovering,
      tone: StatusTone.info,
    ),
  ];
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

ConnectionOverallStatus _overallStatus(
  ConnectionSourceSummary api,
  ConnectionSourceSummary live,
  bool initializing,
) {
  if (initializing) return ConnectionOverallStatus.probing;
  if (api.status == ConnectionOverallStatus.recovering ||
      live.status == ConnectionOverallStatus.recovering) {
    return ConnectionOverallStatus.recovering;
  }
  if (api.status == ConnectionOverallStatus.online &&
      live.status == ConnectionOverallStatus.online) {
    return ConnectionOverallStatus.online;
  }
  if (live.status == ConnectionOverallStatus.fallback &&
      api.status != ConnectionOverallStatus.offline) {
    return ConnectionOverallStatus.fallback;
  }
  if (api.status == ConnectionOverallStatus.probing ||
      live.status == ConnectionOverallStatus.probing) {
    return ConnectionOverallStatus.probing;
  }
  if (api.status == ConnectionOverallStatus.offline &&
      live.status == ConnectionOverallStatus.offline) {
    return ConnectionOverallStatus.offline;
  }
  if (live.status == ConnectionOverallStatus.fallback) {
    return ConnectionOverallStatus.fallback;
  }
  return ConnectionOverallStatus.degraded;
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
