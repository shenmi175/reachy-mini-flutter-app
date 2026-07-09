import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/media/media_controller.dart';
import 'package:reachy_mini_flutter/src/features/media/media_models.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_client.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/fake_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/websocket/app_websocket_transport.dart';

void main() {
  final copy = copyForLanguage(AppLanguage.en).media;

  test('capture polls operation and refreshes media library', () async {
    final calls = <String>[];
    final controller = _controller(_operationMediaClient(calls: calls));

    await controller.captureStill(defaultAppConfig, copy);

    expect(controller.state.capturing, isFalse);
    expect(controller.state.errorMessage, isNull);
    expect(controller.state.cameraCapture, isNotNull);
    expect(controller.state.libraryStatus, isNotNull);
    expect(controller.state.libraryFiles, isNotNull);
    expect(calls, contains('/api/v2/media/camera/captures:POST'));
    expect(calls, contains('/api/v2/operations/op-capture:GET'));
    expect(calls, contains('/api/v2/media/library/status:GET'));
    expect(calls, contains('/api/v2/media/library/files:GET'));
  });

  test(
    'start recording polls operation and refreshes recording status',
    () async {
      final calls = <String>[];
      final controller = _controller(_operationMediaClient(calls: calls));

      await controller.startRecording(defaultAppConfig, copy);

      final recording = normalizeRecordingStatus(
        controller.state.recordingStatus,
      );
      expect(recording.running, isTrue);
      expect(recording.path, contains('running.mp4'));
      expect(calls, contains('/api/v2/media/recordings/start:POST'));
      expect(calls, contains('/api/v2/operations/op-start:GET'));
      expect(calls, contains('/api/v2/media/recordings/status:GET'));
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
      expect(calls, contains('/api/v2/media/recordings/start:POST'));
      expect(calls, isNot(contains('/api/v2/operations/op-start:GET')));
      expect(calls, isNot(contains('/api/v2/media/recordings/status:GET')));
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
    expect(calls, contains('/api/v2/media/recordings/start:POST'));
    expect(calls, contains('/api/v2/operations/op-start:GET'));
    expect(calls, isNot(contains('/api/v2/media/recordings/status:GET')));
  });

  test('stop recording operation failure is not treated as success', () async {
    final calls = <String>[];
    final controller = _controller(
      _operationMediaClient(calls: calls, stopFails: true),
    );

    await controller.stopRecording(defaultAppConfig, copy);

    expect(controller.state.recordingBusy, isFalse);
    expect(
      controller.state.errorMessage,
      contains('media_recording_empty_file'),
    );
    expect(calls, contains('/api/v2/media/recordings/stop:POST'));
    expect(calls, contains('/api/v2/operations/op-stop:GET'));
    expect(calls, contains('/api/v2/media/library/status:GET'));
    expect(calls, contains('/api/v2/media/library/files:GET'));
    expect(calls, contains('/api/v2/media/recordings/status:GET'));
  });

  test('stop recording operation success refreshes library files', () async {
    final calls = <String>[];
    final controller = _controller(_operationMediaClient(calls: calls));

    await controller.stopRecording(defaultAppConfig, copy);

    final recording = normalizeRecordingStatus(
      controller.state.recordingStatus,
    );
    expect(controller.state.errorMessage, isNull);
    expect(recording.path, contains('valid.mp4'));
    expect(calls, contains('/api/v2/media/recordings/stop:POST'));
    expect(calls, contains('/api/v2/operations/op-stop:GET'));
    expect(calls, contains('/api/v2/media/library/files:GET'));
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
        contains('/api/v2/media/library/files/recording-1/archive:POST'),
      );
      expect(calls, contains('/api/v2/media/library/status:GET'));
      expect(calls, contains('/api/v2/media/library/files:GET'));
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
      expect(calls, contains('/api/v2/media/library/files/recording-1:DELETE'));
      expect(calls, contains('/api/v2/media/library/status:GET'));
      expect(calls, contains('/api/v2/media/library/files:GET'));
    },
  );
}

MediaController _controller(MockClient client) {
  return MediaController(
    httpClient: ReachyHttpClient(client: client),
    commandClient: _FakeCommandClient(),
    eventLog: EventLogController(),
    webRtcRuntime: FakeWebRtcRuntime(),
    webSocketTransport: _FakeWebSocketTransport(),
  );
}

