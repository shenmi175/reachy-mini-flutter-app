import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/app/connection_summary.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/monitoring/live_monitoring_controller.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_controller.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/live_models.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/runtime_mode.dart';

void main() {
  test('reports online only when API and live stream are online', () {
    final summary = buildConnectionSummary(
      overviewState: _overview(OverviewPollingStatus.ready),
      liveState: _live(LiveConnectionStatus.live),
      runtimeMode: RuntimeMode.active,
    );

    expect(summary.overall, ConnectionOverallStatus.online);
    expect(
      summary.source(ConnectionSourceId.agentApi).status,
      ConnectionOverallStatus.online,
    );
    expect(
      summary.source(ConnectionSourceId.liveStream).status,
      ConnectionOverallStatus.online,
    );
  });

  test('keeps live and API states separate when one side is offline', () {
    final summary = buildConnectionSummary(
      overviewState: _overview(OverviewPollingStatus.offline),
      liveState: _live(LiveConnectionStatus.live),
      runtimeMode: RuntimeMode.active,
    );

    expect(summary.overall, ConnectionOverallStatus.degraded);
    expect(
      summary.source(ConnectionSourceId.agentApi).status,
      ConnectionOverallStatus.offline,
    );
    expect(
      summary.source(ConnectionSourceId.liveStream).status,
      ConnectionOverallStatus.online,
    );
  });

  test(
    'uses fallback overall state when live stream falls back to polling',
    () {
      final summary = buildConnectionSummary(
        overviewState: _overview(OverviewPollingStatus.ready),
        liveState: _live(LiveConnectionStatus.fallback),
        runtimeMode: RuntimeMode.active,
      );

      expect(summary.overall, ConnectionOverallStatus.fallback);
    },
  );

  test('keeps previous API state while a background poll is in flight', () {
    final summary = buildConnectionSummary(
      overviewState: _overview(
        OverviewPollingStatus.polling,
        pollInFlight: true,
      ),
      liveState: _live(LiveConnectionStatus.fallback),
      runtimeMode: RuntimeMode.active,
    );

    expect(
      summary.source(ConnectionSourceId.agentApi).status,
      ConnectionOverallStatus.online,
    );
    expect(summary.overall, ConnectionOverallStatus.fallback);
  });

  test('keeps automatic reconnect display above live fallback state', () {
    final summary = buildConnectionSummary(
      overviewState: _overview(
        OverviewPollingStatus.recovering,
        recoveryMode: OverviewRecoveryMode.automaticReconnect,
        confirmedFailedEndpointIds: {
          'agent.health',
          'agent.snapshot',
          'daemon.status',
        },
      ),
      liveState: _live(LiveConnectionStatus.fallback),
      runtimeMode: RuntimeMode.daemonUnreachable,
    );

    expect(summary.display.phase, ConnectionDisplayPhase.reconnecting);
    expect(summary.display.controlsLocked, isTrue);
    expect(summary.display.commandReady, isFalse);
    expect(summary.overall, ConnectionOverallStatus.recovering);
    expect(
      summary.source(ConnectionSourceId.agentApi).status,
      ConnectionOverallStatus.recovering,
    );
    expect(
      summary.source(ConnectionSourceId.liveStream).status,
      ConnectionOverallStatus.recovering,
    );
    expect(
      summary.source(ConnectionSourceId.runtime).status,
      ConnectionOverallStatus.recovering,
    );
    expect(summary.detail, contains('confirmed failure:'));
  });

  test('reports recovering before transient failures become offline', () {
    final summary = buildConnectionSummary(
      overviewState: _overview(
        OverviewPollingStatus.recovering,
        recoveringEndpointIds: {'agent.health'},
      ),
      liveState: _live(LiveConnectionStatus.live),
      runtimeMode: RuntimeMode.active,
    );

    expect(summary.overall, ConnectionOverallStatus.recovering);
    expect(
      summary.source(ConnectionSourceId.agentApi).status,
      ConnectionOverallStatus.recovering,
    );
    expect(
      summary.source(ConnectionSourceId.agentApi).detail,
      'recovering: agent.health',
    );
    expect(
      summary.source(ConnectionSourceId.runtime).status,
      ConnectionOverallStatus.recovering,
    );
  });
}

OverviewState _overview(
  OverviewPollingStatus status, {
  bool pollInFlight = false,
  Set<String> recoveringEndpointIds = const <String>{},
  Set<String> confirmedFailedEndpointIds = const <String>{},
  OverviewRecoveryMode recoveryMode = OverviewRecoveryMode.none,
}) {
  final timestamp = DateTime(2026, 6, 27, 10);
  return OverviewState(
    status: status,
    pollInFlight: pollInFlight,
    summaries: const [],
    snapshot: MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': ApiResult<Object?>(
          ok: status != OverviewPollingStatus.offline,
          latencyMs: 5,
          timestamp: timestamp,
        ),
      },
    ),
    errorMessage: status == OverviewPollingStatus.error
        ? 'agent.snapshot'
        : null,
    recoveringEndpointIds: recoveringEndpointIds,
    confirmedFailedEndpointIds: confirmedFailedEndpointIds,
    recoveryMode: recoveryMode,
  );
}

LiveMonitoringState _live(LiveConnectionStatus status) {
  return LiveMonitoringState(connection: LiveConnectionState(status: status));
}
