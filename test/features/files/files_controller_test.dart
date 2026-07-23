import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/files/files_controller.dart';
import 'package:reachy_mini_flutter/src/features/media/media_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';

void main() {
  test('files controller owns library refresh and delete', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.url.path}:${request.method}');
      if (request.url.path.endsWith('/api/v1/media/library/status')) {
        return http.Response(
          '{"ok":true,"data":{"ok":true,"mediaRoot":{"path":"C:/ProgramData/ReachyMini/media","ready":true},"errors":[]}}',
          200,
        );
      }
      if (request.url.path.endsWith('/api/v1/media/library/files')) {
        return http.Response(
          '{"ok":true,"data":{"ok":true,"items":[{"id":"capture-1","name":"capture.jpg","category":"capture","relativePath":"captures/capture.jpg","sizeBytes":1024,"mediaType":"image/jpeg","archived":false}]}}',
          200,
        );
      }
      if (request.url.path.endsWith('/api/v1/media/library/files/capture-1')) {
        return http.Response('{"ok":true,"data":{"ok":true}}', 200);
      }
      return http.Response('{"ok":false}', 404);
    });
    final controller = FilesController(
      httpClient: ReachyHttpClient(client: client),
      eventLog: EventLogController(),
    );

    await controller.refresh(defaultAppConfig);
    final files = normalizeMediaLibraryItems(controller.state.files);
    expect(files.single.name, 'capture.jpg');
    await controller.delete(defaultAppConfig, files.single);

    expect(
      calls,
      contains('/api/v1/media/library/files/capture-1:DELETE'),
    );
    expect(
      calls.where((call) => call == '/api/v1/media/library/files:GET').length,
      2,
    );
    controller.dispose();
  });
}
