import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/media/media_controller.dart';
import 'package:reachy_mini_flutter/src/features/media/media_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/livekit/fake_livekit_runtime.dart';
import 'package:reachy_mini_flutter/src/services/livekit/reachy_livekit_runtime.dart';

void main() {
  final copy = copyForLanguage(AppLanguage.en).media;

  test(
    'capture requests Edge screenshot without refreshing the files page',
    () async {
      final calls = <String>[];
      final controller = _controller(_operationMediaClient(calls: calls));

      await controller.captureStill(defaultAppConfig, copy);

      expect(controller.state.capturing, isFalse);
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.cameraCapture, isNotNull);
      expect(controller.state.operationNotice?.message, copy.imageSaved);
      expect(calls, contains('/api/v1/media/screenshots:POST'));
      await _waitForCall(calls, '/api/v1/media/status:GET');
      expect(calls, isNot(contains('/api/v1/media/library/status:GET')));
      expect(calls, isNot(contains('/api/v1/media/library/files:GET')));
    },
  );

  test(
    'start recording uses local splitmux recorder and refreshes status',
    () async {
      final calls = <String>[];
      final controller = _controller(_operationMediaClient(calls: calls));

      await controller.startRecording(defaultAppConfig, copy);

      final recording = normalizeRecordingStatus(
        controller.state.recordingStatus,
      );
      expect(recording.running, isTrue);
      expect(recording.path, contains('running.mp4'));
      expect(calls, contains('/api/v1/media/recordings/start:POST'));
      expect(controller.state.operationNotice?.message, copy.recordingStarted);
      expect(controller.state.recordingUiPhase, RecordingUiPhase.recording);
      await _waitForCall(calls, '/api/v1/media/status:GET');
      expect(calls, contains('/api/v1/media/status:GET'));
    },
  );

  test(
    'start recording no video buffer fails without operation polling',
    () async {
      final calls = <String>[];
      final controller = _controller(
        _operationMediaClient(calls: calls, startFails: true),
      );

      await controller.startRecording(defaultAppConfig, copy);

      expect(controller.state.recordingBusy, isFalse);
      expect(controller.state.errorMessage, contains('media_no_video_buffer'));
      expect(calls, contains('/api/v1/media/recordings/start:POST'));
      expect(calls, isNot(contains('/api/v1/media/recordings/status:GET')));
    },
  );

  test('start recording operation failure is not treated as success', () async {
    final calls = <String>[];
    final controller = _controller(
      _operationMediaClient(calls: calls, startOperationFails: true),
    );

    await controller.startRecording(defaultAppConfig, copy);

    expect(controller.state.recordingBusy, isFalse);
    expect(
      controller.state.errorMessage,
      contains('media_webrtc_dependency_missing'),
    );
    expect(calls, contains('/api/v1/media/recordings/start:POST'));
    expect(calls, isNot(contains('/api/v1/media/recordings/status:GET')));
  });

  test('stop recording operation failure is not treated as success', () async {
    final calls = <String>[];
    final controller = _controller(
      _operationMediaClient(calls: calls, stopFails: true),
    );

    await controller.stopRecording(defaultAppConfig, copy);
    await _waitForCall(calls, '/api/v1/media/status:GET');

    expect(controller.state.recordingBusy, isFalse);
    expect(
      controller.state.errorMessage,
      contains('media_recording_empty_file'),
    );
    expect(calls, contains('/api/v1/media/recordings/stop:POST'));
    expect(calls, isNot(contains('/api/v1/media/library/status:GET')));
    expect(calls, isNot(contains('/api/v1/media/library/files:GET')));
    expect(calls, contains('/api/v1/media/status:GET'));
  });

  test('stop recording operation success refreshes runtime only', () async {
    final calls = <String>[];
    final controller = _controller(_operationMediaClient(calls: calls));

    await controller.stopRecording(defaultAppConfig, copy);
    expect(
      controller.state.operationNotice?.message,
      anyOf(copy.recordingEnded, copy.recordingSaved),
    );
    await _waitForCall(calls, '/api/v1/media/status:GET');

    final recording = normalizeRecordingStatus(
      controller.state.recordingStatus,
    );
    expect(controller.state.errorMessage, isNull);
    expect(recording.path, contains('valid.mp4'));
    expect(calls, contains('/api/v1/media/recordings/stop:POST'));
    expect(calls, isNot(contains('/api/v1/media/library/files:GET')));
  });

  test(
    'archive library item calls Agent endpoint and refreshes files',
    () async {
      final calls = <String>[];
      final controller = _controller(_operationMediaClient(calls: calls));
      const item = MediaLibraryItem(
        id: 'recording-1',
        name: 'valid.mp4',
        category: 'recording',
        relativePath: 'recordings/valid.mp4',
        sizeBytes: 8192,
        sizeLabel: '8.0 KB',
        modifiedLabel: '--',
        mediaType: 'video/mp4',
        archived: false,
        thumbnailUrl: '',
        raw: null,
      );

      await controller.archiveLibraryItem(defaultAppConfig, item);

      expect(controller.state.libraryActionBusyId, isNull);
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.libraryFiles, isNotNull);
      expect(
        calls,
        contains('/api/v1/media/library/files/recording-1/archive:POST'),
      );
      expect(calls, contains('/api/v1/media/library/status:GET'));
      expect(calls, contains('/api/v1/media/library/files:GET'));
    },
  );

  test(
    'delete library item calls Agent endpoint and refreshes files',
    () async {
      final calls = <String>[];
      final controller = _controller(_operationMediaClient(calls: calls));
      const item = MediaLibraryItem(
        id: 'recording-1',
        name: 'valid.mp4',
        category: 'recording',
        relativePath: 'recordings/valid.mp4',
        sizeBytes: 8192,
        sizeLabel: '8.0 KB',
        modifiedLabel: '--',
        mediaType: 'video/mp4',
        archived: false,
        thumbnailUrl: '',
        raw: null,
      );

      await controller.deleteLibraryItem(defaultAppConfig, item);

      expect(controller.state.libraryActionBusyId, isNull);
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.libraryFiles, isNotNull);
      expect(calls, contains('/api/v1/media/library/files/recording-1:DELETE'));
      expect(calls, contains('/api/v1/media/library/status:GET'));
      expect(calls, contains('/api/v1/media/library/files:GET'));
    },
  );

  test('LiveKit start acquires ready lease and stop releases it', () async {
    final calls = <String>[];
    final requests = <http.Request>[];
    final runtime = FakeLiveKitRuntime(visibleVideo: true);
    final controller = _controller(
      _operationMediaClient(calls: calls, requests: requests),
      liveKitRuntime: runtime,
    );

    await controller.startLiveKitPreview(defaultAppConfig, copy);

    expect(controller.state.liveKit.status, LiveKitSessionStatus.live);
    expect(runtime.lastConnection, isNotNull);
    expect(calls, contains('/api/v1/media/bridge/start:POST'));
    final startRequest = requests.singleWhere(
      (request) => request.url.path.endsWith('/api/v1/media/bridge/start'),
    );
    expect(startRequest.body, contains('"ownerId":"flutter-test"'));

    await controller.stopLiveKitPreview(defaultAppConfig, copy);

    expect(controller.state.liveKit.status, LiveKitSessionStatus.idle);
    final stopRequest = requests.singleWhere(
      (request) => request.url.path.endsWith('/api/v1/media/bridge/stop'),
    );
    expect(stopRequest.body, contains('"leaseId":"lease-1"'));
    controller.dispose();
  });

  test(
    'PTT mutes robot audio before publishing and flushes on release',
    () async {
      final calls = <String>[];
      final runtime = FakeLiveKitRuntime(visibleVideo: true);
      final controller = _controller(
        _operationMediaClient(calls: calls),
        liveKitRuntime: runtime,
      );

      await controller.startLiveKitPreview(defaultAppConfig, copy);
      await controller.setVoiceDiagnosticsEnabled(defaultAppConfig, true);
      runtime.lastHandle!.audioOperations.clear();
      await controller.startPushToTalk(defaultAppConfig);

      expect(calls, contains('/api/v1/media/voice/ptt/start:POST'));
      expect(runtime.lastHandle!.remoteAudioEnabled, isFalse);
      expect(runtime.lastHandle!.microphoneEnabled, isTrue);
      expect(controller.state.liveKit.pttActive, isTrue);
      expect(
        runtime.lastHandle!.audioOperations.take(2).toList(),
        orderedEquals(<String>['remote:off', 'microphone:on']),
      );

      await controller.stopPushToTalk(defaultAppConfig);
      await controller.stopPushToTalk(defaultAppConfig);

      expect(runtime.lastHandle!.microphoneEnabled, isFalse);
      expect(runtime.lastHandle!.remoteAudioEnabled, isFalse);
      expect(calls, contains('/api/v1/media/voice/ptt/stop:POST'));
      expect(
        calls.where((call) => call == '/api/v1/media/voice/ptt/stop:POST'),
        hasLength(1),
      );
      expect(controller.state.liveKit.pttActive, isFalse);
      controller.dispose();
    },
  );

  test(
    'voice diagnostics becomes PTT-ready without waiting for heartbeat',
    () async {
      final calls = <String>[];
      final controller = _controller(
        _operationMediaClient(calls: calls),
        liveKitRuntime: FakeLiveKitRuntime(visibleVideo: true),
      );

      await controller.startLiveKitPreview(defaultAppConfig, copy);
      await controller.setVoiceDiagnosticsEnabled(defaultAppConfig, true);
      await _waitForCall(calls, '/api/v1/media/bridge/status:GET');
      final deadline = DateTime.now().add(const Duration(seconds: 1));
      while (!controller.state.liveKit.pttReady &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(controller.state.liveKit.voiceDiagnosticsActive, isTrue);
      expect(controller.state.liveKit.pttReady, isTrue);
      controller.dispose();
    },
  );

  test(
    'voice diagnostic is baseline and one-shot audio capture is explicit',
    () async {
      final requests = <http.Request>[];
      final controller = _controller(
        _operationMediaClient(requests: requests),
        liveKitRuntime: FakeLiveKitRuntime(visibleVideo: true),
      );

      await controller.startLiveKitPreview(defaultAppConfig, copy);
      controller.setCaptureAudioEvidenceArmed(true);
      await controller.setVoiceDiagnosticsEnabled(defaultAppConfig, true);

      final request = requests.singleWhere(
        (item) => item.url.path.endsWith(
          '/api/v1/media/voice/diagnostics/session/start',
        ),
      );
      expect(request.body, contains('"profile":"baseline"'));
      expect(request.body, contains('"captureAudioEvidence":true'));
      expect(controller.state.liveKit.captureAudioEvidenceArmed, isFalse);
      controller.dispose();
    },
  );

  test(
    'LiveKit bridge failure closes the prepared room without a lease',
    () async {
      final calls = <String>[];
      final runtime = FakeLiveKitRuntime(visibleVideo: true);
      final controller = _controller(
        _operationMediaClient(calls: calls, bridgeStartFails: true),
        liveKitRuntime: runtime,
      );

      await controller.startLiveKitPreview(defaultAppConfig, copy);

      expect(controller.state.liveKit.status, LiveKitSessionStatus.error);
      expect(runtime.lastConnection, isNotNull);
      expect(controller.state.liveKit.detail, contains('bridge_not_ready'));
      expect(controller.state.liveKit.detail, isNot(contains('{"ok"')));
      expect(calls, isNot(contains('/api/v1/media/bridge/stop:POST')));
      controller.dispose();
    },
  );

  test('PTT release during preparation never opens the microphone', () async {
    final calls = <String>[];
    final runtime = FakeLiveKitRuntime(visibleVideo: true);
    final controller = _controller(
      _operationMediaClient(calls: calls),
      liveKitRuntime: runtime,
    );

    await controller.startLiveKitPreview(defaultAppConfig, copy);
    runtime.lastHandle!.audioOperations.clear();
    final starting = controller.startPushToTalk(defaultAppConfig);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await controller.stopPushToTalk(defaultAppConfig);
    await starting;

    expect(runtime.lastHandle!.microphoneEnabled, isFalse);
    expect(
      runtime.lastHandle!.audioOperations,
      isNot(contains('microphone:on')),
    );
    expect(controller.state.liveKit.pttActive, isFalse);
    controller.dispose();
  });

  test('LiveKit connect failure never acquires an Edge bridge lease', () async {
    final calls = <String>[];
    final runtime = FakeLiveKitRuntime(connectFails: true);
    final controller = _controller(
      _operationMediaClient(calls: calls),
      liveKitRuntime: runtime,
    );

    await controller.startLiveKitPreview(defaultAppConfig, copy);

    expect(controller.state.liveKit.status, LiveKitSessionStatus.error);
    expect(calls, isNot(contains('/api/v1/media/bridge/start:POST')));
    expect(calls, isNot(contains('/api/v1/media/bridge/stop:POST')));
    controller.dispose();
  });

  test('three lease heartbeat failures close the live session', () async {
    final calls = <String>[];
    final controller = _controller(
      _operationMediaClient(calls: calls, bridgeRenewFails: true),
      liveKitRuntime: FakeLiveKitRuntime(visibleVideo: true),
      heartbeatInterval: const Duration(milliseconds: 5),
      heartbeatFailureLimit: 3,
    );

    await controller.startLiveKitPreview(defaultAppConfig, copy);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(controller.state.liveKit.status, LiveKitSessionStatus.error);
    expect(
      controller.state.liveKit.detail,
      contains('heartbeat failed 3 times'),
    );
    expect(
      calls
          .where((call) => call == '/api/v1/media/bridge/lease/renew:POST')
          .length,
      greaterThanOrEqualTo(3),
    );
    expect(calls, contains('/api/v1/media/bridge/stop:POST'));
    controller.dispose();
  });
}

