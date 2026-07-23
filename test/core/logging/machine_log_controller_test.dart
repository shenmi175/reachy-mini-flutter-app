import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/core/logging/machine_log_controller.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';

void main() {
  test(
    'machine log controller maps backend entries into event log entries',
    () async {
      final controller = MachineLogController(
        httpClient: ReachyHttpClient(
          client: MockClient((request) async {
            expect(
              request.url.path,
              '/api/v1/robot/agent/api/v2/logs/recent',
            );
            return http.Response(
              '''
{
  "ok": true,
  "data": {
    "entries": [
      {
        "id": "1",
        "timestamp": 1782746400000,
        "domain": "machine",
        "source": "control-agent",
        "level": "info",
        "category": "command",
        "message": "Command completed: daemon.restart",
        "requestId": "req-1",
        "commandId": "daemon.restart",
        "details": {"service": "reachy-mini-daemon.service"}
      }
    ],
    "nextSinceId": "1",
    "degraded": false,
    "errors": []
  }
}
''',
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );

      await controller.refresh(config: defaultAppConfig);

      expect(controller.entries, hasLength(1));
      final entry = controller.entries.single;
      expect(entry.domain, EventLogDomain.machine);
      expect(entry.source, 'control-agent');
      expect(entry.category, 'command');
      expect(entry.commandId, 'daemon.restart');
      expect(entry.requestId, 'req-1');
      controller.dispose();
    },
  );

  test('machine log controller reports the same source error only once', () async {
    final controller = MachineLogController(
      httpClient: ReachyHttpClient(
        client: MockClient((request) async {
          return http.Response(
            '''
{
  "ok": true,
  "data": {
    "entries": [],
    "nextSinceId": null,
    "degraded": true,
    "errors": [{"code": "journal_read_failed", "message": "denied"}]
  }
}
''',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
    );

    await controller.refresh(config: defaultAppConfig);
    await controller.refresh(config: defaultAppConfig);

    expect(
      controller.entries
          .where((entry) => entry.message == 'Machine log source degraded'),
      hasLength(1),
    );
    controller.dispose();
  });

  test('machine log controller does not notify for an unchanged empty poll', () async {
    final controller = MachineLogController(
      httpClient: ReachyHttpClient(
        client: MockClient(
          (_) async => http.Response(
            '''
{
  "ok": true,
  "data": {"entries": [], "nextSinceId": null, "errors": []}
}
''',
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      ),
    );
    var notifications = 0;
    controller.addListener(() => notifications += 1);

    await controller.refresh(config: defaultAppConfig);
    await controller.refresh(config: defaultAppConfig);

    expect(notifications, 0);
    controller.dispose();
  });
}
