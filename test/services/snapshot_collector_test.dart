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
          expect(
            request.url.toString(),
            'http://192.168.1.108:8044/api/v2/snapshot',
          );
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
    'failed agent snapshot maps agent health and snapshot to offline result',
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
}
