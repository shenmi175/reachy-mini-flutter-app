import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_client.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';

void main() {
  test('posts commands to the Control Agent command endpoint', () async {
    final httpClient = ReachyHttpClient(
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          'http://192.168.1.108:8044/api/v2/commands',
        );
        expect(jsonDecode(request.body), {
          'id': 'safety.stop_all',
          'params': <String, Object?>{},
        });
        return http.Response(
          jsonEncode({
            'ok': true,
            'data': {'commandId': 'safety.stop_all', 'message': 'ok'},
          }),
          200,
        );
      }),
    );
    final client = HttpReachyCommandClient(httpClient);

    final result = await client.execute(
      defaultAppConfig,
      buildStopAllCommand(),
    );

    expect(result.ok, isTrue);
    expect(result.commandId, 'safety.stop_all');
  });

  test('maps command timeouts into failed command results', () async {
    final httpClient = ReachyHttpClient(
      client: MockClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return http.Response('{}', 200);
      }),
    );
    final client = HttpReachyCommandClient(
      httpClient,
      timeout: const Duration(milliseconds: 1),
    );

    final result = await client.execute(
      defaultAppConfig,
      buildStopAllCommand(),
    );

    expect(result.ok, isFalse);
    expect(result.error, contains('timed out'));
  });
}
