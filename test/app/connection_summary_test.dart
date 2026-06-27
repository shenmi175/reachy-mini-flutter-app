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
}

OverviewState _overview(OverviewPollingStatus status) {
  final timestamp = DateTime(2026, 6, 27, 10);
  return OverviewState(
    status: status,
    pollInFlight: false,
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
  );
}

LiveMonitoringState _live(LiveConnectionStatus status) {
  return LiveMonitoringState(connection: LiveConnectionState(status: status));
}
