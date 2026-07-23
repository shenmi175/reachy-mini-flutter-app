import 'dart:convert';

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
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/livekit/fake_livekit_runtime.dart';
import 'package:reachy_mini_flutter/src/services/livekit/reachy_livekit_runtime.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/runtime_mode.dart';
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
    final controller = _StaticMediaController(
      MediaState(
        tab: MediaTab.camera,
        refreshing: false,
        runtime: _edgeRuntime('starting'),
        liveKit: LiveKitSessionState.initial().copyWith(
          status: LiveKitSessionStatus.connected,
          detail: 'LiveKit connected; waiting for robot video track',
          capabilities: LiveKitRuntimeCapabilities.available(
            'fake livekit ready',
          ),
          surface: FakeLiveKitRoomHandle(visibleVideo: false),
        ),
      ),
    );
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.camera,
      controllerOverride: controller,
    );

    await _pumpMediaPage(tester, harness, settle: false);

    expect(find.text('WAIT'), findsWidgets);
    expect(find.text('LIVE'), findsNothing);
  });

  testWidgets(
    'camera tab uses Edge daemon availability and media events only',
    (tester) async {
      final controller = _StaticMediaController(
        MediaState(
          tab: MediaTab.camera,
          refreshing: false,
          runtime: _edgeRuntime('idle', daemonAvailable: false),
          liveKit: LiveKitSessionState.initial().copyWith(
            status: LiveKitSessionStatus.idle,
            capabilities: LiveKitRuntimeCapabilities.available(
              'fake livekit ready',
            ),
          ),
        ),
      );
      final harness = _MediaHarness(
        copy: copy,
        tab: MediaTab.camera,
        controllerOverride: controller,
      );
      harness.eventLog.warn(
        'WebSocket fallback failed for /ws/v2/live',
        tags: const ['media'],
      );
      harness.eventLog.info(
        'Edge media status refreshed',
        tags: const ['media', 'edge'],
      );

      await _pumpMediaPage(tester, harness, settle: false);

      expect(find.text(copy.media.daemonCameraOffline), findsWidgets);
      expect(find.text('0'), findsOneWidget);
      expect(find.textContaining('WebSocket fallback'), findsNothing);
      expect(find.text('Edge media status refreshed'), findsOneWidget);
    },
  );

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
    expect(find.textContaining('gst-stream-error-quark:-5'), findsNothing);
  });

  testWidgets('bluetooth tab includes playback and device controls', (
    tester,
  ) async {
    final harness = _MediaHarness(copy: copy, tab: MediaTab.bluetooth);

    await _pumpMediaPage(tester, harness);

    expect(find.text(copy.media.startPairing), findsOneWidget);
    expect(find.text(copy.media.stopPairing), findsOneWidget);
    expect(find.text(copy.media.startBluetoothAudio), findsOneWidget);
    expect(find.text(copy.media.stopBluetoothAudio), findsOneWidget);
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
    expect(calls, isNot(contains('/api/v1/media/library/files')));
  });

  testWidgets('recovered recording is labelled as source unverified', (
    tester,
  ) async {
    final controller = _StaticMediaController(
      MediaState(
        tab: MediaTab.camera,
        refreshing: false,
        runtime: _edgeRuntime('idle'),
        liveKit: LiveKitSessionState.initial(),
        recordingStatus: ApiResult<Object?>(
          ok: true,
          latencyMs: 1,
          timestamp: DateTime(2026, 7, 11),
          data: const {
            'ok': true,
            'data': {
              'recording': {
                'running': false,
                'path': 'recordings/recovered.mp4',
                'durationMs': 15000,
                'sizeBytes': 8192,
                'videoCodec': 'h264',
                'audioCodec': 'aac',
                'hasAudio': true,
                'recoveredFromMediaRoot': true,
              },
            },
          },
        ),
      ),
    );
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.camera,
      controllerOverride: controller,
    );

    await _pumpMediaPage(tester, harness);

    expect(
      find.textContaining(copy.media.recoveredRecordingUnverified),
      findsOneWidget,
    );
    expect(find.textContaining(copy.media.recentRecording), findsNothing);
  });

  testWidgets(
    'camera no-buffer diagnostic blocks stale capture and recording start',
    (tester) async {
      final calls = <String>[];
      final harness = _MediaHarness(
        copy: copy,
        tab: MediaTab.camera,
        httpClient: ReachyHttpClient(
          client: _recordingStopClient(
            calls: calls,
            videoState: 'idle',
            initialRecordingRunning: false,
          ),
        ),
      );

      await harness.controller.refreshRuntime(defaultAppConfig);
      expect(
        harness.controller.state.runtime.canStartRecording.reasonCode,
        'validated_video_required',
      );
      await _pumpMediaPage(tester, harness);

      expect(
        find.textContaining('daemon_media_no_video_buffers'),
        findsNothing,
      );
      await tester.tap(find.text(copy.media.captureStill));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();

      expect(calls, isNot(contains('/api/v1/media/screenshots')));
      expect(calls, isNot(contains('/api/v1/media/recordings/start')));
      expect(
        find.textContaining(copy.media.validatedVideoRequired),
        findsWidgets,
      );
    },
  );

  testWidgets(
    'recording start is enabled with visible video when audio is optional',
    (tester) async {
      final controller = _StaticMediaController(
        MediaState(
          tab: MediaTab.camera,
          refreshing: false,
          runtime: _edgeRuntime('live'),
          liveKit: LiveKitSessionState.initial().copyWith(
            status: LiveKitSessionStatus.live,
            detail: 'visible frame',
            capabilities: LiveKitRuntimeCapabilities.available(
              'fake livekit ready',
            ),
            surface: FakeLiveKitRoomHandle(visibleVideo: true),
          ),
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
        ),
      );
      final harness = _MediaHarness(
        copy: copy,
        tab: MediaTab.camera,
        controllerOverride: controller,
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
        runtime: _edgeRuntime('idle'),
        liveKit: LiveKitSessionState.initial(),
      ),
    );
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.camera,
      controllerOverride: controller,
    );

    await _pumpMediaPage(tester, harness);

    expect(find.text(copy.media.videoIdle), findsWidgets);
    expect(find.text('Live video stopped'), findsOneWidget);
    expect(find.text('WebRTC connected'), findsNothing);
  });

  testWidgets('audio tab starts bluetooth source with connected A2DP address', (
    tester,
  ) async {
    final calls = <String>[];
    final bodies = <Object?>[];
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      httpClient: ReachyHttpClient(
        client: _edgeBluetoothClient(
          calls,
          bodies: bodies,
          audioRoutes: const [
            {
              'id': 'bluealsa-reachy-speaker',
              'name': 'Bluetooth A2DP via Agent WebRTC',
              'kind': 'webrtc-audio-bridge',
              'available': true,
            },
          ],
          audioMixer: const {
            'available': true,
            'running': true,
            'activeSources': 0,
            'bluetooth': null,
          },
        ),
      ),
    );

    await harness.controller.refreshRuntime(defaultAppConfig);
    await _pumpMediaPage(tester, harness);

    await tester.tap(find.text(copy.media.startBluetoothAudio));
    await tester.pumpAndSettle();

    expect(calls, contains('/api/v1/media/bluetooth/start:POST'));
    expect(
      bodies.whereType<Map<String, Object?>>().last['address'],
      'C8:68:DE:49:E8:08',
    );
  });

  testWidgets('audio tab blocks bluetooth source when no connected device', (
    tester,
  ) async {
    final calls = <String>[];
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      httpClient: ReachyHttpClient(
        client: _edgeBluetoothClient(calls, connected: false),
      ),
    );

    await harness.controller.refreshRuntime(defaultAppConfig);
    await _pumpMediaPage(tester, harness);

    await tester.tap(find.text(copy.media.startBluetoothAudio));
    await tester.pumpAndSettle();

    expect(calls, isNot(contains('/api/v1/media/bluetooth/start:POST')));
    expect(
      find.textContaining(copy.media.bluetoothDeviceNotConnected),
      findsWidgets,
    );
  });

  testWidgets('audio tab follows Edge capability over stale mixer state', (
    tester,
  ) async {
    final calls = <String>[];
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      httpClient: ReachyHttpClient(
        client: _edgeBluetoothClient(
          calls,
          audioMixer: const {
            'available': true,
            'running': true,
            'audioReady': true,
            'buffers': 100,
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
      ),
    );

    await harness.controller.refreshRuntime(defaultAppConfig);
    await _pumpMediaPage(tester, harness);

    await tester.tap(find.text(copy.media.startBluetoothAudio));
    await tester.pumpAndSettle();

    expect(calls, contains('/api/v1/media/bluetooth/start:POST'));
  });

  testWidgets('audio tab stops active bridge through Edge', (tester) async {
    final calls = <String>[];
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      httpClient: ReachyHttpClient(
        client: _edgeBluetoothClient(
          calls,
          running: true,
          audioMixer: const {
            'available': false,
            'running': false,
            'activeSources': 0,
          },
        ),
      ),
    );

    await harness.controller.refreshRuntime(defaultAppConfig);
    await _pumpMediaPage(tester, harness);

    await tester.tap(find.text(copy.media.stopBluetoothAudio));
    await tester.pumpAndSettle();

    expect(calls, contains('/api/v1/media/bluetooth/stop:POST'));
  });

  testWidgets('audio tab shows stutter diagnostics in stats pill', (
    tester,
  ) async {
    final controller = _StaticMediaController(
      MediaState(
        tab: MediaTab.audio,
        refreshing: false,
        runtime: _edgeRuntime(
          'idle',
          audioMixer: const {
            'available': true,
            'running': true,
            'audioReady': true,
            'buffers': 100,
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
        liveKit: LiveKitSessionState.initial(),
      ),
    );
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      controllerOverride: controller,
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
            commandState: const CommandState(),
            config: defaultAppConfig,
            controller: harness.controller,
            copy: harness.copy,
            events: harness.eventLog.entries,
            onCommand: onCommand ?? _noopCommand,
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
    MediaController? controllerOverride,
  }) : eventLog = EventLogController() {
    controller =
        controllerOverride ??
        MediaController(
          httpClient: httpClient ?? ReachyHttpClient(),
          eventLog: eventLog,
          liveKitRuntime: FakeLiveKitRuntime(),
        );
    if (controllerOverride == null) {
      controller.setTab(tab, copy.media);
    }
  }

  final AppCopy copy;
  late final MediaController controller;
  final EventLogController eventLog;
}

class _StaticMediaController extends MediaController {
  _StaticMediaController(this._staticState)
    : super(
        httpClient: ReachyHttpClient(
          client: MockClient((request) async {
            return http.Response('{"ok":true}', 200);
          }),
        ),
        eventLog: EventLogController(),
        liveKitRuntime: FakeLiveKitRuntime(),
      );

  final MediaState _staticState;

  @override
  MediaState get state => _staticState;
}

// ignore: unused_element
MockClient _mediaRootNotReadyClient() {
  return MockClient((request) async {
    final path = request.url.path;
    if (path.endsWith('/api/v1/media/status')) {
      return _edgeStatusResponse();
    }
    if (path.endsWith('/api/v1/media/screenshots')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"id":"capture-1","name":"capture.jpg","relativePath":"captures/capture.jpg","mediaType":"image/jpeg"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/library/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":false,"mediaRoot":{"path":"/mnt/reachy-media","exists":true,"isDirectory":false,"readable":false,"writable":false,"ready":false,"errors":[$_encodedError]},"errors":[$_encodedError]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/library/files')) {
      return http.Response(
        '{"ok":true,"data":{"ok":false,"root":"/mnt/reachy-media","count":0,"items":[],"errors":[$_encodedError]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/recordings/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"running":false,"audioRequired":true,"audioReady":true,"audioEncoder":"voaacenc"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/stream-quality')) {
      return http.Response(
        '{"ok":false,"error":{"code":"stream_quality_metrics_incomplete","message":"bitrate unavailable"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('{"ok":false,"error":$_encodedError}', 404);
  });
}

MockClient _recordingStopClient({
  bool fails = false,
  List<String>? calls,
  String videoState = 'live',
  bool initialRecordingRunning = true,
}) {
  var recordingStopped = false;
  return MockClient((request) async {
    calls?.add(request.url.path);
    final path = request.url.path;
    if (path.endsWith('/api/v1/media/status')) {
      return _edgeStatusResponse(
        videoState: videoState,
        recordingState: recordingStopped
            ? 'complete'
            : initialRecordingRunning
            ? 'recording'
            : 'idle',
        recordingRunning: initialRecordingRunning && !recordingStopped,
        recordingPath: recordingStopped
            ? '/mnt/reachy-media/recordings/valid.mp4'
            : initialRecordingRunning
            ? '/mnt/reachy-media/recordings/running.mp4'
            : '--',
        recordingSizeBytes: recordingStopped
            ? 8192
            : initialRecordingRunning
            ? 4096
            : 0,
      );
    }
    if (path.endsWith('/api/v1/media/screenshots')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"id":"capture-1","name":"capture.jpg","relativePath":"captures/capture.jpg","mediaType":"image/jpeg"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/library/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"mediaRoot":{"path":"/mnt/reachy-media","ready":true},"errors":[]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/library/files')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"count":1,"items":[{"id":"recording-1","name":"valid.mp4","category":"recording","relativePath":"recordings/valid.mp4","sizeBytes":8192,"mimeType":"video/mp4"}]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/recordings/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"running":true,"path":"/mnt/reachy-media/recordings/running.mp4","durationMs":1200,"sizeBytes":4096,"mediaType":"video/mp4","videoCodec":"h264","audioCodec":"aac","hasAudio":true,"audioRequired":true,"audioReady":true,"audioEncoder":"voaacenc"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/recordings/stop') && fails) {
      return http.Response(
        '{"ok":false,"error":{"code":"media_recording_empty_file","message":"Recording file is empty"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/recordings/stop')) {
      recordingStopped = true;
      return http.Response(
        '{"ok":true,"data":{"ok":true,"running":false,"path":"/mnt/reachy-media/recordings/valid.mp4","durationMs":5200,"sizeBytes":8192,"mediaType":"video/mp4","container":"mp4","videoCodec":"h264","audioCodec":"aac","hasAudio":true}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/stream-quality')) {
      return http.Response(
        '{"ok":false,"error":{"code":"stream_quality_metrics_incomplete","message":"bitrate unavailable"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('{"ok":false}', 404);
  });
}

// ignore: unused_element
MockClient _libraryActionsClient(List<String> calls) {
  return MockClient((request) async {
    calls.add('${request.url.path}:${request.method}');
    final path = request.url.path;
    if (path.endsWith('/api/v1/media/status')) {
      return _edgeStatusResponse();
    }
    if (path.endsWith('/api/v1/media/library/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"mediaRoot":{"path":"/mnt/reachy-media","ready":true},"errors":[]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/library/files')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"count":3,"items":[{"id":"recording-empty","name":"empty.mp4","category":"recording","relativePath":"recordings/empty.mp4","sizeBytes":0,"mimeType":"video/mp4","thumbnailUrl":"/api/v1/media/library/files/recording-empty/thumbnail"},{"id":"capture-1","name":"capture.jpg","category":"capture","relativePath":"captures/capture.jpg","sizeBytes":4096,"mimeType":"image/jpeg","thumbnailUrl":"/api/v1/media/library/files/capture-1/thumbnail"},{"id":"archived-1","name":"archived.mp4","category":"recording","relativePath":"recordings/archive/archived.mp4","sizeBytes":8192,"mimeType":"video/mp4","archived":true}]} }',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/library/files/capture-1') &&
        request.method == 'DELETE') {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"deleted":true,"id":"capture-1","relativePath":"captures/capture.jpg"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/recordings/status')) {
      return http.Response(
        '{"ok":true,"data":{"ok":true,"running":false,"audioRequired":true,"audioReady":true,"audioEncoder":"voaacenc"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/media/stream-quality')) {
      return http.Response(
        '{"ok":false,"error":{"code":"stream_quality_metrics_incomplete","message":"bitrate unavailable"}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('{"ok":false}', 404);
  });
}

MockClient _edgeBluetoothClient(
  List<String> calls, {
  List<Object?>? bodies,
  bool connected = true,
  bool running = false,
  List<Map<String, Object?>>? audioRoutes,
  Map<String, Object?>? audioMixer,
}) {
  var active = running;
  return MockClient((request) async {
    final call = '${request.url.path}:${request.method}';
    calls.add(call);
    if (request.body.isNotEmpty) {
      bodies?.add(jsonDecode(request.body));
    }
    if (request.url.path.endsWith('/api/v1/media/status')) {
      return _edgeStatusResponse(
        bluetoothConnected: connected,
        bluetoothRunning: active,
        audioRoutes: audioRoutes,
        audioMixer: audioMixer,
      );
    }
    if (request.url.path.endsWith('/api/v1/media/bluetooth/start')) {
      active = true;
      return http.Response(
        '{"ok":true,"data":{"state":"waiting_audio","running":true}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path.endsWith('/api/v1/media/bluetooth/stop')) {
      active = false;
      return http.Response(
        '{"ok":true,"data":{"state":"connected","running":false}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response(
      '{"ok":false,"error":{"code":"not_found","message":"not found"}}',
      404,
      headers: {'content-type': 'application/json'},
    );
  });
}

const _encodedError =
    '{"code":"media_root_automount_not_ready","message":"Media root is an automount placeholder and is not mounted"}';

EdgeMediaRuntimeState _edgeRuntime(
  String videoState, {
  bool daemonAvailable = true,
  bool agentAvailable = true,
  List<Map<String, Object?>>? audioRoutes,
  Map<String, Object?>? audioMixer,
}) {
  final live = videoState == 'live';
  final running = live || videoState == 'starting';
  return EdgeMediaRuntimeState.fromApi({
    'revision': 1,
    'observedAt': '2026-07-11T00:00:00Z',
    'overall': 'ready',
    'capture': {'captureEnabled': true},
    'video': {
      'state': videoState,
      'daemonAvailable': daemonAvailable,
      'bridge': {'fps': live ? 25 : 0, 'lastFrameAgeMs': live ? 10 : null},
    },
    'liveKit': {
      'videoTracks': live
          ? [
              {'width': 1280, 'height': 720},
            ]
          : <Object?>[],
    },
    'recording': {'state': 'idle', 'running': false},
    'audio': {
      'state': agentAvailable ? 'online' : 'offline',
      'agentAvailable': agentAvailable,
      'routes': audioRoutes ?? const <Map<String, Object?>>[],
      'mixer': audioMixer ?? const <String, Object?>{},
      'outputVolume': {'volume': 60},
      'microphoneVolume': {'volume': 60},
      'errors': const <Object?>[],
    },
    'bluetooth': {
      'state': 'connected',
      'running': false,
      'connected': true,
      'device': {
        'address': 'C8:68:DE:49:E8:08',
        'name': 'Mate 60',
        'connected': true,
      },
      'controller': {
        'available': true,
        'powered': true,
        'devices': [
          {
            'address': 'C8:68:DE:49:E8:08',
            'name': 'Mate 60',
            'connected': true,
          },
        ],
      },
    },
    'capabilities': {
      'canStartLive': {'allowed': !running, 'reasonCode': ''},
      'canStopLive': {'allowed': running, 'reasonCode': ''},
      'canScreenshot': {'allowed': live, 'reasonCode': ''},
      'canStartRecording': {'allowed': live, 'reasonCode': ''},
      'canStopRecording': {'allowed': false, 'reasonCode': ''},
      'canStartBluetooth': {'allowed': true, 'reasonCode': ''},
      'canStopBluetooth': {'allowed': false, 'reasonCode': ''},
    },
    'errors': <Object?>[],
  });
}

http.Response _edgeStatusResponse({
  String videoState = 'idle',
  bool daemonAvailable = true,
  String recordingState = 'idle',
  bool recordingRunning = false,
  String recordingPath = '--',
  int recordingSizeBytes = 0,
  bool bluetoothConnected = true,
  bool bluetoothRunning = false,
  bool agentAvailable = true,
  List<Map<String, Object?>>? audioRoutes,
  Map<String, Object?>? audioMixer,
}) {
  final videoRunning = videoState == 'live' || videoState == 'starting';
  return http.Response(
    jsonEncode({
      'ok': true,
      'data': {
        'revision': 1,
        'observedAt': '2026-07-11T00:00:00Z',
        'overall': 'ready',
        'capture': {'captureEnabled': true},
        'video': {
          'state': videoState,
          'daemonAvailable': daemonAvailable,
          'bridge': {
            'fps': videoState == 'live' ? 25 : 0,
            'lastFrameAgeMs': videoState == 'live' ? 10 : null,
          },
        },
        'liveKit': {
          'videoTracks': videoState == 'live'
              ? [
                  {'width': 1280, 'height': 720},
                ]
              : <Object?>[],
        },
        'recording': {
          'state': recordingState,
          'running': recordingRunning,
          'path': recordingPath,
          'durationMs': recordingState == 'complete' ? 5200 : 1200,
          'sizeBytes': recordingSizeBytes,
          'mediaType': 'video/mp4',
          'videoCodec': 'h264',
          'audioCodec': 'aac',
          'hasAudio': true,
        },
        'audio': {
          'state': agentAvailable ? 'online' : 'offline',
          'agentAvailable': agentAvailable,
          'routes': audioRoutes ?? const <Map<String, Object?>>[],
          'mixer': audioMixer ?? const <String, Object?>{},
          'outputVolume': {'volume': 60},
          'microphoneVolume': {'volume': 60},
          'errors': const <Object?>[],
        },
        'bluetooth': {
          'state': bluetoothRunning
              ? 'playing'
              : bluetoothConnected
              ? 'connected'
              : 'disconnected',
          'running': bluetoothRunning,
          'requested': bluetoothRunning,
          'connected': bluetoothConnected,
          if (bluetoothConnected)
            'device': {
              'address': 'C8:68:DE:49:E8:08',
              'name': 'Mate 60',
              'connected': true,
            },
          'controller': {
            'available': true,
            'powered': true,
            'pairing': false,
            'devices': bluetoothConnected
                ? [
                    {
                      'address': 'C8:68:DE:49:E8:08',
                      'name': 'Mate 60',
                      'connected': true,
                    },
                  ]
                : <Object?>[],
          },
        },
        'capabilities': {
          'canStartLive': {'allowed': !videoRunning, 'reasonCode': ''},
          'canStopLive': {'allowed': videoRunning, 'reasonCode': ''},
          'canScreenshot': {
            'allowed': videoState == 'live',
            'reasonCode': videoState == 'live'
                ? ''
                : 'validated_video_required',
          },
          'canStartRecording': {
            'allowed': videoState == 'live' && !recordingRunning,
            'reasonCode': videoState == 'live'
                ? ''
                : 'validated_video_required',
          },
          'canStopRecording': {
            'allowed': recordingRunning,
            'reasonCode': recordingRunning ? '' : 'recording_not_running',
          },
          'canStartBluetooth': {
            'allowed': bluetoothConnected && !bluetoothRunning,
            'reasonCode': !bluetoothConnected
                ? 'bluetooth_device_not_connected'
                : bluetoothRunning
                ? 'bluetooth_already_running'
                : '',
          },
          'canStopBluetooth': {
            'allowed': bluetoothRunning,
            'reasonCode': bluetoothRunning ? '' : 'bluetooth_not_running',
          },
        },
        'errors': <Object?>[],
      },
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}
