import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/app/connection_summary.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/monitoring/live_monitoring_controller.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_controller.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/live_models.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/runtime_mode.dart';
import 'package:reachy_mini_flutter/src/services/runtime/connection_attempt_controller.dart';

void main() {
  test('reports online from Edge API and runtime authority', () {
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
      summary.sources.map((source) => source.id),
      isNot(contains(ConnectionSourceId.liveStream)),
    );
  });

  test('locks controls when the computer backend is not fully ready', () {
    final summary = buildConnectionSummary(
      overviewState: _overview(OverviewPollingStatus.ready),
      liveState: _live(LiveConnectionStatus.live),
      runtimeMode: RuntimeMode.daemonUnreachable,
      backendReady: false,
    );

    expect(summary.overall, ConnectionOverallStatus.offline);
    expect(summary.authority.controlsLocked, isTrue);
    expect(summary.authority.commandReady, isFalse);
  });

  test('reports API offline regardless of optional telemetry state', () {
    final summary = buildConnectionSummary(
      overviewState: _overview(OverviewPollingStatus.offline),
      liveState: _live(LiveConnectionStatus.live),
      runtimeMode: RuntimeMode.active,
    );

    expect(summary.overall, ConnectionOverallStatus.offline);
    expect(
      summary.source(ConnectionSourceId.agentApi).status,
      ConnectionOverallStatus.offline,
    );
    expect(summary.authority.liveStream, ConnectionEndpointState.online);
  });

  test('uses Edge unified status as authority over telemetry transport', () {
    final timestamp = DateTime(2026, 7, 12, 23);
    final summary = buildConnectionSummary(
      overviewState: OverviewState(
        status: OverviewPollingStatus.ready,
        pollInFlight: false,
        summaries: const [],
        snapshot: MonitoringSnapshot(
          timestamp: timestamp,
          results: {
            'edge.status': ApiResult<Object?>(
              ok: true,
              data: {
                'overall': 'ready',
                'connections': {
                  'machineAgent': {'state': 'online'},
                  'robotDaemon': {'state': 'online'},
                },
              },
              latencyMs: 2,
              timestamp: timestamp,
            ),
          },
        ),
      ),
      liveState: _live(LiveConnectionStatus.offline),
      runtimeMode: RuntimeMode.active,
    );

    expect(summary.overall, ConnectionOverallStatus.online);
    expect(summary.authority.agentApi, ConnectionEndpointState.online);
    expect(summary.authority.daemonApi, ConnectionEndpointState.online);
    expect(summary.authority.commandReady, isTrue);
  });

  test(
    'reports the exact media publisher issue while control stays online',
    () {
      final timestamp = DateTime(2026, 7, 20, 10);
      final summary = buildConnectionSummary(
        overviewState: OverviewState(
          status: OverviewPollingStatus.ready,
          pollInFlight: false,
          summaries: const [],
          snapshot: MonitoringSnapshot(
            timestamp: timestamp,
            results: {
              'edge.status': ApiResult<Object?>(
                ok: true,
                data: {
                  'overall': 'degraded',
                  'connections': {
                    'machineAgent': {'state': 'online'},
                    'robotDaemon': {'state': 'online'},
                  },
                  'issues': [
                    {
                      'severity': 'error',
                      'code': 'edge_native_video_publish_failed',
                      'summary': 'Video publishing timed out',
                      'blockingCapabilities': ['live_video'],
                    },
                  ],
                },
                latencyMs: 2,
                timestamp: timestamp,
              ),
            },
          ),
        ),
        liveState: _live(LiveConnectionStatus.offline),
        runtimeMode: RuntimeMode.active,
      );

      expect(summary.overall, ConnectionOverallStatus.degraded);
      expect(summary.authority.agentApi, ConnectionEndpointState.online);
      expect(summary.authority.daemonApi, ConnectionEndpointState.online);
      expect(summary.detail, contains('edge_native_video_publish_failed'));
      expect(summary.detail, contains('live video publishing failed'));
    },
  );

  test('ignores optional telemetry fallback for overall state', () {
    final summary = buildConnectionSummary(
      overviewState: _overview(OverviewPollingStatus.ready),
      liveState: _live(LiveConnectionStatus.fallback),
      runtimeMode: RuntimeMode.active,
    );

    expect(summary.overall, ConnectionOverallStatus.online);
    expect(summary.authority.liveStream, ConnectionEndpointState.degraded);
  });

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
    expect(summary.overall, ConnectionOverallStatus.online);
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
      ConnectionOverallStatus.online,
    );
    expect(summary.authority.liveStream, ConnectionEndpointState.degraded);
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
      ConnectionOverallStatus.online,
    );
  });

  test(
    'keeps controls unlocked when health and daemon are online but snapshot degrades',
    () {
      final timestamp = DateTime(2026, 6, 27, 10);
      final summary = buildConnectionSummary(
        overviewState: OverviewState(
          status: OverviewPollingStatus.error,
          pollInFlight: false,
          summaries: const [],
          snapshot: MonitoringSnapshot(
            timestamp: timestamp,
            results: {
              'agent.health': ApiResult<Object?>(
                ok: true,
                data: {'version': '0.1.0'},
                latencyMs: 5,
                timestamp: timestamp,
              ),
              'daemon.status': ApiResult<Object?>(
                ok: true,
                data: {'state': 'running'},
                latencyMs: 5,
                timestamp: timestamp,
              ),
              'agent.snapshot': ApiResult<Object?>(
                ok: false,
                error: 'request timed out after 5000ms',
                latencyMs: 5000,
                timestamp: timestamp,
              ),
            },
          ),
          confirmedFailedEndpointIds: {'agent.snapshot'},
          errorMessage: 'confirmed failure: agent.snapshot',
        ),
        liveState: _live(LiveConnectionStatus.live),
        runtimeMode: RuntimeMode.active,
      );

      expect(summary.authority.agentApi, ConnectionEndpointState.online);
      expect(summary.authority.daemonApi, ConnectionEndpointState.online);
      expect(summary.display.phase, ConnectionDisplayPhase.degraded);
      expect(summary.display.controlsLocked, isFalse);
      expect(summary.display.commandReady, isTrue);
      expect(summary.authority.daemonStartAvailable, isFalse);
    },
  );

  test('only shows daemon start when daemon is confirmed unreachable', () {
    final timestamp = DateTime(2026, 6, 27, 10);
    final summary = buildConnectionSummary(
      overviewState: OverviewState(
        status: OverviewPollingStatus.offline,
        pollInFlight: false,
        summaries: const [],
        snapshot: MonitoringSnapshot(
          timestamp: timestamp,
          results: {
            'agent.health': ApiResult<Object?>(
              ok: true,
              data: {'version': '0.1.0'},
              latencyMs: 5,
              timestamp: timestamp,
            ),
            'daemon.status': ApiResult<Object?>(
              ok: false,
              error: 'offline',
              latencyMs: 5,
              timestamp: timestamp,
            ),
          },
        ),
        confirmedFailedEndpointIds: {'daemon.status'},
      ),
      liveState: _live(LiveConnectionStatus.offline),
      runtimeMode: RuntimeMode.daemonUnreachable,
    );

    expect(summary.authority.daemonApi, ConnectionEndpointState.unreachable);
    expect(summary.display.controlsLocked, isFalse);
    expect(summary.display.commandReady, isTrue);
    expect(summary.authority.daemonStartAvailable, isTrue);
  });

  test('persistent timeout is never presented as recovering', () {
    final attempt = ConnectionAttemptSnapshot(
      status: ConnectionAttemptStatus.timedOut,
      failedStage: ConnectionStageId.edge,
      manualRetryRequired: true,
      errorCode: 'backend_edge_connection_timeout',
      stages: [
        const ConnectionStageSnapshot(
          id: ConnectionStageId.livekit,
          status: ConnectionStageStatus.succeeded,
        ),
        const ConnectionStageSnapshot(
          id: ConnectionStageId.edge,
          status: ConnectionStageStatus.timedOut,
        ),
        for (final id in ConnectionStageId.values.skip(2))
          ConnectionStageSnapshot(id: id),
      ],
    );
    final summary = buildConnectionSummary(
      overviewState: _overview(OverviewPollingStatus.recovering),
      liveState: _live(LiveConnectionStatus.fallback),
      runtimeMode: RuntimeMode.daemonUnreachable,
      backendReady: false,
      connectionAttempt: attempt,
    );

    expect(summary.overall, ConnectionOverallStatus.timedOut);
    expect(summary.display.phase, ConnectionDisplayPhase.timedOut);
    expect(summary.display.busy, isFalse);
    expect(summary.display.diagnosticText, 'backend_edge_connection_timeout');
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
        if (status != OverviewPollingStatus.offline)
          'daemon.status': ApiResult<Object?>(
            ok: true,
            data: {'state': 'running'},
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
