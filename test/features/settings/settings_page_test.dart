import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/app/connection_summary.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/control/command_controller.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_controller.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_summary.dart';
import 'package:reachy_mini_flutter/src/features/settings/settings_controller.dart';
import 'package:reachy_mini_flutter/src/features/settings/settings_page.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/runtime_mode.dart';
import 'package:reachy_mini_flutter/src/services/runtime/edge_runtime_controller.dart';
import 'package:reachy_mini_flutter/src/shared/theme/console_theme.dart';
import 'package:reachy_mini_flutter/src/shared/widgets/widgets.dart';

void main() {
  testWidgets(
    'offline backend overrides stale status and separates host processes',
    (tester) async {
      _useDesktopSize(tester);
      var requests = 0;
      final controller = SettingsController(
        httpClient: ReachyHttpClient(
          client: MockClient((_) async {
            requests += 1;
            return http.Response('{}', 503);
          }),
        ),
        eventLog: EventLogController(),
      );
      addTearDown(controller.dispose);
      final stable = _edgeSnapshot();
      final failedProbe = _failedEdgeSnapshot();
      const runtime = EdgeRuntimeState(
        status: EdgeRuntimeStatus.offline,
        desiredState: 'off',
        phase: 'off',
        processes: [
          {
            'role': 'external_runtime',
            'pid': 100,
            'parentPid': 10,
            'name': 'Docker Desktop.exe',
            'workingSetBytes': 10485760,
            'ownedByReachy': false,
            'health': 'external_not_managed',
          },
          {
            'role': 'development_toolchain',
            'pid': 200,
            'parentPid': 20,
            'name': 'dart.exe',
            'workingSetBytes': 5242880,
            'ownedByReachy': false,
            'health': 'development_only',
          },
        ],
      );

      await tester.pumpWidget(
        _settingsApp(
          controller: controller,
          overview: _overview(stable, latest: failedProbe, stale: true),
          runtime: runtime,
        ),
      );
      await tester.pump();

      expect(requests, 0);
      expect(find.textContaining('已关闭'), findsOneWidget);
      expect(find.textContaining('Reachy 后端进程已全部停止'), findsOneWidget);
      expect(find.text('外部运行环境 (1)'), findsOneWidget);
      expect(find.text('开发工具 (1)'), findsOneWidget);
      expect(find.textContaining('不受 Reachy 管理'), findsWidgets);
      expect(find.textContaining('仅用于开发'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('settings-section-device')));
      await tester.pumpAndSettle();

      expect(requests, 0);
      expect(find.text('Reachy Cached'), findsOneWidget);
      expect(find.text('上次确认'), findsWidgets);
      expect(find.textContaining('连接断开'), findsAtLeastNWidgets(3));
      expect(find.text('电脑后端连接断开，启动后可扫描机器人。'), findsOneWidget);
      final scan = tester.widget<FilledButton>(
        find.byKey(const ValueKey('settings-robot-discover')),
      );
      expect(scan.onPressed, isNull);
      expect(find.textContaining('SocketException'), findsNothing);
    },
  );

  testWidgets('backend recovery reads discovery state exactly once', (
    tester,
  ) async {
    _useDesktopSize(tester);
    var requests = 0;
    final controller = SettingsController(
      httpClient: ReachyHttpClient(
        client: MockClient((request) async {
          requests += 1;
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/robots');
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'state': 'ready',
                'selectedHardwareId': 'robot-1',
                'candidates': const [],
              },
            }),
            200,
          );
        }),
      ),
      eventLog: EventLogController(),
    );
    addTearDown(controller.dispose);
    final offlineOverview = _overview(
      _edgeSnapshot(),
      latest: _failedEdgeSnapshot(),
      stale: true,
    );
    const offlineRuntime = EdgeRuntimeState(
      status: EdgeRuntimeStatus.offline,
      desiredState: 'off',
      phase: 'off',
    );

    await tester.pumpWidget(
      _settingsApp(
        controller: controller,
        overview: offlineOverview,
        runtime: offlineRuntime,
      ),
    );
    await tester.pump();
    expect(requests, 0);

    final onlineSnapshot = _edgeSnapshot();
    await tester.pumpWidget(
      _settingsApp(
        controller: controller,
        overview: _overview(onlineSnapshot, latest: onlineSnapshot),
        runtime: const EdgeRuntimeState(
          status: EdgeRuntimeStatus.online,
          desiredState: 'on',
          phase: 'running',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(requests, 1);

    await tester.pumpWidget(
      _settingsApp(
        controller: controller,
        overview: _overview(onlineSnapshot, latest: onlineSnapshot),
        runtime: const EdgeRuntimeState(
          status: EdgeRuntimeStatus.online,
          desiredState: 'on',
          phase: 'running',
        ),
      ),
    );
    await tester.pump();
    expect(requests, 1);
  });
}

