import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/operations/agent_operation.dart';
import 'package:reachy_mini_flutter/src/services/operations/agent_operation_coordinator.dart';

void main() {
  test('does not parse synchronous Edge operationId as Agent task status', () {
    final status = AgentOperationStatus.fromEnvelope({
      'ok': true,
      'data': {
        'operationId': 'record-123',
        'state': 'recording',
        'firstSampleAt': '2026-07-15T10:00:00Z',
      },
    });

    expect(status, isNull);
  });

  test('returns old synchronous response without polling', () async {
    final calls = <String>[];
    final events = EventLogController();
    final coordinator = _coordinator(_client(calls: calls), events: events);
    final response = _apiResult({
      'ok': true,
      'data': {'ok': true, 'mounted': true},
    });

    final outcome = await coordinator.resolve(
      config: defaultAppConfig,
      initialResponse: response,
      timeout: const Duration(milliseconds: 20),
      label: 'NAS mount',
      tags: const ['nas'],
    );

    expect(outcome.fromOperation, isFalse);
    expect(outcome.response, same(response));
    expect(calls, isEmpty);
    expect(
      events.entries.any((entry) => entry.message == 'NAS mount succeeded'),
      isTrue,
    );
  });

  test('logs old synchronous hard failure without polling', () async {
    final calls = <String>[];
    final events = EventLogController();
    final coordinator = _coordinator(_client(calls: calls), events: events);
    final response = _apiResult({
      'ok': false,
      'error': {'code': 'media_no_video_buffer', 'message': 'no buffers'},
    });

    final outcome = await coordinator.resolve(
      config: defaultAppConfig,
      initialResponse: response,
      timeout: const Duration(milliseconds: 20),
      label: 'Media capture',
      tags: const ['media'],
    );

    expect(outcome.fromOperation, isFalse);
    expect(outcome.succeeded, isFalse);
    expect(calls, isEmpty);
    expect(
      events.entries.any(
        (entry) =>
            entry.message.startsWith('Media capture failed') &&
            entry.details['errorCode'] == 'media_no_video_buffer',
      ),
      isTrue,
    );
  });

  test('polls accepted operation to success and records history', () async {
    final events = EventLogController();
    final coordinator = _coordinator(
      _client(
        response:
            '{"ok":true,"data":{"operationId":"op-1","kind":"nas.mount","status":"succeeded","result":{"ok":true,"mounted":true}}}',
      ),
      events: events,
    );

    final outcome = await coordinator.resolve(
      config: defaultAppConfig,
      initialResponse: _accepted('op-1'),
      timeout: const Duration(milliseconds: 20),
      label: 'NAS mount',
      tags: const ['nas'],
    );

    expect(outcome.succeeded, isTrue);
    expect(outcome.resultData?['mounted'], isTrue);
    expect(coordinator.operation('op-1')?.status, 'succeeded');
    expect(
      events.entries.any((entry) => entry.message == 'NAS mount queued'),
      isTrue,
    );
    expect(
      events.entries.any((entry) => entry.message == 'NAS mount succeeded'),
      isTrue,
    );
  });

  test('normalizes operation failure', () async {
    final coordinator = _coordinator(
      _client(
        response:
            '{"ok":true,"data":{"operationId":"op-2","kind":"media.recording.start","status":"failed","error":{"code":"media_recording_no_video_buffer","message":"media_recording_no_video_buffer"}}}',
      ),
    );

    final outcome = await coordinator.resolve(
      config: defaultAppConfig,
      initialResponse: _accepted('op-2'),
      timeout: const Duration(milliseconds: 20),
      label: 'Media operation',
      tags: const ['media'],
    );

    expect(outcome.succeeded, isFalse);
    expect(outcome.response.ok, isFalse);
    expect(outcome.errorLabel, contains('media_recording_no_video_buffer'));
    expect(coordinator.operation('op-2')?.status, 'failed');
  });

  test('times out running operation', () async {
    final coordinator = _coordinator(
      _client(
        response:
            '{"ok":true,"data":{"operationId":"op-3","kind":"nas.mount","status":"running"}}',
      ),
    );

    final outcome = await coordinator.resolve(
      config: defaultAppConfig,
      initialResponse: _accepted('op-3'),
      timeout: const Duration(milliseconds: 3),
      label: 'NAS mount',
      tags: const ['nas'],
    );

    expect(outcome.succeeded, isFalse);
    expect(outcome.errorLabel, 'operation_timeout');
    expect(coordinator.operation('op-3')?.status, 'timeout');
  });

  test('joins duplicate operation polling', () async {
    final calls = <String>[];
    final coordinator = _coordinator(
      _client(
        calls: calls,
        delay: const Duration(milliseconds: 10),
        response:
            '{"ok":true,"data":{"operationId":"op-4","kind":"nas.mount","status":"succeeded","result":{"ok":true}}}',
      ),
    );
    final initial = _accepted('op-4');

    final outcomes = await Future.wait([
      coordinator.resolve(
        config: defaultAppConfig,
        initialResponse: initial,
        timeout: const Duration(milliseconds: 100),
        label: 'NAS mount',
        tags: const ['nas'],
      ),
      coordinator.resolve(
        config: defaultAppConfig,
        initialResponse: initial,
        timeout: const Duration(milliseconds: 100),
        label: 'NAS mount',
        tags: const ['nas'],
      ),
    ]);

    expect(outcomes.every((outcome) => outcome.succeeded), isTrue);
    expect(
      calls.where(
        (path) => path == '/api/v1/robot/agent/api/v2/operations/op-4',
      ),
      hasLength(1),
    );
  });
}

AgentOperationCoordinator _coordinator(
  MockClient client, {
  EventLogController? events,
}) {
  return AgentOperationCoordinator(
    httpClient: ReachyHttpClient(client: client),
    eventLog: events ?? EventLogController(),
    pollInterval: const Duration(milliseconds: 1),
  );
}

MockClient _client({
  List<String>? calls,
  String response =
      '{"ok":true,"data":{"operationId":"op","kind":"test","status":"succeeded","result":{"ok":true}}}',
  Duration delay = Duration.zero,
}) {
  return MockClient((request) async {
    calls?.add(request.url.path);
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    return http.Response(
      response,
      200,
      headers: {'content-type': 'application/json'},
    );
  });
}

ApiResult<Object?> _accepted(String operationId) {
  return _apiResult({
    'ok': true,
    'data': {
      'operationId': operationId,
      'kind': 'test.operation',
      'status': 'queued',
      'resourceKey': 'test:resource',
      'pollUrl': '/api/v2/operations/$operationId',
      'accepted': true,
    },
  });
}

ApiResult<Object?> _apiResult(Object? data) {
  return ApiResult<Object?>(
    ok: true,
    data: data,
    latencyMs: 1,
    timestamp: DateTime(2026, 7, 4, 12),
  );
}