MockClient _operationMediaClient({
  List<String>? calls,
  bool startFails = false,
  bool startOperationFails = false,
  bool stopFails = false,
}) {
  return MockClient((request) async {
    calls?.add('${request.url.path}:${request.method}');
    final path = request.url.path;
    if (path.endsWith('/api/v2/media/camera/captures')) {
      return http.Response(_ok(_accepted('op-capture', 'media.capture')), 200);
    }
    if (path.endsWith('/api/v2/media/recordings/start')) {
      if (startFails) {
        return http.Response(
          '{"ok":false,"error":{"code":"media_no_video_buffer","message":"Daemon media graph has no video buffers"}}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        _ok(_accepted('op-start', 'media.recording.start')),
        200,
      );
    }
    if (path.endsWith('/api/v2/media/recordings/stop')) {
      return http.Response(
        _ok(_accepted('op-stop', 'media.recording.stop')),
        200,
      );
    }
    if (path.endsWith('/api/v2/operations/op-capture')) {
      return http.Response(
        _ok(
          '{"operationId":"op-capture","module":"media","kind":"media.capture","resourceKey":"media-root:/mnt/reachy-media","status":"succeeded","result":{"ok":true,"id":"capture-1","name":"capture.jpg","relativePath":"captures/capture.jpg","mediaType":"image/jpeg","capture":{"width":1280,"height":720}}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v2/operations/op-start')) {
      if (startOperationFails) {
        return http.Response(
          _ok(
            '{"operationId":"op-start","module":"media","kind":"media.recording.start","resourceKey":"recording:http://127.0.0.1:8000","status":"failed","error":{"code":"media_webrtc_dependency_missing","message":"Failed to create webrtcsrc element"}}',
          ),
          200,
        );
      }
      return http.Response(
        _ok(
          '{"operationId":"op-start","module":"media","kind":"media.recording.start","resourceKey":"recording:http://127.0.0.1:8000","status":"succeeded","result":{"ok":true,"running":true,"outputPath":"/mnt/reachy-media/recordings/running.mp4"}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v2/operations/op-stop') && stopFails) {
      return http.Response(
        _ok(
          '{"operationId":"op-stop","module":"media","kind":"media.recording.stop","resourceKey":"recording:http://127.0.0.1:8000","status":"failed","error":{"code":"media_recording_empty_file","message":"Recording file is empty"}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v2/operations/op-stop')) {
      return http.Response(
        _ok(
          '{"operationId":"op-stop","module":"media","kind":"media.recording.stop","resourceKey":"recording:http://127.0.0.1:8000","status":"succeeded","result":{"ok":true,"running":false,"path":"/mnt/reachy-media/recordings/valid.mp4","durationMs":5200,"sizeBytes":8192,"mediaType":"video/mp4","container":"mp4","videoCodec":"h264","audioCodec":"aac","hasAudio":true}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v2/media/library/status')) {
      return http.Response(
        _ok(
          '{"ok":true,"mediaRoot":{"path":"/mnt/reachy-media","ready":true},"errors":[]}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v2/media/library/files')) {
      return http.Response(
        _ok(
          '{"ok":true,"count":1,"items":[{"id":"recording-1","name":"valid.mp4","category":"recording","relativePath":"recordings/valid.mp4","sizeBytes":8192,"mimeType":"video/mp4"}]}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v2/media/library/files/recording-1/archive')) {
      return http.Response(
        _ok(
          '{"ok":true,"archived":true,"fileId":"recording-1","item":{"id":"recording-1","name":"valid.mp4","category":"recording","relativePath":"recordings/valid.mp4","sizeBytes":8192,"mimeType":"video/mp4","archived":true}}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v2/media/library/files/recording-1') &&
        request.method == 'DELETE') {
      return http.Response(
        _ok(
          '{"ok":true,"deleted":true,"id":"recording-1","relativePath":"recordings/valid.mp4"}',
        ),
        200,
      );
    }
    if (path.endsWith('/api/v2/media/recordings/status')) {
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

String _accepted(String operationId, String kind) {
  return '{"operationId":"$operationId","module":"media","kind":"$kind","resourceKey":"media-root:/mnt/reachy-media","status":"queued","pollUrl":"/api/v2/operations/$operationId","accepted":true}';
}

String _ok(String data) {
  return '{"ok":true,"data":$data,"meta":{"ts":1,"module":"media","source":"control-agent","version":"test"}}';
}

class _FakeCommandClient implements ReachyCommandClient {
  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) async {
    return ReachyCommandResult(
      ok: true,
      commandId: command.id,
      timestamp: DateTime(2026, 7, 4, 10),
      latencyMs: 1,
      data: const {'ok': true},
    );
  }
}

class _FakeWebSocketTransport implements AppWebSocketTransport {
  @override
  Future<AppWebSocketConnection> connect(Uri uri) async {
    return _FakeWebSocketConnection();
  }
}

class _FakeWebSocketConnection implements AppWebSocketConnection {
  final _messages = StreamController<String>.broadcast();

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> send(String text) async {}

  @override
  Future<void> close([int? code, String? reason]) async {
    await _messages.close();
  }
}
