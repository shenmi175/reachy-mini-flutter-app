import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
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

const _recvonlyAudioAnswerSdp =
    'v=0\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
    'a=recvonly\r\n';

void main() {
  final copy = copyForLanguage(AppLanguage.en).media;

  test('runtime unavailable prevents signalling', () async {
    final runtime = FakeWebRtcRuntime(
      capabilities: WebRtcRuntimeCapabilities.unavailable('renderer missing'),
    );
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final states = <DaemonWebRtcSessionState>[];
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: states.add,
    );

    await controller.start(defaultAppConfig, copy);
    await _flushAsync();

    expect(runtime.probeCount, 1);
    expect(transport.connections, isEmpty);
    expect(controller.state.status, DaemonWebRtcSessionStatus.error);
    expect(controller.state.detail, 'renderer missing');
    expect(states.map((state) => state.capabilities.status), [
      WebRtcRuntimeStatus.checking,
      WebRtcRuntimeStatus.unavailable,
      WebRtcRuntimeStatus.unavailable,
    ]);
  });

  test('performs daemon WebRTC signalling and stops cleanly', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: (_) {},
    );

    await controller.start(defaultAppConfig, copy);
    await _flushAsync();

    final connection = transport.connections.single;
    connection.emit(jsonEncode({'type': 'welcome'}));
    await _flushAsync();

    expect(jsonDecode(connection.sent[0]), {
      'type': 'setPeerStatus',
      'roles': ['listener'],
      'meta': {'name': 'reachy-mini-flutter'},
    });
    expect(jsonDecode(connection.sent[1]), {'type': 'list'});

    connection.emit(
      jsonEncode({
        'type': 'list',
        'producers': [
          {'id': 'producer-1'},
        ],
      }),
    );
    await _flushAsync();

    expect(runtime.peers.single.recvOnlyVideoAdded, isTrue);
    expect(runtime.peers.single.sendOnlyAudioPrepared, isTrue);
    expect(runtime.peers.single.localAudioAdded, isTrue);
    expect(runtime.peers.single.localAudioEnabled, isFalse);
    expect(runtime.peers.single.remoteAudioMuted, isFalse);
    expect(jsonDecode(connection.sent.last), {
      'type': 'startSession',
      'peerId': 'producer-1',
    });

    connection.emit(
      jsonEncode({
        'type': 'startSession',
        'sessionId': 'session-1',
        'offer': 'remote-offer',
      }),
    );
    await _flushAsync();

    expect(runtime.peers.single.remoteOffer, 'remote-offer');
    expect(jsonDecode(connection.sent.last), {
      'type': 'peer',
      'sessionId': 'session-1',
      'sdp': {'type': 'answer', 'sdp': 'fake-answer'},
    });
    expect(runtime.peers.single.localAudioEnabled, isFalse);

    runtime.peers.single.emitIce(
      const WebRtcIceCandidate(
        candidate: 'candidate-a',
        sdpMid: '0',
        sdpMLineIndex: 0,
      ),
    );
    await _flushAsync();
    expect(jsonDecode(connection.sent.last), {
      'type': 'peer',
      'sessionId': 'session-1',
      'ice': {'candidate': 'candidate-a', 'sdpMid': '0', 'sdpMLineIndex': 0},
    });

    runtime.peers.single.emitRemoteVideoTrack('remote-stream');
    await _flushAsync();

    expect(controller.state.status, DaemonWebRtcSessionStatus.live);
    expect(runtime.surfaces.single.stream, 'remote-stream');

    runtime.peers.single.emitRemoteAudioTrack();
    await _flushAsync();
    expect(controller.state.audio.remoteAudioActive, isTrue);

    await controller.stop(copy);
    await _flushAsync();

    expect(jsonDecode(connection.sent.last), {
      'type': 'endSession',
      'sessionId': 'session-1',
    });
    expect(connection.closed, isTrue);
    expect(runtime.peers.single.closed, isTrue);
    expect(runtime.peers.single.disposed, isTrue);
    expect(runtime.surfaces.single.disposed, isTrue);
    expect(controller.state.status, DaemonWebRtcSessionStatus.idle);
    expect(controller.state.audio.localMicEnabled, isFalse);
    expect(
      commandClient.commands.map((command) => command.id),
      containsAllInOrder([
        ReachyCommandId.mediaCameraRuntimeStart.value,
        ReachyCommandId.mediaWebRtcPttStop.value,
        ReachyCommandId.mediaCameraRuntimeStop.value,
      ]),
    );
  });

  test('waits for daemon WebRTC producer after lazy camera start', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: (_) {},
      producerPollInterval: Duration.zero,
    );

    await controller.start(defaultAppConfig, copy);
    await _flushAsync();
    final connection = transport.connections.single;
    connection.emit(jsonEncode({'type': 'welcome'}));
    await _flushAsync();

    connection.emit(jsonEncode({'type': 'list', 'producers': <Object?>[]}));
    await _flushAsync();

    expect(controller.state.status, DaemonWebRtcSessionStatus.signalling);
    expect(
      controller.state.detail,
      contains('waiting for daemon video producer'),
    );
    expect(jsonDecode(connection.sent.last), {'type': 'list'});
    expect(runtime.peers, isEmpty);

    connection.emit(
      jsonEncode({
        'type': 'list',
        'producers': [
          {'id': 'producer-1'},
        ],
      }),
    );
    await _flushAsync();

    expect(runtime.peers.single.recvOnlyVideoAdded, isTrue);
    expect(jsonDecode(connection.sent.last), {
      'type': 'startSession',
      'peerId': 'producer-1',
    });

    await controller.stop(copy);
  });

  test('producer wait timeout releases daemon camera runtime', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: (_) {},
      producerWaitTimeout: Duration.zero,
      producerPollInterval: Duration.zero,
    );

    await controller.start(defaultAppConfig, copy);
    await _flushAsync();
    final connection = transport.connections.single;
    connection.emit(jsonEncode({'type': 'welcome'}));
    await _flushAsync();
    connection.emit(jsonEncode({'type': 'list', 'producers': <Object?>[]}));
    await _flushAsync();

    expect(controller.state.status, DaemonWebRtcSessionStatus.error);
    expect(controller.state.detail, copy.webRtcNoProducer);
    expect(connection.closed, isTrue);
    expect(
      commandClient.commands.map((command) => command.id),
      containsAllInOrder([
        ReachyCommandId.mediaCameraRuntimeStart.value,
        ReachyCommandId.mediaWebRtcPttStop.value,
        ReachyCommandId.mediaCameraRuntimeStop.value,
      ]),
    );
  });

  test('camera runtime failure blocks WebRTC socket connection', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient()..ok = false;
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: (_) {},
    );

    await controller.start(defaultAppConfig, copy);
    await _flushAsync();

    expect(transport.connections, isEmpty);
    expect(runtime.surfaces, isEmpty);
    expect(controller.state.status, DaemonWebRtcSessionStatus.error);
    expect(
      commandClient.commands.map((command) => command.id),
      containsAllInOrder([
        ReachyCommandId.mediaBluetoothAudioStatus.value,
        ReachyCommandId.mediaCameraRuntimeStart.value,
      ]),
    );
  });

  test(
    'remote video track without visible renderer frame stays waiting',
    () async {
      final runtime = FakeWebRtcRuntime(visibleFrameOnAttach: false);
      final transport = _RecordingWebSocketTransport();
      final commandClient = _FakeCommandClient();
      final controller = DaemonWebRtcSessionController(
        runtime: runtime,
        transport: transport,
        commandClient: commandClient,
        eventLog: EventLogController(),
        onStateChanged: (_) {},
      );

      await controller.start(defaultAppConfig, copy);
      await _flushAsync();
      final connection = transport.connections.single;
      connection.emit(jsonEncode({'type': 'welcome'}));
      await _flushAsync();
      connection.emit(
        jsonEncode({
          'type': 'list',
          'producers': [
            {'id': 'producer-1'},
          ],
        }),
      );
      await _flushAsync();
      connection.emit(
        jsonEncode({
          'type': 'startSession',
          'sessionId': 'session-1',
          'offer': 'remote-offer',
        }),
      );
      await _flushAsync();

      runtime.peers.single.emitRemoteVideoTrack('remote-stream');
      await _flushAsync();

      expect(controller.state.status, DaemonWebRtcSessionStatus.session);
      expect(controller.state.detail, contains('waiting'));
      expect(runtime.surfaces.single.stream, 'remote-stream');

      await controller.stop(copy);
    },
  );

  test(
    'decoded video frames trigger one renderer recovery before live state',
    () async {
      final runtime = FakeWebRtcRuntime(
        visibleFrameOnAttach: false,
        visibleFrameAfterRecovery: true,
      );
      final transport = _RecordingWebSocketTransport();
      final commandClient = _FakeCommandClient();
      final controller = DaemonWebRtcSessionController(
        runtime: runtime,
        transport: transport,
        commandClient: commandClient,
        eventLog: EventLogController(),
        onStateChanged: (_) {},
        statsInterval: const Duration(milliseconds: 10),
        rendererRecoveryDelay: Duration.zero,
      );

      await controller.start(defaultAppConfig, copy);
      await _flushAsync();
      final connection = transport.connections.single;
      connection.emit(jsonEncode({'type': 'welcome'}));
      await _flushAsync();
      connection.emit(
        jsonEncode({
          'type': 'list',
          'producers': [
            {'id': 'producer-1'},
          ],
        }),
      );
      await _flushAsync();
      connection.emit(
        jsonEncode({
          'type': 'startSession',
          'sessionId': 'session-1',
          'offer': 'remote-offer',
        }),
      );
      await _flushAsync();

      runtime.peers.single.stats = 'bytes=4096 packets=8 frames=5';
      runtime.peers.single.emitRemoteVideoTrack('remote-stream');
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(runtime.surfaces.single.recoverCount, 1);
      expect(runtime.surfaces.single.rendererGeneration, 1);
      expect(controller.state.status, DaemonWebRtcSessionStatus.live);
      expect(controller.state.detail, copy.webRtcLive);

      await controller.stop(copy);
    },
  );

  test('push-to-talk only enables local audio while active', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: (_) {},
    );

    await controller.setAudioMode(
      defaultAppConfig,
      WebRtcAudioMode.pushToTalk,
      copy,
    );
    await controller.start(defaultAppConfig, copy);
    await _flushAsync();
    final connection = transport.connections.single;
    connection.emit(jsonEncode({'type': 'welcome'}));
    await _flushAsync();
    connection.emit(
      jsonEncode({
        'type': 'list',
        'producers': [
          {'id': 'producer-1'},
        ],
      }),
    );
    await _flushAsync();

    expect(runtime.peers.single.sendOnlyAudioPrepared, isTrue);
    expect(runtime.peers.single.localAudioAdded, isTrue);
    expect(runtime.peers.single.localAudioEnabled, isFalse);
    expect(runtime.peers.single.remoteAudioMuted, isTrue);
    await controller.setPushToTalkActive(defaultAppConfig, true, copy);
    expect(runtime.peers.single.localAudioAdded, isTrue);
    expect(runtime.peers.single.localAudioEnabled, isTrue);
    expect(controller.state.audio.localMicEnabled, isTrue);
    expect(
      commandClient.commands.last.id,
      ReachyCommandId.mediaWebRtcPttStart.value,
    );

    await controller.setPushToTalkActive(defaultAppConfig, false, copy);
    expect(runtime.peers.single.localAudioEnabled, isFalse);
    expect(controller.state.audio.localMicEnabled, isFalse);
    expect(
      commandClient.commands[commandClient.commands.length - 2].id,
      ReachyCommandId.mediaWebRtcPttStop.value,
    );
    expect(
      commandClient.commands.last.id,
      ReachyCommandId.mediaClearIncomingAudio.value,
    );

    await controller.setAudioMode(
      defaultAppConfig,
      WebRtcAudioMode.listenOnly,
      copy,
    );
    expect(runtime.peers.single.localAudioEnabled, isFalse);
    expect(runtime.peers.single.remoteAudioMuted, isFalse);

    await controller.setAudioMode(
      defaultAppConfig,
      WebRtcAudioMode.headsetConversation,
      copy,
    );
    expect(runtime.peers.single.localAudioEnabled, isTrue);
    expect(runtime.peers.single.remoteAudioMuted, isFalse);
    expect(
      commandClient.commands.last.id,
      ReachyCommandId.mediaWebRtcPttStart.value,
    );

    await controller.setAudioMode(
      defaultAppConfig,
      WebRtcAudioMode.pushToTalk,
      copy,
    );
    expect(runtime.peers.single.localAudioEnabled, isFalse);
    expect(runtime.peers.single.remoteAudioMuted, isTrue);
    expect(
      commandClient.commands.map((command) => command.id),
      contains(ReachyCommandId.mediaWebRtcPttStop.value),
    );

    await controller.stop(copy);
  });

  test('listen mode still negotiates a muted local audio sender', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: (_) {},
    );

    await controller.setAudioMode(
      defaultAppConfig,
      WebRtcAudioMode.listenOnly,
      copy,
    );
    await controller.start(defaultAppConfig, copy);
    await _flushAsync();
    final connection = transport.connections.single;
    connection.emit(jsonEncode({'type': 'welcome'}));
    await _flushAsync();
    connection.emit(
      jsonEncode({
        'type': 'list',
        'producers': [
          {'id': 'producer-1'},
        ],
      }),
    );
    await _flushAsync();

    expect(runtime.peers.single.sendOnlyAudioPrepared, isTrue);
    expect(runtime.peers.single.localAudioAdded, isTrue);
    expect(runtime.peers.single.localAudioEnabled, isFalse);
    expect(runtime.peers.single.remoteAudioMuted, isFalse);
    expect(controller.state.audio.localCaptureReady, isTrue);

    await controller.setAudioMode(
      defaultAppConfig,
      WebRtcAudioMode.pushToTalk,
      copy,
    );
    await controller.setPushToTalkActive(defaultAppConfig, true, copy);

    expect(runtime.peers.single.localAudioEnabled, isTrue);
    expect(
      commandClient.commands.last.id,
      ReachyCommandId.mediaWebRtcPttStart.value,
    );

    await controller.stop(copy);
  });

  test(
    'WebRTC suspends running Bluetooth source and restores it on stop',
    () async {
      final runtime = FakeWebRtcRuntime();
      final transport = _RecordingWebSocketTransport();
      final commandClient = _FakeCommandClient()
        ..dataByCommand[ReachyCommandId.mediaBluetoothAudioStatus.value] = {
          'audioMixer': {
            'running': true,
            'bluetooth': {
              'kind': 'bluetooth',
              'running': true,
              'active': true,
              'metadata': {'address': '11:22:33:44:55:66'},
            },
            'sources': [
              {
                'kind': 'bluetooth',
                'running': true,
                'active': true,
                'metadata': {'address': '11:22:33:44:55:66'},
              },
            ],
          },
        };
      final controller = DaemonWebRtcSessionController(
        runtime: runtime,
        transport: transport,
        commandClient: commandClient,
        eventLog: EventLogController(),
        onStateChanged: (_) {},
      );

      await controller.start(defaultAppConfig, copy);
      await _flushAsync();
      final connection = transport.connections.single;
      connection.emit(jsonEncode({'type': 'welcome'}));
      await _flushAsync();
      connection.emit(
        jsonEncode({
          'type': 'list',
          'producers': [
            {'id': 'producer-1'},
          ],
        }),
      );
      await _flushAsync();
      connection.emit(
        jsonEncode({
          'type': 'startSession',
          'sessionId': 'session-1',
          'offer': 'remote-offer',
        }),
      );
      await _flushAsync();

      var ids = commandClient.commands.map((command) => command.id).toList();
      final initialStatusIndex = ids.indexOf(
        ReachyCommandId.mediaBluetoothAudioStatus.value,
      );
      final initialStopIndex = ids.indexOf(
        ReachyCommandId.mediaBluetoothAudioStop.value,
      );
      final cameraStartIndex = ids.indexOf(
        ReachyCommandId.mediaCameraRuntimeStart.value,
      );
      expect(initialStatusIndex, isNonNegative);
      expect(initialStopIndex, greaterThan(initialStatusIndex));
      expect(cameraStartIndex, greaterThan(initialStopIndex));

      await controller.setAudioMode(
        defaultAppConfig,
        WebRtcAudioMode.pushToTalk,
        copy,
      );
      await controller.setPushToTalkActive(defaultAppConfig, true, copy);

      ids = commandClient.commands.map((command) => command.id).toList();
      final pttIndex = ids.indexOf(ReachyCommandId.mediaWebRtcPttStart.value);
      expect(pttIndex, greaterThan(cameraStartIndex));

      await controller.stop(copy);
      ids = commandClient.commands.map((command) => command.id).toList();
      final cameraStopIndex = ids.lastIndexOf(
        ReachyCommandId.mediaCameraRuntimeStop.value,
      );
      final restoreIndex = ids.lastIndexOf(
        ReachyCommandId.mediaBluetoothAudioStart.value,
      );
      expect(restoreIndex, greaterThan(cameraStopIndex));
      final restoreCommand = commandClient.commands[restoreIndex];
      expect(restoreCommand.params['address'], '11:22:33:44:55:66');
    },
  );

  test('Bluetooth playback preparation mutes WebRTC voice path', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: commandClient,
      eventLog: EventLogController(),
      onStateChanged: (_) {},
    );

    await controller.start(defaultAppConfig, copy);
    await _flushAsync();
    final connection = transport.connections.single;
    connection.emit(jsonEncode({'type': 'welcome'}));
    await _flushAsync();
    connection.emit(
      jsonEncode({
        'type': 'list',
        'producers': [
          {'id': 'producer-1'},
        ],
      }),
    );
    await _flushAsync();

    await controller.prepareBluetoothAudioPlayback(defaultAppConfig, copy);

    expect(runtime.peers.single.localAudioEnabled, isFalse);
    expect(runtime.peers.single.remoteAudioMuted, isTrue);
    expect(controller.state.audio.remoteAudioMuted, isTrue);
    expect(
      commandClient.commands.map((command) => command.id),
      containsAllInOrder([
        ReachyCommandId.mediaWebRtcPttStop.value,
        ReachyCommandId.mediaClearIncomingAudio.value,
      ]),
    );

    await controller.stop(copy);
  });

  test(
    'PTT and headset are blocked when answer lacks upstream audio',
    () async {
      final runtime = FakeWebRtcRuntime(answerSdp: _recvonlyAudioAnswerSdp);
      final transport = _RecordingWebSocketTransport();
      final commandClient = _FakeCommandClient();
      final controller = DaemonWebRtcSessionController(
        runtime: runtime,
        transport: transport,
        commandClient: commandClient,
        eventLog: EventLogController(),
        onStateChanged: (_) {},
      );

      await controller.start(defaultAppConfig, copy);
      await _flushAsync();
      final connection = transport.connections.single;
      connection.emit(jsonEncode({'type': 'welcome'}));
      await _flushAsync();
      connection.emit(
        jsonEncode({
          'type': 'list',
          'producers': [
            {'id': 'producer-1'},
          ],
        }),
      );
      await _flushAsync();
      connection.emit(
        jsonEncode({
          'type': 'startSession',
          'sessionId': 'session-1',
          'offer': 'remote-offer',
        }),
      );
      await _flushAsync();

      expect(controller.state.audio.upstreamNegotiated, isFalse);
      expect(controller.state.audio.detail, contains('upstream audio'));

      await controller.setPushToTalkActive(defaultAppConfig, true, copy);
      await controller.setAudioMode(
        defaultAppConfig,
        WebRtcAudioMode.headsetConversation,
        copy,
      );

      final ids = commandClient.commands.map((command) => command.id).toList();
      expect(ids, isNot(contains(ReachyCommandId.mediaWebRtcPttStart.value)));
      expect(runtime.peers.single.localAudioEnabled, isFalse);

      await controller.stop(copy);
    },
  );

  test('SDP media direction parser detects upstream audio', () {
    const sdp =
        'v=0\r\n'
        'm=video 9 UDP/TLS/RTP/SAVPF 96\r\n'
        'a=recvonly\r\n'
        'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
        'a=sendrecv\r\n';

    expect(sdpMediaDirection(sdp, 'audio'), 'sendrecv');
    expect(sdpMediaDirections(sdp), {'video': 'recvonly', 'audio': 'sendrecv'});
  });

  test('signal parser preserves SDP terminal CRLF', () {
    final message = DaemonWebRtcSignalMessage.parse(
      jsonEncode({
        'type': 'peer',
        'sdp': {'type': 'offer', 'sdp': 'v=0\r\n'},
      }),
    );
    final legacy = DaemonWebRtcSignalMessage.parse(
      jsonEncode({'type': 'startSession', 'offer': 'v=0\r\n'}),
    );

    expect(message.sdpText, 'v=0\r\n');
    expect(legacy.offer, 'v=0\r\n');
  });

  test('dispose closes resources and ignores late messages', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final states = <DaemonWebRtcSessionState>[];
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: _FakeCommandClient(),
      eventLog: EventLogController(),
      onStateChanged: states.add,
    );

    await controller.start(defaultAppConfig, copy);
    await _flushAsync();
    final connection = transport.connections.single;
    await controller.dispose();
    connection.emit(jsonEncode({'type': 'welcome'}));
    await _flushAsync();

    expect(connection.closed, isTrue);
    expect(states.last.status, DaemonWebRtcSessionStatus.signalling);
    expect(connection.sent, isEmpty);
  });

  test('socket close before live moves session to error', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final controller = DaemonWebRtcSessionController(
      runtime: runtime,
      transport: transport,
      commandClient: _FakeCommandClient(),
      eventLog: EventLogController(),
      onStateChanged: (_) {},
    );

    await controller.start(defaultAppConfig, copy);
    await transport.connections.single.complete();
    await _flushAsync();

    expect(controller.state.status, DaemonWebRtcSessionStatus.error);
    expect(controller.state.detail, copy.webRtcClosed);
  });

  test('media route change keeps active WebRTC session running', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final controller = MediaController(
      httpClient: ReachyHttpClient(),
      commandClient: commandClient,
      eventLog: EventLogController(),
      webRtcRuntime: runtime,
      webSocketTransport: transport,
    );

    await controller.ensureWebRtcRuntimeChecked(copy);
    await controller.startDaemonWebRtc(defaultAppConfig, copy);
    await _flushAsync();

    expect(transport.connections.single.closed, isFalse);
    expect(runtime.surfaces.single.disposed, isFalse);

    controller.handleRouteChanged(DesktopRouteId.overview, copy);
    await _flushAsync();

    expect(transport.connections.single.closed, isFalse);
    expect(runtime.surfaces.single.disposed, isFalse);
    expect(controller.state.webRtc.running, isTrue);

    await controller.stopDaemonWebRtc(copy);
    await _flushAsync();

    expect(transport.connections.single.closed, isTrue);
    expect(runtime.surfaces.single.disposed, isTrue);
    expect(controller.state.webRtc.status, DaemonWebRtcSessionStatus.idle);

    controller.dispose();
  });

  test('media tab change keeps active WebRTC session running', () async {
    final runtime = FakeWebRtcRuntime();
    final transport = _RecordingWebSocketTransport();
    final commandClient = _FakeCommandClient();
    final controller = MediaController(
      httpClient: ReachyHttpClient(),
      commandClient: commandClient,
      eventLog: EventLogController(),
      webRtcRuntime: runtime,
      webSocketTransport: transport,
    );

    await controller.ensureWebRtcRuntimeChecked(copy);
    await controller.startDaemonWebRtc(defaultAppConfig, copy);
    await _flushAsync();

    controller.setTab(MediaTab.audio, copy);
    await _flushAsync();

    expect(transport.connections.single.closed, isFalse);
    expect(runtime.surfaces.single.disposed, isFalse);
    expect(controller.state.webRtc.running, isTrue);

    await controller.stopDaemonWebRtc(copy);
    controller.dispose();
  });

  test(
    'Bluetooth preparation through media controller keeps WebRTC video session',
    () async {
      final runtime = FakeWebRtcRuntime();
      final transport = _RecordingWebSocketTransport();
      final commandClient = _FakeCommandClient();
      final controller = MediaController(
        httpClient: ReachyHttpClient(),
        commandClient: commandClient,
        eventLog: EventLogController(),
        webRtcRuntime: runtime,
        webSocketTransport: transport,
      );

      await controller.ensureWebRtcRuntimeChecked(copy);
      await controller.startDaemonWebRtc(defaultAppConfig, copy);
      await _flushAsync();
      final connection = transport.connections.single;
      expect(controller.state.webRtc.running, isTrue);

      await controller.prepareBluetoothAudioPlayback(defaultAppConfig, copy);
      await _flushAsync();

      expect(connection.closed, isFalse);
      expect(controller.state.webRtc.running, isTrue);
      expect(
        commandClient.commands.map((command) => command.id),
        contains(ReachyCommandId.mediaClearIncomingAudio.value),
      );

      controller.dispose();
    },
  );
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
      timestamp: DateTime.now(),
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

  void emit(String text) {
    if (!_messages.isClosed) _messages.add(text);
  }

  Future<void> complete() async {
    await _messages.close();
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    if (!_messages.isClosed) await _messages.close();
  }
}

Future<void> _flushAsync() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}
