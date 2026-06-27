import '../features/monitoring/live_monitoring_controller.dart';
import '../features/overview/overview_controller.dart';
import '../services/monitoring/live_models.dart';
import '../services/monitoring/runtime_mode.dart';
import '../shared/widgets/widgets.dart';

enum ConnectionOverallStatus { online, degraded, offline, probing, fallback }

enum ConnectionSourceId { agentApi, liveStream, runtime }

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

class ConnectionSummary {
  const ConnectionSummary({
    required this.overall,
    required this.tone,
    required this.sources,
    this.detail,
  });

  final ConnectionOverallStatus overall;
  final StatusTone tone;
  final List<ConnectionSourceSummary> sources;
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
  final runtime = _runtimeSource(runtimeMode);
  final overall = _overallStatus(api, live, initializing);

  return ConnectionSummary(
    overall: overall,
    tone: _toneFor(overall),
    sources: [api, live, runtime],
    detail: _overallDetail(api, live),
  );
}

ConnectionSourceSummary _apiSource(OverviewState state, bool initializing) {
  if (initializing || state.pollInFlight) {
    return const ConnectionSourceSummary(
      id: ConnectionSourceId.agentApi,
      status: ConnectionOverallStatus.probing,
      tone: StatusTone.info,
    );
  }
  final status = switch (state.status) {
    OverviewPollingStatus.idle => ConnectionOverallStatus.offline,
    OverviewPollingStatus.polling => ConnectionOverallStatus.probing,
    OverviewPollingStatus.ready => ConnectionOverallStatus.online,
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

ConnectionSourceSummary _runtimeSource(RuntimeMode mode) {
  final status = switch (mode) {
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
  if (api.status == ConnectionOverallStatus.online &&
      live.status == ConnectionOverallStatus.online) {
    return ConnectionOverallStatus.online;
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
    ConnectionOverallStatus.fallback => StatusTone.warn,
  };
}
