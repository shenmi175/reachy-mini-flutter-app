import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/services/endpoints/endpoint_catalog.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';

void main() {
  test('parseHttpBody handles JSON, text, and empty bodies', () {
    expect(parseHttpBody(''), isNull);
    expect(parseHttpBody('{"ok":true}'), {'ok': true});
    expect(parseHttpBody('plain text'), 'plain text');
  });

  test('requestEndpoint maps successful JSON responses', () async {
    final client = ReachyHttpClient(
      client: MockClient((request) async {
        expect(
          request.url.toString(),
          'http://127.0.0.1:8050/api/v1/robot/agent/api/v2/health',
        );
        return http.Response('{"ok":true}', 200);
      }),
    );

    final result = await client.requestEndpoint(
      defaultAppConfig,
      endpointById('agent.health'),
    );

    expect(result.ok, isTrue);
    expect(result.status, 200);
    expect(result.data, {'ok': true});
  });

  test('requestEndpoint maps non-2xx text responses', () async {
    final client = ReachyHttpClient(
      client: MockClient((request) async => http.Response('nope', 500)),
    );

    final result = await client.requestEndpoint(
      defaultAppConfig,
      endpointById('daemon.status'),
    );

    expect(result.ok, isFalse);
    expect(result.status, 500);
    expect(result.data, 'nope');
    expect(result.error, 'nope');
  });

  test(
    'requestEndpoint marks unsupported optional endpoints as ignored',
    () async {
      final spec = EndpointSpec(
        id: 'test.optional',
        source: EndpointSource.agent,
        method: HttpVerb.get,
        path: '/api/missing',
        label: 'Optional',
        group: 'Test',
        risk: EndpointRisk.read,
        poll: PollKind.inventory,
        optional: true,
        unsupportedStatuses: const [404],
      );
      final client = ReachyHttpClient(
        client: MockClient((request) async => http.Response('', 404)),
      );

      final result = await client.requestEndpoint(defaultAppConfig, spec);

      expect(result.ok, isFalse);
      expect(result.ignored, isTrue);
      expect(result.ignoredReason, 'optional endpoint unsupported');
    },
  );

  test('requestEndpoint maps timeouts without throwing', () async {
    final client = ReachyHttpClient(
      client: MockClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return http.Response('{}', 200);
      }),
      defaultTimeout: const Duration(milliseconds: 1),
    );

    final result = await client.requestEndpoint(
      defaultAppConfig,
      endpointById('agent.health'),
    );

    expect(result.ok, isFalse);
    expect(result.error, contains('timed out'));
  });

  test('connection gate rejects without issuing an HTTP request', () async {
    var requests = 0;
    final client = ReachyHttpClient(
      requestAllowed: (_) => false,
      client: MockClient((request) async {
        requests += 1;
        return http.Response('{}', 200);
      }),
    );

    final result = await client.requestEndpoint(
      defaultAppConfig,
      endpointById('agent.health'),
    );

    expect(result.ok, isFalse);
    expect(result.error, 'connection_manual_retry_required');
    expect(requests, 0);
  });
}
