import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/control/command_controller.dart';
import 'package:reachy_mini_flutter/src/features/control/control_panels.dart';
import 'package:reachy_mini_flutter/src/features/media/media_controller.dart';
import 'package:reachy_mini_flutter/src/features/media/media_models.dart';
import 'package:reachy_mini_flutter/src/features/media/media_page.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_controller.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_client.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/runtime_mode.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/fake_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/reachy_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/websocket/app_websocket_transport.dart';
import 'package:reachy_mini_flutter/src/shared/theme/console_theme.dart';

void main() {
  final copy = copyForLanguage(AppLanguage.en);

  testWidgets('camera tab renders dashboard capture and recording controls', (
    tester,
  ) async {
    final harness = _MediaHarness(copy: copy, tab: MediaTab.camera);

    await _pumpMediaPage(tester, harness, settle: false);

    expect(find.text(copy.media.startCameraLive), findsOneWidget);
    expect(find.text(copy.media.stopCameraLive), findsOneWidget);
    expect(find.text(copy.media.captureStill), findsOneWidget);
    expect(find.text('Start recording'), findsOneWidget);
    expect(find.text('Refresh quality'), findsNothing);
    expect(find.text('Bitrate'), findsNothing);
    expect(find.text('Quality'), findsNothing);
    expect(find.text('Recent events'), findsOneWidget);
  });

  testWidgets('camera preview shows WAIT until a visible frame is rendered', (
    tester,
  ) async {
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.camera,
      webRtcRuntime: FakeWebRtcRuntime(visibleFrameOnAttach: false),
    );

    await harness.controller.ensureWebRtcRuntimeChecked(copy.media);
    await harness.controller.startDaemonWebRtc(defaultAppConfig, copy.media);
    await _pumpMediaPage(tester, harness, settle: false);

    expect(find.text('WAIT'), findsWidgets);
    expect(find.text('LIVE'), findsNothing);
    await harness.controller.stopDaemonWebRtc(copy.media);
  });

  testWidgets('audio tab owns bluetooth controls and recovers disconnects', (
    tester,
  ) async {
    final harness = _MediaHarness(copy: copy, tab: MediaTab.audio);

    await _pumpMediaPage(tester, harness, settle: false);

    expect(find.text(copy.media.startBluetoothAudio), findsOneWidget);
    expect(find.text(copy.media.stopBluetoothAudio), findsOneWidget);
    expect(find.text(copy.media.clearAudioMixer), findsOneWidget);
    expect(
      find.textContaining('Source failed; clear mixer first'),
      findsNothing,
    );
    expect(find.textContaining('gst-stream-error-quark:-5'), findsWidgets);
  });

  testWidgets('bluetooth tab keeps pairing/device actions only', (
    tester,
  ) async {
    final harness = _MediaHarness(copy: copy, tab: MediaTab.bluetooth);

    await _pumpMediaPage(tester, harness);

    expect(find.text(copy.media.startPairing), findsOneWidget);
    expect(find.text(copy.media.stopPairing), findsOneWidget);
    expect(find.text(copy.media.startBluetoothAudio), findsNothing);
    expect(find.text(copy.media.stopBluetoothAudio), findsNothing);
  });

  testWidgets('media library shows NAS hard error instead of empty state', (
    tester,
  ) async {
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.library,
      httpClient: ReachyHttpClient(client: _mediaRootNotReadyClient()),
    );

    await harness.controller.refresh(defaultAppConfig);
    await _pumpMediaPage(tester, harness);

    expect(find.text('Media library root is not ready'), findsOneWidget);
    expect(find.textContaining('media_root_automount_not_ready'), findsWidgets);
    expect(find.text(copy.media.libraryEmpty), findsNothing);
  });

  testWidgets('media library does not show empty state before status loads', (
    tester,
  ) async {
    final harness = _MediaHarness(copy: copy, tab: MediaTab.library);

    await _pumpMediaPage(tester, harness);

    expect(find.text('Media library root is not ready'), findsOneWidget);
    expect(find.text(copy.media.libraryEmpty), findsNothing);
  });

  testWidgets('recording stop failure is visible on camera tab', (
    tester,
  ) async {
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.camera,
      httpClient: ReachyHttpClient(client: _recordingStopClient(fails: true)),
    );

    await harness.controller.refresh(defaultAppConfig);
    await _pumpMediaPage(tester, harness);

    final stopButton = find.text('Stop recording');
    await tester.ensureVisible(stopButton);
    await tester.tap(stopButton);
    await tester.pumpAndSettle();
    await _pumpMediaPage(tester, harness);

    expect(find.textContaining('media_recording_empty_file'), findsWidgets);
    expect(
      harness.eventLog.entries.any(
        (entry) =>
            entry.message.startsWith('Media recording stop failed') &&
            entry.details['errorCode'] == 'media_recording_empty_file',
      ),
      isTrue,
    );
  });

  testWidgets('recording stop success shows output summary', (tester) async {
    final calls = <String>[];
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.camera,
      httpClient: ReachyHttpClient(client: _recordingStopClient(calls: calls)),
    );

    await harness.controller.refresh(defaultAppConfig);
    await _pumpMediaPage(tester, harness);

    final stopButton = find.text('Stop recording');
    await tester.ensureVisible(stopButton);
    await tester.tap(stopButton);
    await tester.pumpAndSettle();
    await _pumpMediaPage(tester, harness);

    final recording = normalizeRecordingStatus(
      harness.controller.state.recordingStatus,
    );
    expect(recording.path, contains('valid.mp4'));
    expect(find.textContaining('Last recording'), findsOneWidget);
    expect(find.textContaining('h264/aac'), findsOneWidget);
    expect(calls, contains('/api/v2/media/library/files'));
  });

  testWidgets(
    'camera no-buffer diagnostic allows capture but blocks recording start',
    (tester) async {
      final calls = <String>[];
      final harness = _MediaHarness(
        copy: copy,
        tab: MediaTab.camera,
        httpClient: ReachyHttpClient(
          client: _recordingStopClient(calls: calls),
        ),
        snapshot: _mediaSnapshot(
          cameraSource: const {
            'id': 'daemon-webrtc',
            'name': 'Daemon WebRTC',
            'kind': 'daemon-webrtc',
            'status': 'degraded',
            'ready': false,
            'detail': 'daemon_media_no_video_buffers',
            'errors': [
              {
                'code': 'daemon_media_no_video_buffers',
                'message': 'Daemon media graph has no video buffers',
              },
            ],
          },
        ),
      );

      await _pumpMediaPage(tester, harness);

      expect(
        find.textContaining('daemon_media_no_video_buffers'),
        findsWidgets,
      );
      await tester.tap(find.text(copy.media.captureStill));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();

      expect(calls, contains('/api/v2/media/camera/captures'));
      expect(calls, isNot(contains('/api/v2/media/recordings/start')));
      expect(
        find.textContaining(
          'Start live video and wait for a visible frame before recording',
        ),
        findsWidgets,
      );
    },
  );

  testWidgets(
    'recording start is enabled with visible video when audio is optional',
    (tester) async {
      final surface = FakeWebRtcVideoSurfaceHandle();
      await surface.attachRemoteStream('remote-stream');
      final controller = _StaticMediaController(
        MediaState(
          tab: MediaTab.camera,
          refreshing: false,
          recordingStatus: ApiResult<Object?>(
            ok: true,
            latencyMs: 1,
            timestamp: DateTime(2026, 7, 5),
            data: const {
              'ok': true,
              'data': {
                'ok': true,
                'running': false,
                'audioRequired': false,
                'audioReady': false,
                'audioCodec': 'none',
              },
            },
          ),
          webRtc: DaemonWebRtcSessionState.initial().copyWith(
            status: DaemonWebRtcSessionStatus.live,
            detail: 'visible frame',
            capabilities: WebRtcRuntimeCapabilities.available('fake ready'),
            surface: surface,
          ),
        ),
      );
      final harness = _MediaHarness(
        copy: copy,
        tab: MediaTab.camera,
        controllerOverride: controller,
        snapshot: _mediaSnapshot(
          mediaRuntime: const {
            'camera': {'enabled': true, 'running': true},
          },
        ),
      );

      await _pumpMediaPage(tester, harness);

      final startRecording = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Start recording'),
      );
      expect(startRecording.onPressed, isNotNull);
    },
  );

  testWidgets('stopped live video reports idle status instead of connected', (
    tester,
  ) async {
    final controller = _StaticMediaController(
      MediaState(
        tab: MediaTab.camera,
        refreshing: false,
        webRtc: DaemonWebRtcSessionState.initial().copyWith(
          capabilities: WebRtcRuntimeCapabilities.available('fake ready'),
        ),
      ),
    );
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.camera,
      controllerOverride: controller,
      snapshot: _mediaSnapshot(
        mediaRuntime: const {
          'camera': {'enabled': false, 'running': false},
        },
      ),
    );

    await _pumpMediaPage(tester, harness);

    expect(find.text('Stopped'), findsWidgets);
    expect(find.text('Live video stopped'), findsOneWidget);
    expect(find.text('WebRTC connected'), findsNothing);
  });

  testWidgets('media library shows file actions and can delete an item', (
    tester,
  ) async {
    final calls = <String>[];
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.library,
      httpClient: ReachyHttpClient(client: _libraryActionsClient(calls)),
    );

    await harness.controller.refresh(defaultAppConfig);
    await _pumpMediaPage(tester, harness);

    expect(find.text('empty.mp4'), findsNothing);
    expect(find.text('capture.jpg'), findsOneWidget);
    expect(find.text('archived.mp4'), findsOneWidget);
    expect(find.textContaining('Empty file'), findsNothing);
    expect(find.textContaining('Archived'), findsOneWidget);
    expect(find.text('Archive'), findsWidgets);
    expect(find.text('Delete'), findsWidgets);
    expect(find.byType(Image), findsOneWidget);

    final deleteButton = find.text('Delete').first;
    await tester.ensureVisible(deleteButton);
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(calls, contains('/api/v2/media/library/files/capture-1:DELETE'));
    expect(calls, contains('/api/v2/media/library/status:GET'));
    expect(calls, contains('/api/v2/media/library/files:GET'));
  });

  testWidgets('audio tab starts bluetooth source with connected A2DP address', (
    tester,
  ) async {
    ReachyCommandRequest? captured;
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      snapshot: _mediaSnapshot(
        audioRoutes: const {
          'ok': true,
          'routes': [
            {
              'id': 'bluealsa-reachy-speaker',
              'name': 'Bluetooth A2DP via Agent WebRTC',
              'kind': 'webrtc-audio-bridge',
              'available': true,
            },
          ],
          'bluetoothBridge': {
            'kind': 'webrtc-audio-bridge',
            'running': false,
            'dependenciesReady': true,
            'workerDiagnostics': {'bluetoothReady': true},
          },
          'playback': {
            'streamActive': true,
            'activePcms': [
              {'address': 'C8:68:DE:49:E8:08', 'profile': 'a2dp'},
            ],
          },
          'activeStream': {'address': 'C8:68:DE:49:E8:08'},
        },
        audioMixer: const {
          'available': true,
          'running': true,
          'activeSources': 0,
          'bluetooth': null,
        },
      ),
    );

    await _pumpMediaPage(
      tester,
      harness,
      onCommand:
          (
            context,
            request, {
            required label,
            required requiresConfirmation,
          }) async {
            Object.hash(context, label, requiresConfirmation);
            captured = request;
          },
    );

    await tester.tap(find.text(copy.media.startBluetoothAudio));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.commandId, ReachyCommandId.mediaBluetoothAudioStart);
    expect(captured!.params['address'], 'C8:68:DE:49:E8:08');
  });

  testWidgets('audio tab blocks bluetooth source when no connected device', (
    tester,
  ) async {
    ReachyCommandRequest? captured;
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      snapshot: _mediaSnapshot(
        audioRoutes: const {
          'ok': true,
          'bluetoothBridge': {
            'kind': 'webrtc-audio-bridge',
            'running': false,
            'dependenciesReady': true,
            'workerDiagnostics': {'bluetoothReady': true},
          },
          'playback': {
            'streamActive': true,
            'activePcms': [
              {'address': 'C8:68:DE:49:E8:08', 'profile': 'a2dp'},
            ],
          },
          'activeStream': {'address': 'C8:68:DE:49:E8:08'},
        },
        connectedDevices: const [],
      ),
    );

    await _pumpMediaPage(
      tester,
      harness,
      onCommand:
          (
            context,
            request, {
            required label,
            required requiresConfirmation,
          }) async {
            Object.hash(context, label, requiresConfirmation);
            captured = request;
          },
    );

    await tester.tap(find.text(copy.media.startBluetoothAudio));
    await tester.pumpAndSettle();

    expect(captured, isNull);
    expect(
      find.textContaining('No connected Bluetooth A2DP device'),
      findsWidgets,
    );
  });

  testWidgets('audio tab can restart stale stuttering bluetooth source', (
    tester,
  ) async {
    ReachyCommandRequest? captured;
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      snapshot: _mediaSnapshot(
        audioMixer: const {
          'available': true,
          'running': true,
          'activeSources': 1,
          'maxBufferGapMs': 333,
          'queueUnderrunCount': 350000,
          'stutterRisk': true,
          'stutterLevel': 'bad',
          'bluetooth': {
            'kind': 'bluetooth',
            'running': true,
            'active': true,
            'metadata': {'device': 'bluealsa:PROFILE=a2dp'},
          },
        },
      ),
    );

    await _pumpMediaPage(
      tester,
      harness,
      onCommand:
          (
            context,
            request, {
            required label,
            required requiresConfirmation,
          }) async {
            Object.hash(context, label, requiresConfirmation);
            captured = request;
          },
    );

    await tester.tap(find.text(copy.media.startBluetoothAudio));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.commandId, ReachyCommandId.mediaBluetoothAudioStart);
    expect(captured!.params['address'], 'C8:68:DE:49:E8:08');
  });

  testWidgets('audio tab stops active agent WebRTC bluetooth bridge', (
    tester,
  ) async {
    ReachyCommandRequest? captured;
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      snapshot: _mediaSnapshot(
        audioRoutes: const {
          'kind': 'webrtc-audio-bridge',
          'running': true,
          'address': 'C8:68:DE:49:E8:08',
          'audioReady': true,
          'webrtcConnected': true,
          'audioBuffers': 8,
          'audioBytes': 2048,
        },
        audioMixer: const {
          'available': false,
          'running': false,
          'activeSources': 0,
        },
      ),
    );

    await _pumpMediaPage(
      tester,
      harness,
      onCommand:
          (
            context,
            request, {
            required label,
            required requiresConfirmation,
          }) async {
            Object.hash(context, label, requiresConfirmation);
            captured = request;
          },
    );

    await tester.tap(find.text(copy.media.stopBluetoothAudio));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.commandId, ReachyCommandId.mediaBluetoothAudioStop);
  });

  testWidgets('audio tab shows stutter diagnostics in stats pill', (
    tester,
  ) async {
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      snapshot: _mediaSnapshot(
        audioMixer: const {
          'available': true,
          'running': true,
          'activeSources': 1,
          'lastBufferGapMs': 11,
          'maxBufferGapMs': 101,
          'queueUnderrunCount': 25,
          'queueOverrunCount': 1,
          'stutterRisk': true,
          'stutterLevel': 'bad',
          'stutterReasons': ['max gap 101ms', 'queue overruns 1'],
          'bluetooth': {
            'kind': 'bluetooth',
            'running': true,
            'active': true,
            'metadata': {'address': 'C8:68:DE:49:E8:08'},
          },
        },
      ),
    );

    await _pumpMediaPage(tester, harness);

    expect(find.textContaining('stutter risk: max gap 101ms'), findsOneWidget);
    expect(find.textContaining('underrun 25'), findsOneWidget);
    expect(find.textContaining('overrun 1'), findsOneWidget);
    expect(find.textContaining('last gap 11ms'), findsOneWidget);
    expect(find.textContaining('max gap 101ms'), findsWidgets);
  });
}

