import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/app/route_registry.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/media/daemon_webrtc_session_controller.dart';
import 'package:reachy_mini_flutter/src/features/media/media_controller.dart';
import 'package:reachy_mini_flutter/src/features/media/media_models.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_client.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/fake_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/reachy_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/websocket/app_websocket_transport.dart';

void main() {
  final copy = copyForLanguage(AppLanguage.en).media;

  test(
    'probe exposes Agent-owned media runtime without Flutter WebRTC',
    () async {
      final runtime = FakeWebRtcRuntime(
        capabilities: WebRtcRuntimeCapabilities.unavailable('renderer missing'),
      );
      final transport = _RecordingWebSocketTransport();
      final controller = DaemonWebRtcSessionController(
        runtime: runtime,
        transport: transport,
        commandClient: _FakeCommandClient(),
        eventLog: EventLogController(),
        onStateChanged: (_) {},
      );

      await controller.probe(copy);

      expect(runtime.probeCount, 0);
      expect(transport.connections, isEmpty);
      expect(
        controller.state.capabilities.status,
        WebRtcRuntimeStatus.available,
      );
      expect(
        controller.state.detail,
        contains('Agent official local camera worker'),
      );
    },
  );

  test(
    'start uses Agent camera runtime command and never opens daemon WebRTC',
    () async {
      final runtime = FakeWebRtcRuntime();
      final transport = _RecordingWebSocketTransport();
      final commandClient = _FakeCommandClient()
        ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
          'ok': true,
          'frameFresh': true,
          'lastFrameAgeMs': 24,
          'frameCount': 7,
          'fps': 30,
          'workerOwner': 'agent-official-local-camera-worker',
        };
      final controller = DaemonWebRtcSessionController(
        runtime: runtime,
        transport: transport,
        commandClient: commandClient,
        eventLog: EventLogController(),
        onStateChanged: (_) {},
      );

      await controller.start(defaultAppConfig, copy);

      expect(controller.state.status, DaemonWebRtcSessionStatus.live);
      expect(controller.state.frameFresh, isTrue);
      expect(controller.state.lastFrameAgeMs, 24);
      expect(controller.state.frameCount, 7);
      expect(controller.state.videoFps, 30);
      expect(
        controller.state.signalUrl,
        contains('/api/v2/media/camera/frame'),
      );
      expect(
        controller.state.frameUrl,
        contains('/api/v2/media/camera/frame?ts='),
      );
      expect(transport.connections, isEmpty);
      expect(runtime.probeCount, 0);
      expect(runtime.peers, isEmpty);
      expect(runtime.surfaces, isEmpty);

      await controller.stop(copy);

      expect(controller.state.status, DaemonWebRtcSessionStatus.idle);
      expect(commandClient.commands.map((command) => command.id), [
        ReachyCommandId.mediaCameraRuntimeStart.value,
        ReachyCommandId.mediaCameraRuntimeStop.value,
      ]);
    },
  );

  test(
    'start unwraps Agent command envelope before applying worker status',
    () async {
      final commandClient = _FakeCommandClient()
        ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
          'commandId': ReachyCommandId.mediaCameraRuntimeStart.value,
          'message': 'ok',
          'data': {
            'ok': true,
            'frameFresh': true,
            'metricsComplete': true,
            'lastFrameAgeMs': 14,
            'frameCount': 9,
            'fps': 8,
            'workerOwner': 'agent-official-local-camera-worker',
          },
        };
      final controller = DaemonWebRtcSessionController(
        runtime: FakeWebRtcRuntime(),
        transport: _RecordingWebSocketTransport(),
        commandClient: commandClient,
        eventLog: EventLogController(),
        onStateChanged: (_) {},
      );

      await controller.start(defaultAppConfig, copy);

      expect(controller.state.status, DaemonWebRtcSessionStatus.live);
      expect(controller.state.frameFresh, isTrue);
      expect(controller.state.frameCount, 9);
      expect(controller.state.videoFps, 8);
      expect(controller.state.frameUrl, contains('/api/v2/media/camera/frame'));

      await controller.stop(copy);
    },
  );

  test('polling refreshes Agent frame freshness from stream quality', () async {
    final calls = <String>[];
    final commandClient = _FakeCommandClient()
      ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
        'ok': true,
        'frameFresh': false,
        'metricsComplete': false,
        'frameCount': 0,
        'staleReason': 'waiting_for_first_frame',
      };
    final controller = DaemonWebRtcSessionController(
      runtime: FakeWebRtcRuntime(),
      transport: _RecordingWebSocketTransport(),
      commandClient: commandClient,
      httpClient: ReachyHttpClient(client: _streamQualityClient(calls)),
      eventLog: EventLogController(),
      onStateChanged: (_) {},
      statsInterval: const Duration(milliseconds: 10),
    );

    await controller.start(defaultAppConfig, copy);

    expect(controller.state.status, DaemonWebRtcSessionStatus.session);
    expect(controller.state.frameFresh, isFalse);
    expect(controller.state.detail, 'waiting_for_first_frame');

    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(calls, contains('/api/v2/media/stream-quality:GET'));
    expect(controller.state.status, DaemonWebRtcSessionStatus.live);
    expect(controller.state.frameFresh, isTrue);
    expect(controller.state.lastFrameAgeMs, 18);
    expect(controller.state.frameCount, 12);
    expect(controller.state.stats, contains('frames 12'));
    expect(
      controller.state.frameUrl,
      contains('/api/v2/media/camera/frame?ts='),
    );

    await controller.stop(copy);
  });

  test('stream quality failure surfaces as Agent frame status error', () async {
    final commandClient = _FakeCommandClient()
      ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
        'ok': true,
        'frameFresh': true,
        'lastFrameAgeMs': 10,
        'frameCount': 2,
      };
    final controller = DaemonWebRtcSessionController(
      runtime: FakeWebRtcRuntime(),
      transport: _RecordingWebSocketTransport(),
      commandClient: commandClient,
      httpClient: ReachyHttpClient(
        client: MockClient(
          (_) async => http.Response('worker unavailable', 503),
        ),
      ),
      eventLog: EventLogController(),
      onStateChanged: (_) {},
      statsInterval: const Duration(milliseconds: 10),
    );

    await controller.start(defaultAppConfig, copy);
    expect(controller.state.status, DaemonWebRtcSessionStatus.live);

    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(controller.state.status, DaemonWebRtcSessionStatus.error);
    expect(controller.state.frameFresh, isFalse);
    expect(controller.state.frameUrl, isEmpty);
    expect(controller.state.detail, 'worker unavailable');

    await controller.stop(copy);
  });

  test(
    'transient idle stream quality does not override active preview',
    () async {
      final commandClient = _FakeCommandClient()
        ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
          'ok': true,
          'frameFresh': true,
          'metricsComplete': true,
          'lastFrameAgeMs': 12,
          'frameCount': 5,
          'fps': 30,
        };
      final controller = DaemonWebRtcSessionController(
        runtime: FakeWebRtcRuntime(),
        transport: _RecordingWebSocketTransport(),
        commandClient: commandClient,
        httpClient: ReachyHttpClient(
          client: MockClient(
            (_) async => http.Response(
              _ok(
                '{"ok":true,"available":false,"workerRunning":false,'
                '"frameFresh":false,"metricsComplete":false,'
                '"staleReason":"media_session_idle",'
                '"detail":"official local camera worker is idle"}',
              ),
              200,
              headers: {'content-type': 'application/json'},
            ),
          ),
        ),
        eventLog: EventLogController(),
        onStateChanged: (_) {},
        statsInterval: const Duration(milliseconds: 10),
      );

      await controller.start(defaultAppConfig, copy);
      final frameUrl = controller.state.frameUrl;

      await Future<void>.delayed(const Duration(milliseconds: 45));

      expect(controller.state.status, DaemonWebRtcSessionStatus.live);
      expect(controller.state.frameFresh, isTrue);
      expect(controller.state.frameUrl, frameUrl);

      await controller.stop(copy);
    },
  );

  test(
    'legacy not-started idle status does not override active preview',
    () async {
      final commandClient = _FakeCommandClient()
        ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
          'ok': true,
          'frameFresh': true,
          'metricsComplete': true,
          'lastFrameAgeMs': 12,
          'frameCount': 5,
          'fps': 8,
        };
      final controller = DaemonWebRtcSessionController(
        runtime: FakeWebRtcRuntime(),
        transport: _RecordingWebSocketTransport(),
        commandClient: commandClient,
        httpClient: ReachyHttpClient(
          client: MockClient(
            (_) async => http.Response(
              _ok(
                '{"ok":true,"available":false,"workerIdle":true,'
                '"frameFresh":false,"metricsComplete":false,'
                '"detail":"official WebRTC media session has not started"}',
              ),
              200,
              headers: {'content-type': 'application/json'},
            ),
          ),
        ),
        eventLog: EventLogController(),
        onStateChanged: (_) {},
        statsInterval: const Duration(milliseconds: 10),
      );

      await controller.start(defaultAppConfig, copy);
      final frameUrl = controller.state.frameUrl;

      await Future<void>.delayed(const Duration(milliseconds: 45));

      expect(controller.state.status, DaemonWebRtcSessionStatus.live);
      expect(controller.state.frameFresh, isTrue);
      expect(controller.state.frameUrl, frameUrl);

      await controller.stop(copy);
    },
  );

  test('frame url is stable until Agent frame count advances', () async {
    final commandClient = _FakeCommandClient()
      ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
        'ok': true,
        'frameFresh': true,
        'metricsComplete': true,
        'lastFrameAgeMs': 12,
        'frameCount': 5,
        'fps': 30,
      };
    final controller = DaemonWebRtcSessionController(
      runtime: FakeWebRtcRuntime(),
      transport: _RecordingWebSocketTransport(),
      commandClient: commandClient,
      httpClient: ReachyHttpClient(
        client: MockClient(
          (_) async => http.Response(
            _ok(
              '{"ok":true,"frameFresh":true,"metricsComplete":true,'
              '"lastFrameAgeMs":18,"frameCount":5,"fps":31,'
              '"workerOwner":"agent-official-local-camera-worker"}',
            ),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      ),
      eventLog: EventLogController(),
      onStateChanged: (_) {},
      statsInterval: const Duration(milliseconds: 10),
    );

    await controller.start(defaultAppConfig, copy);
    final frameUrl = controller.state.frameUrl;

    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(controller.state.status, DaemonWebRtcSessionStatus.live);
    expect(controller.state.frameCount, 5);
    expect(controller.state.frameUrl, frameUrl);

    await controller.stop(copy);
  });

  test('push-to-talk is blocked while Agent owns media session', () async {
    final commandClient = _FakeCommandClient()
      ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
        'ok': true,
        'frameFresh': true,
        'frameCount': 1,
      };
    final controller = DaemonWebRtcSessionController(
      runtime: FakeWebRtcRuntime(),
      transport: _RecordingWebSocketTransport(),
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: (_) {},
    );

    await controller.start(defaultAppConfig, copy);
    await controller.setAudioMode(
      defaultAppConfig,
      WebRtcAudioMode.pushToTalk,
      copy,
    );
    await controller.setPushToTalkActive(defaultAppConfig, true, copy);

    expect(controller.state.audio.localMicEnabled, isFalse);
    expect(controller.state.audio.remoteAudioMuted, isTrue);
    expect(
      controller.state.audio.detail,
      contains('Agent owns the media session'),
    );
    expect(
      commandClient.commands.map((command) => command.id),
      isNot(contains(ReachyCommandId.mediaWebRtcPttStart.value)),
    );

    await controller.stop(copy);
  });

  test(
    'Bluetooth preparation keeps live preview on the same Agent worker',
    () async {
      final commandClient = _FakeCommandClient()
        ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
          'ok': true,
          'frameFresh': true,
          'frameCount': 5,
        };
      final transport = _RecordingWebSocketTransport();
      final controller = DaemonWebRtcSessionController(
        runtime: FakeWebRtcRuntime(),
        transport: transport,
        commandClient: commandClient,
        eventLog: EventLogController(),
        onStateChanged: (_) {},
      );

      await controller.start(defaultAppConfig, copy);
      await controller.prepareBluetoothAudioPlayback(defaultAppConfig, copy);

      expect(controller.state.running, isTrue);
      expect(controller.state.audio.mode, WebRtcAudioMode.listenOnly);
      expect(controller.state.audio.localMicEnabled, isFalse);
      expect(controller.state.audio.remoteAudioMuted, isFalse);
      expect(transport.connections, isEmpty);
      expect(
        commandClient.commands.map((command) => command.id),
        isNot(contains(ReachyCommandId.mediaBluetoothAudioStop.value)),
      );

      await controller.stop(copy);
    },
  );

  test('dispose cancels Agent frame polling', () async {
    final calls = <String>[];
    final commandClient = _FakeCommandClient()
      ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
        'ok': true,
        'frameFresh': true,
        'frameCount': 1,
      };
    final controller = DaemonWebRtcSessionController(
      runtime: FakeWebRtcRuntime(),
      transport: _RecordingWebSocketTransport(),
      commandClient: commandClient,
      httpClient: ReachyHttpClient(client: _streamQualityClient(calls)),
      eventLog: EventLogController(),
      onStateChanged: (_) {},
      statsInterval: const Duration(milliseconds: 10),
    );

    await controller.start(defaultAppConfig, copy);
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await controller.dispose();
    final countAfterDispose = calls.length;

    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(calls.length, countAfterDispose);
  });

  test(
    'media route and tab changes keep Agent worker session active',
    () async {
      final commandClient = _FakeCommandClient()
        ..dataByCommand[ReachyCommandId.mediaCameraRuntimeStart.value] = {
          'ok': true,
          'frameFresh': true,
          'frameCount': 3,
        };
      final transport = _RecordingWebSocketTransport();
      final controller = MediaController(
        httpClient: ReachyHttpClient(client: _streamQualityClient(<String>[])),
        commandClient: commandClient,
        eventLog: EventLogController(),
        webRtcRuntime: FakeWebRtcRuntime(),
        webSocketTransport: transport,
      );

      await controller.ensureWebRtcRuntimeChecked(copy);
      await controller.startDaemonWebRtc(defaultAppConfig, copy);
      controller.handleRouteChanged(DesktopRouteId.overview, copy);
      controller.setTab(MediaTab.audio, copy);

      expect(controller.state.webRtc.running, isTrue);
      expect(controller.state.webRtc.frameFresh, isTrue);
      expect(transport.connections, isEmpty);
      expect(commandClient.commands.map((command) => command.id), [
        ReachyCommandId.mediaCameraRuntimeStart.value,
      ]);

      await controller.stopDaemonWebRtc(copy);
      controller.dispose();
    },
  );
}

