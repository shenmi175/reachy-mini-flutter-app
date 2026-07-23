import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/app/route_registry.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/monitoring/live_monitoring_controller.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/live_models.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/websocket/app_websocket_transport.dart';

void main() {
  test('connects to live URL and sends subscription payload', () async {
    final transport = _FakeTransport();
    final liveModes = <bool>[];
    final controller = LiveMonitoringController(
      transport: transport,
      eventLog: EventLogController(),
      onLiveModeChanged: liveModes.add,
      reconnectDelay: const Duration(days: 1),
    );

    controller.start(defaultAppConfig, DesktopRouteId.overview);
    await _flushAsync();

    expect(controller.state.connection.status, LiveConnectionStatus.connecting);
    expect(transport.uris.single.path, '/api/v1/robot/agent/ws/v2/live');
    expect(
      transport.uris.single.queryParameters['topics'],
      'robot,media,moves',
    );
    expect(jsonDecode(transport.connections.single.sent.single), {
      'subscribe': ['robot', 'media', 'moves'],
    });

    transport.connections.single.emit(
      jsonEncode({
        'topic': 'robot',
        'type': 'update',
        'payload': {'state': 'running'},
      }),
    );
    await _flushAsync();

    expect(controller.state.connection.status, LiveConnectionStatus.live);
    expect(liveModes, contains(true));

    controller.dispose();
  });

  test(
    'trends route subscribes only robot live topic and leaves metrics to Netdata',
    () async {
      final transport = _FakeTransport();
      final snapshots = <MonitoringSnapshot>[];
      final controller = LiveMonitoringController(
        transport: transport,
        onSnapshot: snapshots.add,
        reconnectDelay: const Duration(days: 1),
      );

      controller.start(defaultAppConfig, DesktopRouteId.trends);
      await _flushAsync();

      expect(transport.uris.single.queryParameters['topics'], 'robot');
      expect(jsonDecode(transport.connections.single.sent.single), {
        'subscribe': ['robot'],
      });

      transport.connections.single.emit(
        jsonEncode({
          'topic': 'robot',
          'type': 'update',
          'payload': {'state': 'running', 'running': true},
        }),
      );
      await _flushAsync();

      expect(controller.state.metrics?.cpuPercent, isNull);
      expect(controller.state.metrics?.memoryPercent, isNull);
      expect(controller.state.metrics?.diskPercent, isNull);
      expect(controller.state.history, isEmpty);
      expect(snapshots.single.result('agent.robot')?.ok, isTrue);
      expect(snapshots.single.result('agent.system'), isNull);

      controller.dispose();
    },
  );

  test(
    'route changes update subscription topics without reconnecting',
    () async {
      final transport = _FakeTransport();
      final controller = LiveMonitoringController(
        transport: transport,
        reconnectDelay: const Duration(days: 1),
      );

      controller.start(defaultAppConfig, DesktopRouteId.overview);
      await _flushAsync();
      controller.setActiveRoute(DesktopRouteId.media);
      await _flushAsync();

      expect(transport.connections, hasLength(1));
      expect(jsonDecode(transport.connections.single.sent.last), {
        'subscribe': ['robot', 'media', 'bluetooth', 'audio'],
      });

      controller.dispose();
    },
  );

  test('closed stream falls back and schedules reconnect', () async {
    final transport = _FakeTransport();
    final liveModes = <bool>[];
    final controller = LiveMonitoringController(
      transport: transport,
      onLiveModeChanged: liveModes.add,
      reconnectDelay: const Duration(milliseconds: 10),
    );

    controller.start(defaultAppConfig, DesktopRouteId.overview);
    await _flushAsync();
    await transport.connections.single.complete();
    await _flushAsync();

    expect(controller.state.connection.status, LiveConnectionStatus.fallback);
    expect(liveModes, contains(false));

    await Future<void>.delayed(const Duration(milliseconds: 20));
    await _flushAsync();

    expect(transport.connections.length, greaterThanOrEqualTo(2));
    expect(controller.state.connection.status, LiveConnectionStatus.fallback);

    transport.connections.last.emit(
      jsonEncode({
        'topic': 'robot',
        'type': 'update',
        'payload': {'state': 'running'},
      }),
    );
    await _flushAsync();

    expect(controller.state.connection.status, LiveConnectionStatus.live);

    controller.dispose();
  });

  test(
    'dispose closes active connection and ignores late reconnects',
    () async {
      final transport = _FakeTransport();
      final controller = LiveMonitoringController(
        transport: transport,
        reconnectDelay: const Duration(milliseconds: 10),
      );

      controller.start(defaultAppConfig, DesktopRouteId.overview);
      await _flushAsync();
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(transport.connections.single.closed, isTrue);
      expect(transport.connections, hasLength(1));
    },
  );

  test('stale live telemetry falls back and reconnects', () async {
    final transport = _FakeTransport();
    final controller = LiveMonitoringController(
      transport: transport,
      reconnectDelay: const Duration(days: 1),
      liveStaleTimeout: const Duration(milliseconds: 10),
    );

    controller.start(defaultAppConfig, DesktopRouteId.trends);
    await _flushAsync();
    transport.connections.single.emit(
      jsonEncode({
        'topic': 'robot',
        'type': 'update',
        'payload': {'state': 'running'},
      }),
    );
    await _flushAsync();

    expect(controller.state.connection.status, LiveConnectionStatus.live);

    await Future<void>.delayed(const Duration(milliseconds: 30));
    await _flushAsync();

    expect(controller.state.connection.status, LiveConnectionStatus.fallback);
    controller.dispose();
  });

  test('reconnect window becomes terminal and stops new sockets', () async {
    final transport = _FakeTransport();
    var timedOut = 0;
    final controller = LiveMonitoringController(
      transport: transport,
      reconnectDelay: const Duration(milliseconds: 5),
      recoveryTimeout: const Duration(milliseconds: 25),
      onReconnectTimedOut: () => timedOut += 1,
    );

    controller.start(defaultAppConfig, DesktopRouteId.overview);
    await _flushAsync();
    await transport.connections.single.complete();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await _flushAsync();

    final countAtTimeout = transport.connections.length;
    expect(controller.state.connection.status, LiveConnectionStatus.timedOut);
    expect(
      controller.state.connection.errorDetail,
      'live_stream_reconnect_timeout',
    );
    expect(timedOut, 1);

    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(transport.connections, hasLength(countAtTimeout));
    controller.dispose();
  });
}

class _FakeTransport implements AppWebSocketTransport {
  final uris = <Uri>[];
  final connections = <_FakeConnection>[];

  @override
  Future<AppWebSocketConnection> connect(Uri uri) async {
    uris.add(uri);
    final connection = _FakeConnection();
    connections.add(connection);
    return connection;
  }
}

class _FakeConnection implements AppWebSocketConnection {
  final _controller = StreamController<String>.broadcast();
  final sent = <String>[];
  bool closed = false;

  @override
  Stream<String> get messages => _controller.stream;

  @override
  Future<void> send(String text) async {
    sent.add(text);
  }

  void emit(String text) {
    if (!_controller.isClosed) _controller.add(text);
  }

  Future<void> complete() async {
    if (!_controller.isClosed) await _controller.close();
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    await complete();
  }
}

Future<void> _flushAsync() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}
