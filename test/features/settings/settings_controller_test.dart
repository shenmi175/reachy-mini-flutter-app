import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/settings/settings_controller.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';

void main() {
  test('test sound posts only to the Edge coordination endpoint', () async {
    final requests = <http.Request>[];
    final controller = SettingsController(
      httpClient: ReachyHttpClient(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {'message': 'Test sound played'},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
      eventLog: EventLogController(),
    );

    final ok = await controller.playTestSound(defaultAppConfig);

    expect(ok, isTrue);
    expect(requests, hasLength(1));
    expect(requests.single.method, 'POST');
    expect(requests.single.url.origin, 'http://127.0.0.1:8050');
    expect(requests.single.url.path, '/api/v1/audio/test-sound');
    expect(controller.testSound.status, SettingsActionStatus.success);
  });

  test('test sound exposes the standard Edge error message', () async {
    final controller = SettingsController(
      httpClient: ReachyHttpClient(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'ok': false,
              'error': {
                'code': 'edge_audio_test_busy',
                'message': 'Robot audio device is currently busy',
              },
            }),
            409,
            headers: {'content-type': 'application/json'},
          ),
        ),
      ),
      eventLog: EventLogController(),
    );

    final ok = await controller.playTestSound(defaultAppConfig);

    expect(ok, isFalse);
    expect(controller.testSound.status, SettingsActionStatus.failed);
    expect(controller.testSound.error, 'Robot audio device is currently busy');
  });

  test('robot discovery exposes candidates and selected route', () async {
    final requests = <http.Request>[];
    final controller = SettingsController(
      httpClient: ReachyHttpClient(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'state': 'selection_required',
                'localIpv4': '192.168.1.104',
                'candidates': [
                  {
                    'hardwareId': 'robot-a',
                    'name': 'Reachy A',
                    'ipv4': '192.168.1.108',
                    'reachable': true,
                    'selected': false,
                  },
                ],
              },
            }),
            200,
          );
        }),
      ),
      eventLog: EventLogController(),
    );

    final ok = await controller.discoverRobots(defaultAppConfig);

    expect(ok, isTrue);
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/api/v1/robots/discover');
    expect(controller.robots.state, 'selection_required');
    expect(controller.robots.localIpv4, '192.168.1.104');
    expect(controller.robots.candidates.single.hardwareId, 'robot-a');
  });

  test('robot selection sends hardware_id only', () async {
    late http.Request captured;
    final controller = SettingsController(
      httpClient: ReachyHttpClient(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'state': 'ready',
                'selectedHardwareId': 'robot-a',
                'candidates': const [],
              },
            }),
            200,
          );
        }),
      ),
      eventLog: EventLogController(),
    );

    expect(await controller.selectRobot(defaultAppConfig, 'robot-a'), isTrue);

    expect(captured.method, 'PUT');
    expect(captured.url.path, '/api/v1/robots/selection');
    expect(jsonDecode(captured.body), {'hardwareId': 'robot-a'});
    expect(controller.robots.selectedHardwareId, 'robot-a');
  });

  test('connection refusal becomes a stable discovery error', () async {
    final controller = SettingsController(
      httpClient: ReachyHttpClient(
        client: MockClient(
          (_) async => throw const SocketException('connection refused'),
        ),
      ),
      eventLog: EventLogController(),
    );

    expect(await controller.discoverRobots(defaultAppConfig), isFalse);

    expect(controller.robots.errorCode, 'edge_unreachable');
    expect(
      controller.robots.error,
      'Computer backend connection is unavailable',
    );
    expect(controller.robots.error, isNot(contains('SocketException')));
    expect(controller.robots.debugDetail, contains('SocketException'));
  });

  test(
    'failed refresh keeps the last discovered robot as stale data',
    () async {
      var requestCount = 0;
      final controller = SettingsController(
        httpClient: ReachyHttpClient(
          client: MockClient((_) async {
            requestCount += 1;
            if (requestCount == 1) {
              return http.Response(
                jsonEncode({
                  'ok': true,
                  'data': {
                    'state': 'ready',
                    'selectedHardwareId': 'robot-a',
                    'localIpv4': '192.168.1.104',
                    'candidates': [
                      {
                        'hardwareId': 'robot-a',
                        'name': 'Reachy A',
                        'ipv4': '192.168.1.108',
                        'reachable': true,
                        'selected': true,
                      },
                    ],
                  },
                }),
                200,
              );
            }
            throw const SocketException('connection refused');
          }),
        ),
        eventLog: EventLogController(),
      );

      expect(await controller.discoverRobots(defaultAppConfig), isTrue);
      expect(await controller.discoverRobots(defaultAppConfig), isFalse);

      expect(controller.robots.errorCode, 'edge_unreachable');
      expect(controller.robots.candidates.single.hardwareId, 'robot-a');
      expect(controller.robots.selectedHardwareId, 'robot-a');
      expect(controller.robots.localIpv4, '192.168.1.104');
    },
  );
}
