import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/app/reachy_mini_app.dart';
import 'package:reachy_mini_flutter/src/app/route_registry.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_client.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';
import 'package:reachy_mini_flutter/src/services/metrics/metrics_models.dart';
import 'package:reachy_mini_flutter/src/services/metrics/metrics_repository.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/snapshot_collector.dart';
import 'package:reachy_mini_flutter/src/services/storage/config_repository.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/fake_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/reachy_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/websocket/app_websocket_transport.dart';
import 'package:reachy_mini_flutter/src/shared/widgets/action_button.dart';

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    SnapshotCollector? snapshotCollector,
    ReachyCommandClient? commandClient,
    MetricsRepository? metricsRepository,
    AppWebSocketTransport? webSocketTransport,
    ReachyWebRtcRuntime? webRtcRuntime,
    bool autoStartLive = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 980);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ReachyMiniApp(
        configRepository: _MemoryConfigRepository(),
        commandClient: commandClient,
        metricsRepository: metricsRepository ?? _FakeMetricsRepository(),
        snapshotCollector:
            snapshotCollector ?? _FakeSnapshotCollector(_onlineSnapshot()),
        webRtcRuntime: webRtcRuntime ?? FakeWebRtcRuntime(),
        webSocketTransport: webSocketTransport ?? _FakeWebSocketTransport(),
        autoStartLive: autoStartLive,
        autoStartMachineLogs: false,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('renders Reachy shell and overview by default', (tester) async {
    await pumpApp(tester);

    expect(find.text('Reachy Mini'), findsOneWidget);
    expect(find.text('Windows 控制台'), findsOneWidget);
    expect(find.text('总览'), findsWidgets);
    expect(find.text('系统状态'), findsOneWidget);
    expect(find.text('查看详情'), findsOneWidget);
    expect(find.text('进入媒体'), findsOneWidget);
    expect(find.text('进入安全'), findsNothing);
    expect(find.text('安全 / 快捷控制'), findsOneWidget);
    expect(find.text('智能体'), findsNothing);
    expect(find.text('Agent 接口'), findsNothing);
    expect(find.text('实时流'), findsNothing);
    expect(find.text('运行态'), findsNothing);
    expect(find.text('实时状态'), findsNothing);
    expect(find.textContaining('连接状态'), findsWidgets);
    expect(find.text('应用日志'), findsOneWidget);
    expect(find.text('机器日志'), findsOneWidget);
  });

  testWidgets('renders all navigation labels', (tester) async {
    await pumpApp(tester);

    final copy = copyForLanguage(AppLanguage.zh);
    for (final route in desktopRoutes) {
      expect(
        find.text(copy.routeLabel(route)),
        findsWidgets,
        reason: 'Missing navigation label ${route.id.name}',
      );
    }
  });

  testWidgets('overview cards navigate to detail pages', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('查看详情'));
    await tester.pumpAndSettle();
    expect(find.text('接口'), findsOneWidget);
    expect(find.text('原始数据'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-overview')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('进入媒体'));
    await tester.pumpAndSettle();
    expect(find.text(appCopyZh.media.library), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-overview')));
    await tester.pumpAndSettle();
    expect(find.text('进入安全'), findsNothing);
  });

  testWidgets('overview log links open diagnostics logs tab', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('查看更多').first);
    await tester.pumpAndSettle();

    expect(find.text(appCopyZh.diagnostics.copyLogs), findsOneWidget);
    expect(find.text(appCopyZh.diagnostics.exportLogs), findsOneWidget);
  });

  testWidgets('tapping media changes the active page', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('nav-media')));
    await tester.pumpAndSettle();

    final copy = copyForLanguage(AppLanguage.zh);
    expect(
      find.text(copy.routeLabel(desktopRouteById(DesktopRouteId.media))),
      findsWidgets,
    );
    expect(find.text(copy.media.camera), findsWidgets);
    expect(find.text(copy.media.library), findsOneWidget);
    expect(find.text(copy.media.audio), findsOneWidget);
    expect(find.text(copy.media.bluetooth), findsOneWidget);
  });

  testWidgets('media page renders four migrated tabs', (tester) async {
    await pumpApp(tester);

    final copy = copyForLanguage(AppLanguage.zh);
    await tester.tap(find.byKey(const ValueKey('nav-media')));
    await tester.pumpAndSettle();

    expect(find.text(copy.media.startCameraLive), findsWidgets);
    await tester.tap(find.text(copy.media.library));
    await tester.pumpAndSettle();
    expect(find.text('Media library root is not ready'), findsOneWidget);

    await tester.tap(find.text(copy.media.audio));
    await tester.pumpAndSettle();
    expect(find.text(copy.media.audioRoutes), findsWidgets);

    await tester.tap(find.text(copy.media.bluetooth));
    await tester.pumpAndSettle();
    expect(find.text(copy.media.bluetoothController), findsWidgets);
  });

  testWidgets('media WebRTC unavailable runtime disables Start', (
    tester,
  ) async {
    await pumpApp(
      tester,
      webRtcRuntime: FakeWebRtcRuntime(
        capabilities: WebRtcRuntimeCapabilities.unavailable(
          'renderer unavailable',
        ),
      ),
    );

    final copy = copyForLanguage(AppLanguage.zh);
    await tester.tap(find.byKey(const ValueKey('nav-media')));
    await tester.pumpAndSettle();

    expect(find.textContaining('renderer unavailable'), findsWidgets);
    final button = tester.widget<ActionButton>(
      find.widgetWithText(ActionButton, copy.media.startCameraLive),
    );
    expect(button.onPressed, isNull);
    expect(find.text('Start live'), findsNothing);
    expect(find.text('Stop live'), findsNothing);
  });

  testWidgets('theme and language controls render and respond', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('theme-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('language-toggle')));
    await tester.pumpAndSettle();

    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Overview polling is connected'), findsNothing);
    expect(find.text('Yaw'), findsNothing);
    expect(find.text('Pitch'), findsNothing);
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
  });

  testWidgets('renders polling and recovering snapshot states', (tester) async {
    final completer = Completer<MonitoringSnapshot>();
    final pendingCollector = _CompleterSnapshotCollector(completer);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 980);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ReachyMiniApp(
        configRepository: _MemoryConfigRepository(),
        snapshotCollector: pendingCollector,
        autoStartLive: false,
        autoStartMachineLogs: false,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('探测中'), findsWidgets);

    completer.complete(_offlineSnapshot());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(find.textContaining(appCopyZh.staleData), findsNothing);
    expect(find.text(appCopyZh.offline), findsNothing);
  });

  testWidgets('refresh invokes manual snapshot polling', (tester) async {
    final collector = _CountingSnapshotCollector(_onlineSnapshot());
    await pumpApp(tester, snapshotCollector: collector);

    final initialCount = collector.count;
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();

    expect(collector.count, initialCount + 1);
  });

  testWidgets('live route changes update topics', (tester) async {
    final transport = _FakeWebSocketTransport();
    await pumpApp(tester, webSocketTransport: transport, autoStartLive: true);

    transport.connection.emit(
      jsonEncode({
        'topic': 'robot',
        'type': 'update',
        'payload': {'state': 'running'},
      }),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nav-media')));
    await tester.pumpAndSettle();

    expect(jsonDecode(transport.connection.sent.last), {
      'subscribe': ['robot', 'media', 'bluetooth', 'audio'],
    });
  });

  testWidgets('trends and motors pages render empty states', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('nav-trends')));
    await tester.pumpAndSettle();
    expect(find.text('系统概览'), findsOneWidget);
    expect(find.text('系统资源趋势'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-motors')));
    await tester.pumpAndSettle();
    expect(find.text('暂无电机遥测'), findsOneWidget);
  });

  testWidgets('diagnostics page renders real tabs', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('nav-diagnostics')));
    await tester.pumpAndSettle();

    expect(find.text('状态'), findsWidgets);
    expect(find.text('接口'), findsOneWidget);
    expect(find.text('原始数据'), findsOneWidget);
    expect(find.text('日志'), findsWidgets);
  });

  testWidgets('trends page renders live sample chart', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('nav-trends')));
    await tester.pumpAndSettle();

    expect(find.text('系统资源趋势'), findsOneWidget);
    expect(find.text('Netdata system.cpu'), findsWidgets);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('disk trends tab renders real Netdata disk and NAS fields', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('nav-trends')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('磁盘与 NAS').last);
    await tester.pumpAndSettle();

    expect(find.text('磁盘 IO 趋势'), findsOneWidget);
    expect(find.text('存储分布'), findsOneWidget);
    expect(find.text('NAS 挂载状态'), findsOneWidget);
    expect(find.text('nas-share'), findsWidgets);
    expect(find.text('ext4'), findsWidgets);
    expect(find.text('最近 IO 事件'), findsOneWidget);
  });

  testWidgets('network trends tab renders real WiFi fields without examples', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('nav-trends')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网络与 WiFi').last);
    await tester.pumpAndSettle();

    expect(find.text('网络流量趋势'), findsOneWidget);
    expect(find.text('连接质量'), findsOneWidget);
    expect(find.text('Reachy-Mini'), findsWidgets);
    expect(find.text('192.168.1.108'), findsWidgets);
    expect(find.text('5 GHz'), findsWidgets);
    expect(find.text('150 Mbps'), findsWidgets);
  });

  testWidgets(
    'trends page keeps a stable unavailable state for missing metrics route',
    (tester) async {
      await pumpApp(
        tester,
        metricsRepository: _UnavailableMetricsRepository(
          'Control Agent metrics endpoint not found: /api/v2/metrics/recent',
        ),
      );

      await tester.tap(find.byKey(const ValueKey('nav-trends')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Control Agent metrics endpoint not found: /api/v2/metrics/recent',
        ),
        findsWidgets,
      );
      expect(find.textContaining('/api/v2/metrics/recent'), findsWidgets);
      expect(find.text('Netdata system.cpu'), findsNothing);
      expect(find.text('Netdata system.ram'), findsNothing);
    },
  );

  testWidgets(
    'process tab uses Netdata process groups and removes polling card',
    (tester) async {
      await pumpApp(tester);

      await tester.tap(find.byKey(const ValueKey('nav-trends')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('进程').last);
      await tester.pumpAndSettle();

      expect(find.text('Reachy daemon'), findsWidgets);
      expect(find.text('Netdata 进程组'), findsOneWidget);
      expect(find.text('CPU 占用 Top 进程组'), findsOneWidget);
      expect(find.text('Agent 进程快照 · 只读'), findsNothing);
      expect(find.text('PID'), findsNothing);
      expect(find.text('轮询'), findsNothing);
    },
  );

  testWidgets('motors page renders live motor rows', (tester) async {
    final transport = _FakeWebSocketTransport();
    await pumpApp(tester, webSocketTransport: transport, autoStartLive: true);

    transport.connection.emit(
      jsonEncode({
        'topic': 'robot',
        'type': 'update',
        'payload': {
          'state': 'running',
          'motors': {
            'neck.yaw': {
              'position': 1.2,
              'target_position': 1.5,
              'temperature': 35,
              'voltage': 12.1,
              'mode': 'ready',
            },
          },
        },
      }),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nav-motors')));
    await tester.pumpAndSettle();

    expect(find.text('neck.yaw'), findsOneWidget);
    expect(find.textContaining('ready'), findsOneWidget);
  });

  testWidgets('overview renders Phase 5 safety controls', (tester) async {
    await pumpApp(tester, commandClient: _RecordingCommandClient());

    expect(find.byKey(const ValueKey('command-stop-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('command-daemon-start')), findsNothing);
    expect(
      find.byKey(const ValueKey('command-daemon-restart')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('command-agent-restart')), findsOneWidget);
    expect(find.byKey(const ValueKey('command-deep-standby')), findsOneWidget);
    expect(find.byKey(const ValueKey('command-resume')), findsNothing);
    expect(find.byKey(const ValueKey('command-motors-gravity')), findsNothing);
  });

  testWidgets('overview deep standby shows wake robot recovery only', (
    tester,
  ) async {
    await pumpApp(
      tester,
      commandClient: _RecordingCommandClient(),
      snapshotCollector: _FakeSnapshotCollector(_deepStandbySnapshot()),
    );

    expect(find.byKey(const ValueKey('command-stop-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('command-resume')), findsOneWidget);
    final daemonRestart = tester.widget<ActionButton>(
      find.byKey(const ValueKey('command-daemon-restart')),
    );
    expect(daemonRestart.onPressed, isNull);
    expect(find.byKey(const ValueKey('command-agent-restart')), findsOneWidget);
    expect(find.byKey(const ValueKey('command-deep-standby')), findsNothing);
    expect(find.byKey(const ValueKey('command-motors-enable')), findsNothing);
    expect(find.byKey(const ValueKey('command-motors-disable')), findsNothing);
    expect(find.byKey(const ValueKey('command-motors-gravity')), findsNothing);
  });

  testWidgets('stop all sends command without confirmation', (tester) async {
    final commands = _RecordingCommandClient();
    await pumpApp(tester, commandClient: commands);

    await tester.tap(find.byKey(const ValueKey('command-stop-all')));
    await tester.pumpAndSettle();

    expect(commands.sent.map((command) => command.id), ['safety.stop_all']);
    expect(find.textContaining('已完成'), findsWidgets);
  });

  testWidgets('deep standby confirms before sending command', (tester) async {
    final commands = _RecordingCommandClient();
    await pumpApp(tester, commandClient: commands);

    await tester.tap(find.byKey(const ValueKey('command-deep-standby')));
    await tester.pumpAndSettle();

    expect(commands.sent, isEmpty);
    expect(find.text('确认 深度待机'), findsOneWidget);

    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();

    expect(commands.sent.single.id, 'robot.deep_standby');
  });

  testWidgets('restart controls require confirmation and lock recovery', (
    tester,
  ) async {
    final commands = _CompleterCommandClient();
    await pumpApp(tester, commandClient: commands);

    await tester.tap(find.byKey(const ValueKey('command-daemon-restart')));
    await tester.pumpAndSettle();
    expect(find.text('确认 重启 daemon'), findsOneWidget);
    await tester.tap(find.text('发送'));
    await tester.pump();

    expect(commands.sent.map((command) => command.id), ['daemon.restart']);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(find.textContaining(appCopyZh.staleData), findsNothing);
    final lockedAgentRestart = tester.widget<ActionButton>(
      find.byKey(const ValueKey('command-agent-restart')),
    );
    expect(lockedAgentRestart.onPressed, isNull);
    commands.complete(
      ReachyCommandResult(
        ok: true,
        commandId: 'daemon.restart',
        timestamp: DateTime(2026, 6, 27, 10),
        latencyMs: 8,
        data: {'ok': true},
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final agentCommands = _RecordingCommandClient();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await pumpApp(tester, commandClient: agentCommands);

    await tester.tap(find.byKey(const ValueKey('command-agent-restart')));
    await tester.pumpAndSettle();
    expect(find.text('确认 重启 Agent'), findsOneWidget);
    await tester.tap(find.text('发送'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(agentCommands.sent.map((command) => command.id), ['agent.restart']);
  });

  testWidgets('restart connection failure keeps recovery window', (
    tester,
  ) async {
    final commands = _ResultCommandClient(
      ReachyCommandResult(
        ok: false,
        commandId: 'daemon.restart',
        timestamp: DateTime(2026, 6, 27, 10),
        latencyMs: 0,
        error: 'All connection attempts failed',
      ),
    );
    await pumpApp(tester, commandClient: commands);

    await tester.tap(find.byKey(const ValueKey('command-daemon-restart')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(commands.sent.map((command) => command.id), ['daemon.restart']);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(find.text(appCopyZh.offline), findsNothing);
    expect(find.textContaining(appCopyZh.staleData), findsNothing);
  });

  testWidgets('transient refresh failure keeps overview layout stable', (
    tester,
  ) async {
    final collector = _QueueSnapshotCollector([
      _onlineSnapshot(),
      _offlineSnapshot(),
    ]);
    await pumpApp(
      tester,
      commandClient: _RecordingCommandClient(),
      snapshotCollector: collector,
    );

    final cardLabel = find.text('系统状态');
    final beforeTop = tester.getTopLeft(cardLabel).dy;

    await tester.tap(find.text(appCopyZh.refresh));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining(appCopyZh.staleData), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(tester.getTopLeft(cardLabel).dy, beforeTop);
  });

  testWidgets('offline Agent disables unsafe commands', (tester) async {
    final collector = _RepeatingSnapshotCollector(_offlineSnapshot());
    await pumpApp(
      tester,
      commandClient: _RecordingCommandClient(),
      snapshotCollector: collector,
    );
    await tester.tap(find.text(appCopyZh.refresh));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text(appCopyZh.refresh));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final button = tester.widget<ActionButton>(
      find.byKey(const ValueKey('command-deep-standby')),
    );
    expect(button.onPressed, isNull);
    expect(find.textContaining(appCopyZh.controlsLockedDetail), findsOneWidget);
    expect(find.textContaining('confirmed failure:'), findsNothing);
  });

  testWidgets('motors page renders motor mode controls', (tester) async {
    await pumpApp(tester, commandClient: _RecordingCommandClient());

    await tester.tap(find.byKey(const ValueKey('nav-motors')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('motors-enable')), findsOneWidget);
    expect(find.byKey(const ValueKey('motors-gravity')), findsNothing);
    expect(find.byKey(const ValueKey('motors-disable')), findsOneWidget);
  });
}

class _MemoryConfigRepository implements ConfigRepository {
  _MemoryConfigRepository() : config = defaultAppConfig;

  AppConfig config;

  @override
  Future<AppConfig> load() async => config;

  @override
  Future<AppConfig> save(AppConfig config) async {
    this.config = config;
    return config;
  }
}

class _FakeSnapshotCollector implements SnapshotCollector {
  const _FakeSnapshotCollector(this.snapshot);

  final MonitoringSnapshot snapshot;

  @override
  Future<MonitoringSnapshot> collect(
    AppConfig config,
    PollBucket bucket,
  ) async {
    return snapshot;
  }
}

class _RecordingCommandClient implements ReachyCommandClient {
  final sent = <ReachyCommandRequest>[];

  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) async {
    sent.add(command);
    return ReachyCommandResult(
      ok: true,
      commandId: command.id,
      timestamp: DateTime(2026, 6, 27, 10),
      latencyMs: 8,
      data: {'ok': true},
    );
  }
}

class _FakeMetricsRepository implements MetricsRepository {
  @override
  Future<MetricsPayload> fetchRecent(
    AppConfig config, {
    required MetricsView view,
    required MetricsRange range,
    String step = 'auto',
  }) async {
    return _metricsPayload(view: view, range: range);
  }

  @override
  Future<MetricsPayload> fetchSummary(AppConfig config) async {
    return _metricsPayload(
      view: MetricsView.overview,
      range: MetricsRange.live,
    );
  }
}

class _UnavailableMetricsRepository implements MetricsRepository {
  const _UnavailableMetricsRepository(this.error);

  final String error;

  @override
  Future<MetricsPayload> fetchRecent(
    AppConfig config, {
    required MetricsView view,
    required MetricsRange range,
    String step = 'auto',
  }) async {
    return MetricsPayload.empty(view: view, range: range, error: error);
  }

  @override
  Future<MetricsPayload> fetchSummary(AppConfig config) async {
    return MetricsPayload.empty(
      view: MetricsView.overview,
      range: MetricsRange.live,
      error: error,
    );
  }
}

class _CompleterCommandClient implements ReachyCommandClient {
  final sent = <ReachyCommandRequest>[];
  final _completer = Completer<ReachyCommandResult>();

  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) {
    sent.add(command);
    return _completer.future;
  }

  void complete(ReachyCommandResult result) {
    _completer.complete(result);
  }
}

class _ResultCommandClient implements ReachyCommandClient {
  _ResultCommandClient(this.result);

  final ReachyCommandResult result;
  final sent = <ReachyCommandRequest>[];

  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) async {
    sent.add(command);
    return result;
  }
}

class _CountingSnapshotCollector implements SnapshotCollector {
  _CountingSnapshotCollector(this.snapshot);

  final MonitoringSnapshot snapshot;
  int count = 0;

  @override
  Future<MonitoringSnapshot> collect(
    AppConfig config,
    PollBucket bucket,
  ) async {
    count += 1;
    return snapshot;
  }
}

class _RepeatingSnapshotCollector implements SnapshotCollector {
  _RepeatingSnapshotCollector(this.snapshot);

  final MonitoringSnapshot snapshot;
  int count = 0;

  @override
  Future<MonitoringSnapshot> collect(
    AppConfig config,
    PollBucket bucket,
  ) async {
    count += 1;
    return snapshot;
  }
}

class _QueueSnapshotCollector implements SnapshotCollector {
  _QueueSnapshotCollector(this.snapshots);

  final List<MonitoringSnapshot> snapshots;
  int index = 0;

  @override
  Future<MonitoringSnapshot> collect(
    AppConfig config,
    PollBucket bucket,
  ) async {
    final safeIndex = index < snapshots.length ? index : snapshots.length - 1;
    final snapshot = snapshots[safeIndex];
    index += 1;
    return snapshot;
  }
}

class _CompleterSnapshotCollector implements SnapshotCollector {
  const _CompleterSnapshotCollector(this.completer);

  final Completer<MonitoringSnapshot> completer;

  @override
  Future<MonitoringSnapshot> collect(AppConfig config, PollBucket bucket) {
    return completer.future;
  }
}

class _FakeWebSocketTransport implements AppWebSocketTransport {
  final connection = _FakeWebSocketConnection();
  Uri? uri;

  @override
  Future<AppWebSocketConnection> connect(Uri uri) async {
    this.uri = uri;
    return connection;
  }
}

class _FakeWebSocketConnection implements AppWebSocketConnection {
  final _messages = StreamController<String>.broadcast();
  final sent = <String>[];
  bool closed = false;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> send(String text) async {
    sent.add(text);
  }

  void emit(String text) {
    _messages.add(text);
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    if (!_messages.isClosed) await _messages.close();
  }
}

MonitoringSnapshot _onlineSnapshot() {
  final timestamp = DateTime(2026, 6, 26, 10);
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {
      'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
      'agent.snapshot': _result(true, timestamp, {
        'agent': {'ok': true},
      }),
      'daemon.status': _result(true, timestamp, {'running': true}),
      'daemon.media': _result(true, timestamp, {'ready': true}),
      'daemon.running_moves': _result(true, timestamp, const []),
    },
  );
}

MonitoringSnapshot _offlineSnapshot() {
  final timestamp = DateTime(2026, 6, 26, 10);
  final result = _result(false, timestamp, null, error: 'offline');
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {'agent.health': result, 'agent.snapshot': result},
  );
}

MonitoringSnapshot _deepStandbySnapshot() {
  final timestamp = DateTime(2026, 6, 26, 10);
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {
      'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
      'daemon.status': _result(true, timestamp, {
        'state': 'running',
        'running': true,
        'media_released': true,
      }),
      'daemon.media': _result(true, timestamp, {
        'available': false,
        'released': true,
      }),
      'daemon.audio_mixer': _result(true, timestamp, {
        'activeSources': 0,
        'audiblePathReady': false,
      }),
      'daemon.running_moves': _result(true, timestamp, const []),
    },
  );
}

ApiResult<Object?> _result(
  bool ok,
  DateTime timestamp,
  Object? data, {
  String? error,
}) {
  return ApiResult<Object?>(
    ok: ok,
    status: ok ? 200 : null,
    data: data,
    error: error,
    latencyMs: ok ? 12 : 2500,
    timestamp: timestamp,
  );
}

MetricsPayload _metricsPayload({
  required MetricsView view,
  required MetricsRange range,
}) {
  final base = DateTime(2026, 6, 26, 15);
  List<MetricPoint> points(double start) {
    return [
      for (var index = 0; index < 6; index += 1)
        MetricPoint(
          timestamp: base.add(Duration(seconds: index)),
          value: start + index,
        ),
    ];
  }

  return MetricsPayload(
    view: view,
    range: range,
    sourceReachable: true,
    sourceLatencyMs: 12,
    series: [
      const MetricSeries(
        id: 'cpu_percent',
        label: 'CPU',
        unit: '%',
        points: [],
      ),
      MetricSeries(
        id: 'memory_percent',
        label: 'Memory',
        unit: '%',
        points: points(20),
      ),
      MetricSeries(
        id: 'disk_percent',
        label: 'Disk',
        unit: '%',
        points: points(70),
      ),
      MetricSeries(
        id: 'network_rx_kbps',
        label: 'Download',
        unit: 'KB/s',
        points: points(2),
      ),
      MetricSeries(
        id: 'network_tx_kbps',
        label: 'Upload',
        unit: 'KB/s',
        points: points(5),
      ),
      MetricSeries(
        id: 'process.reachy_daemon.cpu',
        label: 'Reachy daemon',
        unit: '%',
        points: points(30),
      ),
    ].where((series) => series.points.isNotEmpty).toList(growable: false),
    cards: const [
      MetricCardData(
        id: 'cpu',
        label: 'CPU',
        value: 12,
        unit: '%',
        icon: 'memory',
      ),
      MetricCardData(
        id: 'memory',
        label: 'Memory',
        value: 11,
        unit: '%',
        icon: 'storage',
      ),
      MetricCardData(
        id: 'disk',
        label: 'Disk',
        value: 71,
        unit: '%',
        icon: 'disk',
      ),
      MetricCardData(
        id: 'latency',
        label: 'Fetch latency',
        value: 12,
        unit: 'ms',
        icon: 'latency',
      ),
    ],
    diskMounts: const [
      DiskMountMetric(
        name: 'root',
        mount: '/',
        percent: 71,
        usedGb: 9.3,
        availableGb: 4.5,
        totalGb: 13.8,
        filesystem: 'ext4',
        kind: 'local',
        status: 'mounted',
        sourceChart: 'disk_space./',
      ),
      DiskMountMetric(
        name: 'nas-share',
        mount: '/mnt/nas',
        percent: 26,
        usedGb: 128.3,
        availableGb: 371.7,
        totalGb: 500,
        filesystem: 'nfs',
        kind: 'nas',
        status: 'mounted',
        isNas: true,
      ),
    ],
    networkInterfaces: const [
      NetworkInterfaceMetric(
        name: 'wlan0',
        rxKbps: 0.2,
        txKbps: 15.9,
        ip: '192.168.1.108',
        status: 'connected',
        signalPercent: 100,
        signalDbm: -31,
        ssid: 'Reachy-Mini',
        band: '5 GHz',
        channel: 44,
        gateway: '192.168.1.1',
        dns: ['192.168.1.1'],
        linkSpeedMbps: 150,
        latencyMs: 0,
        packetLossPercent: 0,
        sourceChart: 'net.wlan0',
      ),
    ],
    processGroups: const [
      ProcessGroupMetric(
        id: 'reachy_daemon',
        label: 'Reachy daemon',
        cpuPercent: 42,
        memoryMb: 192.2,
        cpuChart: 'app.reachy_daemon_cpu_utilization',
        memoryChart: 'app.reachy_daemon_mem_usage',
      ),
      ProcessGroupMetric(
        id: 'reachy_control_agent',
        label: 'Control Agent',
        cpuPercent: 9,
        memoryMb: 68.4,
        cpuChart: 'app.reachy_control_agent_cpu_utilization',
      ),
    ],
    recentSamples: [
      for (var index = 0; index < 5; index += 1)
        {
          'ts': base
              .subtract(Duration(seconds: index * 10))
              .millisecondsSinceEpoch,
          'cpu_percent': 12 + index,
          'memory_percent': 11,
          'disk_percent': 71,
          'network_rx_kbps': 0.2,
          'network_tx_kbps': 15.9,
        },
    ],
    events: const [
      MetricsEvent(
        level: 'info',
        source: 'netdata',
        message: 'Netdata sample loaded',
      ),
    ],
    missingCharts: const [],
  );
}