void _useDesktopSize(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1440, 980);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Widget _settingsApp({
  required SettingsController controller,
  required OverviewState overview,
  required EdgeRuntimeState runtime,
}) {
  return MaterialApp(
    theme: buildConsoleTheme(Brightness.dark),
    home: Scaffold(
      body: SingleChildScrollView(
        child: SettingsPage(
          key: const ValueKey('settings-page-under-test'),
          commandState: const CommandState(),
          config: defaultAppConfig,
          connectionSummary: _connectionSummary,
          controller: controller,
          copy: appCopyZh,
          onCommand:
              (_, _, {required label, required requiresConfirmation}) async {},
          overviewState: overview,
          runtimeMode: RuntimeMode.active,
          edgeRuntimeState: runtime,
          edgeRecoverySupported: true,
          onBackendToggle: () {},
          onBackendRestart: () {},
          onRepairStartupPolicy: () {},
        ),
      ),
    ),
  );
}

OverviewState _overview(
  MonitoringSnapshot snapshot, {
  required MonitoringSnapshot latest,
  bool stale = false,
}) {
  return OverviewState(
    status: stale ? OverviewPollingStatus.offline : OverviewPollingStatus.ready,
    pollInFlight: false,
    snapshot: snapshot,
    latestProbeSnapshot: latest,
    summaries: summarizeOverview(snapshot),
    staleEndpointIds: stale ? const {'edge.status'} : const {},
  );
}

MonitoringSnapshot _edgeSnapshot() {
  final timestamp = DateTime.utc(2026, 7, 22, 14, 30);
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {
      'edge.status': ApiResult<Object?>(
        ok: true,
        status: 200,
        latencyMs: 4,
        timestamp: timestamp,
        data: {
          'observedAt': timestamp.toIso8601String(),
          'service': {'status': 'running', 'version': '0.4.0'},
          'connections': {
            'machineAgent': {
              'state': 'online',
              'url': 'http://192.168.1.108:8044',
              'snapshot': {
                'robot': {
                  'name': 'Reachy Cached',
                  'hardware_id': 'robot-1',
                  'wlan_ip': '192.168.1.108',
                  'version': '1.8.4',
                  'motor_control_mode': 'disabled',
                },
              },
            },
            'robotDaemon': {
              'state': 'online',
              'url': 'http://192.168.1.108:8000',
            },
          },
        },
      ),
    },
  );
}

MonitoringSnapshot _failedEdgeSnapshot() {
  final timestamp = DateTime.utc(2026, 7, 22, 14, 31);
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {
      'edge.status': ApiResult<Object?>(
        ok: false,
        status: 503,
        latencyMs: 2,
        timestamp: timestamp,
        error: 'ClientException with SocketException: connection refused',
      ),
    },
  );
}

const _connectionSummary = ConnectionSummary(
  overall: ConnectionOverallStatus.offline,
  tone: StatusTone.bad,
  sources: [],
  display: ConnectionDisplayState(
    phase: ConnectionDisplayPhase.disconnected,
    overallStatus: ConnectionOverallStatus.offline,
    tone: StatusTone.bad,
    controlsLocked: true,
    commandReady: false,
    sourceRows: [],
  ),
  authority: ConnectionAuthoritySnapshot(
    agentApi: ConnectionEndpointState.unreachable,
    daemonApi: ConnectionEndpointState.unreachable,
    liveStream: ConnectionEndpointState.unreachable,
    runtimeMode: RuntimeMode.daemonUnreachable,
    overall: ConnectionOverallStatus.offline,
    controlsLocked: true,
    commandReady: false,
    daemonStartAvailable: false,
    criticalRecovery: false,
    degradedRecovery: false,
    sourceRows: [],
  ),
);