MockClient _streamQualityClient(List<String> calls) {
  return MockClient((request) async {
    calls.add('${request.url.path}:${request.method}');
    if (request.url.path.endsWith('/api/v2/media/stream-quality')) {
      return http.Response(
        _ok(
          '{"ok":true,"frameFresh":true,"metricsComplete":true,"lastFrameAgeMs":18,"frameCount":12,"fps":31,"workerOwner":"agent-official-local-camera-worker"}',
        ),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('{"ok":false}', 404);
  });
}

String _ok(String data) {
  return '{"ok":true,"data":$data,"meta":{"ts":1,"module":"media","source":"control-agent","version":"test"}}';
}

class _FakeCommandClient implements ReachyCommandClient {
  final commands = <ReachyCommandRequest>[];
  final dataByCommand = <String, Object?>{};
  bool ok = true;

  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) async {
    commands.add(command);
    return ReachyCommandResult(
      ok: ok,
      commandId: command.id,
      timestamp: DateTime(2026, 7, 6, 10),
      latencyMs: 1,
      message: ok ? 'ok' : null,
      error: ok ? null : 'failed',
      data: dataByCommand[command.id] ?? const <String, Object?>{'ok': true},
    );
  }
}

class _RecordingWebSocketTransport implements AppWebSocketTransport {
  final connections = <_RecordingWebSocketConnection>[];

  @override
  Future<AppWebSocketConnection> connect(Uri uri) async {
    final connection = _RecordingWebSocketConnection(uri);
    connections.add(connection);
    return connection;
  }
}

class _RecordingWebSocketConnection implements AppWebSocketConnection {
  _RecordingWebSocketConnection(this.uri);

  final Uri uri;
  final _messages = StreamController<String>.broadcast();
  final sent = <String>[];
  bool closed = false;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> send(String text) async {
    sent.add(text);
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    if (!_messages.isClosed) await _messages.close();
  }
}
