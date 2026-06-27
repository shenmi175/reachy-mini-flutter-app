import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/app/reachy_mini_app.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_client.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/snapshot_collector.dart';
import 'package:reachy_mini_flutter/src/services/storage/config_repository.dart';
import 'package:reachy_mini_flutter/src/services/websocket/app_websocket_transport.dart';
import 'package:reachy_mini_flutter/src/shared/widgets/action_button.dart';

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    SnapshotCollector? snapshotCollector,
    ReachyCommandClient? commandClient,
    AppWebSocketTransport? webSocketTransport,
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
        snapshotCollector:
            snapshotCollector ?? _FakeSnapshotCollector(_onlineSnapshot()),
        webSocketTransport: webSocketTransport,
        autoStartLive: autoStartLive,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders Reachy shell and overview by default', (tester) async {
    await pumpApp(tester);

    expect(find.text('Reachy Mini'), findsOneWidget);
    expect(find.text('Windows 控制台'), findsOneWidget);
    expect(find.text('总览'), findsWidgets);
    expect(find.text('智能体'), findsOneWidget);
    expect(find.textContaining('连接状态'), findsWidgets);
  });

  testWidgets('renders all ten navigation labels', (tester) async {
    await pumpApp(tester);

    for (final label in [
      '总览',
      '趋势',
      '诊断',
      '电机',
      '动作',
      '媒体',
      '文件',
      'App',
      'NAS',
      '设置',
    ]) {
      expect(
        find.text(label),
        findsWidgets,
        reason: 'Missing navigation label $label',
      );
    }
  });

  testWidgets('tapping media changes the active page', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('nav-media')));
    await tester.pumpAndSettle();

    expect(find.text('媒体'), findsWidgets);
    expect(find.text('摄像头'), findsOneWidget);
  });

  testWidgets('theme and language controls render and respond', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('theme-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('language-toggle')));
    await tester.pumpAndSettle();

    expect(find.text('Overview'), findsWidgets);
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
  });

  testWidgets('renders polling and offline snapshot states', (tester) async {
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
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('探测中'), findsWidgets);

    completer.complete(_offlineSnapshot());
    await tester.pumpAndSettle();

    expect(find.text('离线'), findsWidgets);
  });

  testWidgets('refresh invokes manual snapshot polling', (tester) async {
    final collector = _CountingSnapshotCollector(_onlineSnapshot());
    await pumpApp(tester, snapshotCollector: collector);

    final initialCount = collector.count;
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();

    expect(collector.count, initialCount + 1);
  });

  testWidgets('live status renders and route changes update topics', (
    tester,
  ) async {
    final transport = _FakeWebSocketTransport();
    await pumpApp(tester, webSocketTransport: transport, autoStartLive: true);

    transport.connection.emit(
      jsonEncode({
        'topic': 'system',
        'type': 'update',
        'payload': {'cpu_percent': 20, 'memory_percent': 30},
      }),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('实时'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('nav-media')));
    await tester.pumpAndSettle();

    expect(jsonDecode(transport.connection.sent.last), {
      'subscribe': ['robot', 'system', 'media', 'camera', 'audio'],
    });
  });

  testWidgets('trends and motors pages render empty states', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey('nav-trends')));
    await tester.pumpAndSettle();
    expect(find.text('系统概览'), findsOneWidget);
    expect(find.text('系统趋势'), findsOneWidget);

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
    final transport = _FakeWebSocketTransport();
    await pumpApp(tester, webSocketTransport: transport, autoStartLive: true);

    transport.connection.emit(
      jsonEncode({
        'topic': 'system',
        'type': 'update',
        'payload': {
          'cpu_percent': 25,
          'memory_percent': 40,
          'disk_percent': 50,
        },
      }),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nav-trends')));
    await tester.pumpAndSettle();

    expect(find.text('系统趋势'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });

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
    expect(find.byKey(const ValueKey('command-daemon-start')), findsOneWidget);
    expect(find.byKey(const ValueKey('command-deep-standby')), findsOneWidget);
    expect(find.byKey(const ValueKey('command-resume')), findsOneWidget);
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

  testWidgets('offline Agent disables unsafe commands', (tester) async {
    await pumpApp(
      tester,
      commandClient: _RecordingCommandClient(),
      snapshotCollector: _FakeSnapshotCollector(_offlineSnapshot()),
    );

    final button = tester.widget<ActionButton>(
      find.byKey(const ValueKey('command-deep-standby')),
    );
    expect(button.onPressed, isNull);
    expect(find.textContaining('API 离线'), findsOneWidget);
  });

  testWidgets('motors page renders motor mode controls', (tester) async {
    await pumpApp(tester, commandClient: _RecordingCommandClient());

    await tester.tap(find.byKey(const ValueKey('nav-motors')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('motors-enable')), findsOneWidget);
    expect(find.byKey(const ValueKey('motors-gravity')), findsOneWidget);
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
    await _messages.close();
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
