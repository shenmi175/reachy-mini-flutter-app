import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/snapshot_collector.dart';

void main() {
  test(
    'collects agent snapshot through the Control Agent snapshot endpoint',
    () async {
      final httpClient = ReachyHttpClient(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/api/v2/health')) {
            return http.Response(
              jsonEncode({
                'ok': true,
                'data': {'version': '0.1.0'},
              }),
              200,
            );
          }
          expect(request.url.path, '/api/v2/snapshot');
          return http.Response(
            jsonEncode({
              'agent': {'ok': true, 'version': '0.1.0'},
              'robot': {'state': 'running', 'ready': true},
              'media': {'ready': true},
            }),
            200,
          );
        }),
      );
      final collector = HttpSnapshotCollector(httpClient);

      final snapshot = await collector.collect(
        defaultAppConfig,
        PollBucket.agent,
      );

      expect(snapshot.result('agent.health')?.ok, isTrue);
      expect(snapshot.result('agent.snapshot')?.ok, isTrue);
      expect(snapshot.result('daemon.status')?.ok, isTrue);
      expect(snapshot.result('daemon.media')?.ok, isTrue);
    },
  );

  test(
    'failed agent health maps health and snapshot to offline result',
    () async {
      final httpClient = ReachyHttpClient(
        client: MockClient((request) async => http.Response('offline', 503)),
      );
      final collector = HttpSnapshotCollector(httpClient);

      final snapshot = await collector.collect(
        defaultAppConfig,
        PollBucket.agent,
      );

      expect(snapshot.result('agent.health')?.ok, isFalse);
      expect(snapshot.result('agent.snapshot')?.ok, isFalse);
      expect(snapshot.result('agent.health')?.status, 503);
    },
  );

  test(
    'successful health keeps Agent online when snapshot request fails',
    () async {
      final httpClient = ReachyHttpClient(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/api/v2/health')) {
            return http.Response(
              '{"ok":true,"data":{"version":"0.1.0"}}',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('snapshot timeout', 503);
        }),
      );
      final collector = HttpSnapshotCollector(httpClient);

      final snapshot = await collector.collect(
        defaultAppConfig,
        PollBucket.agent,
      );

      expect(snapshot.result('agent.health')?.ok, isTrue);
      expect(snapshot.result('agent.health')?.data, {'version': '0.1.0'});
      expect(snapshot.result('agent.snapshot')?.ok, isFalse);
      expect(snapshot.result('agent.snapshot')?.status, 503);
    },
  );

  test(
    'inventory collection probes read-only endpoints without invoking controls',
    () async {
      final requested = <String>[];
      final httpClient = ReachyHttpClient(
        client: MockClient((request) async {
          requested.add('${request.method} ${request.url.path}');
          return http.Response(
            jsonEncode({
              'ok': true,
              'path': request.url.path,
              'method': request.method,
            }),
            200,
          );
        }),
      );
      final collector = HttpSnapshotCollector(httpClient);

      final snapshot = await collector.collect(
        defaultAppConfig,
        PollBucket.inventory,
      );

      expect(snapshot.result('agent.modules')?.ok, isTrue);
      expect(snapshot.result('agent.cameras')?.ok, isTrue);
      expect(snapshot.result('agent.media_stream_quality')?.ok, isTrue);
      expect(snapshot.result('agent.media_camera_capture'), isNull);
      expect(snapshot.result('agent.media_recordings_start'), isNull);
      expect(requested, contains('GET /api/v2/modules'));
      expect(requested, contains('GET /api/v2/cameras'));
      expect(requested, contains('GET /api/v2/media/stream-quality'));
      expect(requested, isNot(contains('POST /api/v2/media/camera/captures')));
      expect(requested.every((entry) => entry.startsWith('GET ')), isTrue);
    },
  );
}