Future<void> _waitForCall(List<String> calls, String expected) async {
  final deadline = DateTime.now().add(const Duration(seconds: 1));
  while (!calls.contains(expected) && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

MediaController _controller(
  MockClient client, {
  ReachyLiveKitRuntime? liveKitRuntime,
  Duration heartbeatInterval = const Duration(seconds: 15),
  int heartbeatFailureLimit = 3,
}) {
  return MediaController(
    httpClient: ReachyHttpClient(client: client),
    eventLog: EventLogController(),
    liveKitRuntime: liveKitRuntime ?? FakeLiveKitRuntime(),
    liveKitBridgeHeartbeatInterval: heartbeatInterval,
    liveKitBridgeHeartbeatFailureLimit: heartbeatFailureLimit,
  );
}

MockClient _operationMediaClient({
  List<String>? calls,
  List<http.Request>? requests,
  bool startFails = false,
  bool startOperationFails = false,
  bool stopFails = false,
  bool bridgeStartFails = false,
  bool bridgeRenewFails = false,
}) {
  var recordingStarted = false;
  var recordingStopped = false;
  return MockClient((request) async {
    calls?.add('${request.url.path}:${request.method}');
    requests?.add(request);
    final path = request.url.path;
    if (path.endsWith('/api/v1/media/status')) {
      return http.Response(
        _edgeMediaStatus(
          recordingState: recordingStopped
              ? 'complete'
              : recordingStarted
              ? 'recording'
              : 'idle',
          recordingRunning: recordingStarted && !recordingStopped,
          recordingPath: recordingStopped
              ? '/mnt/reachy-media/recordings/valid.mp4'
              : recordingStarted
              ? '/mnt/reachy-media/recordings/running.mp4'
              : '--',
          recordingSizeBytes: recordingStopped ? 8192 : 0,
        ),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/api/v1/livekit/token')) {
      return http.Response(
        _ok(
          '{"url":"ws://127.0.0.1:7880","token":"jwt","room":"reachy-test","identity":"flutter-test"}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/bridge/start')) {
      if (bridgeStartFails) {
        return http.Response(
          '{"ok":false,"error":{"code":"bridge_not_ready","message":"Bridge did not produce valid video"}}',
          502,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        _ok(
          '{"running":true,"ready":true,"decoder":"avdec_h264","contentState":"healthy","voice":{"robotAudioLive":true,"operatorAudioLive":true,"returnAudioReady":true,"rtcConnected":true,"operatorParticipantReady":true,"trackSid":"TR_operator_mic","gatewayParticipantSid":"PA_gateway","robotTrackSid":"TR_robot_audio","transport":"livekit_native_audio","fault":"","receivePath":"livekit_rtc_audio_stream"},"activeLeaseCount":1,"lease":{"id":"lease-1","expiresAt":1,"ttlSeconds":45}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/bridge/lease/renew')) {
      if (bridgeRenewFails) {
        return http.Response(
          '{"ok":false,"error":{"code":"lease_renew_failed","message":"Lease renew failed"}}',
          503,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        _ok(
          '{"running":true,"ready":true,"voice":{"robotAudioLive":true,"operatorAudioLive":true,"returnAudioReady":true,"rtcConnected":true,"operatorParticipantReady":true,"trackSid":"TR_operator_mic","gatewayParticipantSid":"PA_gateway","robotTrackSid":"TR_robot_audio","transport":"livekit_native_audio","fault":"","receivePath":"livekit_rtc_audio_stream"},"activeLeaseCount":1,"lease":{"id":"lease-1","expiresAt":2,"ttlSeconds":45}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/bridge/status')) {
      return http.Response(
        _ok(
          '{"running":true,"ready":true,"voice":{"diagnosticsActive":true,"robotAudioLive":false,"operatorAudioLive":true,"returnAudioReady":true,"rtcConnected":true,"operatorParticipantReady":true,"trackSid":"TR_operator_mic","gatewayParticipantSid":"PA_gateway","robotTrackSid":"","transport":"livekit_native_audio","fault":"","receivePath":"livekit_rtc_audio_stream"}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/bridge/stop')) {
      return http.Response(
        _ok('{"running":false,"released":true,"activeLeaseCount":0}'),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/voice/ptt/start')) {
      return http.Response(
        _ok(
          '{"state":"active","phase":"active","operationId":"ptt-1","generation":1,"owner":"flutter-test","gateOpen":true,"operatorGateOpen":true,"robotAudioSuppressed":true}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/voice/diagnostics/session/start')) {
      return http.Response(
        _ok(
          '{"state":"diagnostic_starting","diagnosticsActive":true,"operationId":"diag-1"}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/voice/diagnostics/session/stop')) {
      return http.Response(
        _ok('{"state":"idle","diagnosticsActive":false}'),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/voice/ptt/stop')) {
      return http.Response(
        _ok(
          '{"state":"idle","operationId":"ptt-1","generation":1,"operatorGateOpen":false,"robotAudioSuppressed":false,"daemonQueueCleared":true,"queueDepthMs":0}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/screenshots')) {
      return http.Response(
        _ok(
          '{"ok":true,"id":"capture-1","name":"capture.jpg","relativePath":"captures/capture.jpg","mediaType":"image/jpeg","capture":{"width":1280,"height":720}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/recordings/start')) {
      if (startFails) {
        return http.Response(
          '{"ok":false,"error":{"code":"media_no_video_buffer","message":"Daemon media graph has no video buffers"}}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (startOperationFails) {
        return http.Response(
          '{"ok":false,"error":{"code":"media_webrtc_dependency_missing","message":"Failed to create webrtcsrc element"}}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      recordingStarted = true;
      recordingStopped = false;
      return http.Response(
        _ok(
          '{"ok":true,"running":true,"path":"/mnt/reachy-media/recordings/running.mp4","durationMs":0,"sizeBytes":0,"mediaType":"video/mp4","videoCodec":"h264","audioCodec":"aac","hasAudio":true}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/recordings/stop')) {
      if (stopFails) {
        return http.Response(
          '{"ok":false,"error":{"code":"media_recording_empty_file","message":"Recording file is empty"}}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      recordingStarted = false;
      recordingStopped = true;
      return http.Response(
        _ok(
          '{"ok":true,"running":false,"path":"/mnt/reachy-media/recordings/valid.mp4","durationMs":5200,"sizeBytes":8192,"mediaType":"video/mp4","container":"mp4","videoCodec":"h264","audioCodec":"aac","hasAudio":true}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/library/status')) {
      return http.Response(
        _ok(
          '{"ok":true,"mediaRoot":{"path":"/mnt/reachy-media","ready":true},"errors":[]}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/library/files')) {
      return http.Response(
        _ok(
          '{"ok":true,"count":1,"items":[{"id":"recording-1","name":"valid.mp4","category":"recording","relativePath":"recordings/valid.mp4","sizeBytes":8192,"mimeType":"video/mp4"}]}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/library/files/recording-1/archive')) {
      return http.Response(
        _ok(
          '{"ok":true,"archived":true,"fileId":"recording-1","item":{"id":"recording-1","name":"valid.mp4","category":"recording","relativePath":"recordings/valid.mp4","sizeBytes":8192,"mimeType":"video/mp4","archived":true}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/library/files/recording-1') &&
        request.method == 'DELETE') {
      return http.Response(
        _ok(
          '{"ok":true,"deleted":true,"id":"recording-1","relativePath":"recordings/valid.mp4"}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v1/media/recordings/status')) {
      return http.Response(
        _ok(
          '{"ok":true,"running":true,"path":"/mnt/reachy-media/recordings/running.mp4","durationMs":1200,"sizeBytes":4096,"mediaType":"video/mp4","videoCodec":"h264","audioCodec":"aac","hasAudio":true,"audioRequired":true,"audioReady":true,"audioEncoder":"voaacenc"}',
        ),
        200,
      );
    }
    return http.Response('{"ok":false}', 404);
  });
}

String _ok(String data) {
  return '{"ok":true,"data":$data,"meta":{"ts":1,"module":"media","source":"control-agent","version":"test"}}';
}

String _edgeMediaStatus({
  String videoState = 'idle',
  String recordingState = 'idle',
  bool recordingRunning = false,
  String recordingPath = '--',
  int recordingSizeBytes = 0,
}) {
  final videoRunning = videoState == 'live' || videoState == 'starting';
  return _ok(
    jsonEncode({
      'revision': 1,
      'observedAt': '2026-07-11T00:00:00Z',
      'overall': 'ready',
      'capture': {'captureEnabled': true},
      'video': {
        'state': videoState,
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
        'sizeBytes': recordingSizeBytes,
        'durationMs': recordingStoppedDuration(recordingState),
        'mediaType': 'video/mp4',
        'videoCodec': 'h264',
        'audioCodec': 'aac',
        'hasAudio': true,
      },
      'bluetooth': {'state': 'connected', 'running': false},
      'capabilities': {
        'canStartLive': {'allowed': !videoRunning, 'reasonCode': ''},
        'canStopLive': {'allowed': videoRunning, 'reasonCode': ''},
        'canScreenshot': {
          'allowed': videoState == 'live',
          'reasonCode': videoState == 'live' ? '' : 'validated_video_required',
        },
        'canStartRecording': {
          'allowed': videoState == 'live' && !recordingRunning,
          'reasonCode': videoState == 'live' ? '' : 'validated_video_required',
        },
        'canStopRecording': {
          'allowed': recordingRunning,
          'reasonCode': recordingRunning ? '' : 'recording_not_running',
        },
        'canStartBluetooth': {'allowed': true, 'reasonCode': ''},
        'canStopBluetooth': {
          'allowed': false,
          'reasonCode': 'bluetooth_not_running',
        },
      },
      'errors': <Object?>[],
    }),
  );
}

int recordingStoppedDuration(String state) => state == 'complete' ? 5200 : 0;