Future<void> _pumpMediaPage(
  WidgetTester tester,
  _MediaHarness harness, {
  CommandIntentHandler? onCommand,
  bool settle = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: buildConsoleTheme(Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MediaPage(
            agentOnline: true,
            commandState: const CommandState(),
            config: defaultAppConfig,
            controller: harness.controller,
            copy: harness.copy,
            events: harness.eventLog.entries,
            onCommand: onCommand ?? _noopCommand,
            overviewState: OverviewState.initial().copyWith(
              snapshot: harness.snapshot,
            ),
            runtimeMode: RuntimeMode.active,
          ),
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _noopCommand(
  BuildContext context,
  ReachyCommandRequest request, {
  required String label,
  required bool requiresConfirmation,
}) async {
  Object.hash(context, request, label, requiresConfirmation);
}

class _MediaHarness {
  _MediaHarness({
    required this.copy,
    required MediaTab tab,
    ReachyHttpClient? httpClient,
    MonitoringSnapshot? snapshot,
    FakeWebRtcRuntime? webRtcRuntime,
    MediaController? controllerOverride,
  }) : eventLog = EventLogController(),
       snapshot = snapshot ?? _mediaSnapshot(),
       webRtcRuntime = webRtcRuntime ?? FakeWebRtcRuntime(),
       webSocketTransport = _FakeWebSocketTransport() {
    controller =
        controllerOverride ??
        MediaController(
          httpClient: httpClient ?? ReachyHttpClient(),
          commandClient: _FakeCommandClient(),
          eventLog: eventLog,
          webRtcRuntime: this.webRtcRuntime,
          webSocketTransport: webSocketTransport,
        );
    if (controllerOverride == null) {
      controller.setTab(tab, copy.media);
    }
  }

  final AppCopy copy;
  late final MediaController controller;
  final EventLogController eventLog;
  final MonitoringSnapshot snapshot;
  final FakeWebRtcRuntime webRtcRuntime;
  final _FakeWebSocketTransport webSocketTransport;
}

class _StaticMediaController extends MediaController {
  _StaticMediaController(this._staticState)
    : super(
        httpClient: ReachyHttpClient(
          client: MockClient((request) async {
            return http.Response('{"ok":true}', 200);
          }),
        ),
        commandClient: _FakeCommandClient(),
        eventLog: EventLogController(),
        webRtcRuntime: FakeWebRtcRuntime(),
        webSocketTransport: _FakeWebSocketTransport(),
      );

  final MediaState _staticState;

  @override
  MediaState get state => _staticState;
}

MockClient _mediaRootNotReadyClient() {
  return MockClient((request) async {
    final path = request.url.path;
    if (path.endsWith('/api/v2/media/library/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":false,"mediaRoot":{"path":"/mnt/reachy-media","exists":true,"isDirectory":false,"readable":false,"writable":false,"ready":false,"errors":[$_encodedError]},"errors":[$_encodedError]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/library/files')) {
      return http.Response(
        '{"ok":true,"data":{"ok":false,"root":"/mnt/reachy-media","count":0,"items":[],"errors":[$_encodedError]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/recordings/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"running":false,"audioRequired":true,"audioReady":true,"audioEncoder":"voaacenc"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/stream-quality')) {
      return http.Response(
        '{"ok":false,"error":{"code":"stream_quality_metrics_incomplete","message":"bitrate unavailable"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('{"ok":false,"error":$_encodedError}', 404);
  });
}

MockClient _recordingStopClient({bool fails = false, List<String>? calls}) {
  return MockClient((request) async {
    calls?.add(request.url.path);
    final path = request.url.path;
    if (path.endsWith('/api/v2/media/library/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"mediaRoot":{"path":"/mnt/reachy-media","ready":true},"errors":[]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/library/files')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"count":1,"items":[{"id":"recording-1","name":"valid.mp4","category":"recording","relativePath":"recordings/valid.mp4","sizeBytes":8192,"mimeType":"video/mp4"}]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/recordings/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"running":true,"path":"/mnt/reachy-media/recordings/running.mp4","durationMs":1200,"sizeBytes":4096,"mediaType":"video/mp4","videoCodec":"h264","audioCodec":"aac","hasAudio":true,"audioRequired":true,"audioReady":true,"audioEncoder":"voaacenc"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/recordings/stop') && fails) {
      return http.Response(
        '{"ok":false,"error":{"code":"media_recording_empty_file","message":"Recording file is empty"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/recordings/stop')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"running":false,"path":"/mnt/reachy-media/recordings/valid.mp4","durationMs":5200,"sizeBytes":8192,"mediaType":"video/mp4","container":"mp4","videoCodec":"h264","audioCodec":"aac","hasAudio":true}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/stream-quality')) {
      return http.Response(
        '{"ok":false,"error":{"code":"stream_quality_metrics_incomplete","message":"bitrate unavailable"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('{"ok":false}', 404);
  });
}

MockClient _libraryActionsClient(List<String> calls) {
  return MockClient((request) async {
    calls.add('${request.url.path}:${request.method}');
    final path = request.url.path;
    if (path.endsWith('/api/v2/media/library/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"mediaRoot":{"path":"/mnt/reachy-media","ready":true},"errors":[]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/library/files')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"count":3,"items":[{"id":"recording-empty","name":"empty.mp4","category":"recording","relativePath":"recordings/empty.mp4","sizeBytes":0,"mimeType":"video/mp4","thumbnailUrl":"/api/v2/media/library/files/recording-empty/thumbnail"},{"id":"capture-1","name":"capture.jpg","category":"capture","relativePath":"captures/capture.jpg","sizeBytes":4096,"mimeType":"image/jpeg","thumbnailUrl":"/api/v2/media/library/files/capture-1/thumbnail"},{"id":"archived-1","name":"archived.mp4","category":"recording","relativePath":"recordings/archive/archived.mp4","sizeBytes":8192,"mimeType":"video/mp4","archived":true}]} }',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/library/files/capture-1') &&
        request.method == 'DELETE') {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"deleted":true,"id":"capture-1","relativePath":"captures/capture.jpg"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/recordings/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"running":false,"audioRequired":true,"audioReady":true,"audioEncoder":"voaacenc"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v2/media/stream-quality')) {
      return http.Response(
        '{"ok":false,"error":{"code":"stream_quality_metrics_incomplete","message":"bitrate unavailable"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('{"ok":false}', 404);
  });
}

const _encodedError =
    '{"code":"media_root_automount_not_ready","message":"Media root is an automount placeholder and is not mounted"}';

class _FakeCommandClient implements ReachyCommandClient {
  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) async {
    return ReachyCommandResult(
      ok: true,
      commandId: command.id,
      timestamp: DateTime(2026, 6, 28, 10),
      latencyMs: 1,
      data: const {'ok': true},
    );
  }
}

class _FakeWebSocketTransport implements AppWebSocketTransport {
  final connections = <_FakeWebSocketConnection>[];

  @override
  Future<AppWebSocketConnection> connect(Uri uri) async {
    final connection = _FakeWebSocketConnection();
    connections.add(connection);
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
    if (!_messages.isClosed) _messages.add(text);
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    await _messages.close();
  }
}

MonitoringSnapshot _mediaSnapshot({
  Map<String, Object?>? audioMixer,
  Map<String, Object?>? audioRoutes,
  Map<String, Object?>? cameraSource,
  List<Map<String, Object?>>? connectedDevices,
  Map<String, Object?>? mediaRuntime,
}) {
  final timestamp = DateTime(2026, 6, 28, 10);
  final mediaStatus = <String, Object?>{'ready': true, 'state': 'ready'};
  if (mediaRuntime != null) {
    mediaStatus['runtime'] = mediaRuntime;
  }
  final results = <String, ApiResult<Object?>>{
    'daemon.media': okSnapshotResult(mediaStatus, timestamp: timestamp),
  };
  if (mediaRuntime != null) {
    results['daemon.media_runtime'] = okSnapshotResult(
      mediaRuntime,
      timestamp: timestamp,
    );
  }
  results.addAll({
    'daemon.camera': okSnapshotResult({
      'sources': [
        cameraSource ??
            {
              'id': 'daemon-webrtc',
              'name': 'Daemon WebRTC',
              'kind': 'daemon-webrtc',
              'status': 'ready',
              'ready': true,
            },
      ],
    }, timestamp: timestamp),
    'agent.audio_routes': okSnapshotResult(
      audioRoutes ??
          {
            'ok': false,
            'routes': [
              {
                'id': 'bluealsa-reachy-speaker',
                'name': 'Daemon audio mixer Bluetooth source',
                'kind': 'daemon-audio-mixer',
                'default': true,
                'isReachySpeaker': true,
              },
            ],
          },
      timestamp: timestamp,
    ),
    'daemon.audio_mixer': okSnapshotResult(
      audioMixer ??
          {
            'available': true,
            'running': true,
            'activeSources': 0,
            'lastError': 'GstAlsaSrc bluetooth_audio_source streaming stopped',
            'lastErrorCode': 'gst-stream-error-quark:-5',
            'lastFailedSource': 'bluetooth',
            'bluetooth': {
              'kind': 'bluetooth',
              'running': true,
              'active': false,
              'metadata': {'address': 'C8:68:DE:49:E8:08'},
            },
          },
      timestamp: timestamp,
    ),
    'agent.bluetooth_status': okSnapshotResult({
      'available': true,
      'controller': {'powered': true},
      'pairing': {'active': false},
      'connectedDevices':
          connectedDevices ??
          [
            {
              'address': 'C8:68:DE:49:E8:08',
              'name': 'Mate 60 RS',
              'connected': true,
              'paired': true,
              'trusted': true,
              'capabilities': ['A2DP Source', 'AVRCP'],
            },
          ],
    }, timestamp: timestamp),
  });
  return MonitoringSnapshot(timestamp: timestamp, results: results);
}
