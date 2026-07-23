import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/nas/nas_controller.dart';
import 'package:reachy_mini_flutter/src/features/nas/nas_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';

void main() {
  test(
    'refresh records export authorization blocker from Agent status',
    () async {
      final events = EventLogController();
      final controller = NasController(
        httpClient: ReachyHttpClient(client: _nasClient()),
        eventLog: events,
      );

      await controller.refresh(defaultAppConfig);

      expect(controller.state.status, isNotNull);
      expect(
        controller.state.status!.primaryError!.code,
        'nas_export_not_authorized',
      );
      expect(
        events.entries.any(
          (entry) => entry.message.contains('nas_export_not_authorized'),
        ),
        isTrue,
      );
    },
  );

  test('mount hard error is surfaced and logged', () async {
    final events = EventLogController();
    final controller = NasController(
      httpClient: ReachyHttpClient(client: _nasClient(mountFails: true)),
      eventLog: events,
    );

    await controller.mount(defaultAppConfig);

    expect(controller.state.errorMessage, 'nas_export_not_authorized');
    expect(events.entries.last.level, EventLogLevel.error);
    expect(events.entries.last.message, contains('NAS mount failed'));
  });

  test('mount polls accepted operation and updates mounted status', () async {
    final events = EventLogController();
    final calls = <String>[];
    final controller = NasController(
      httpClient: ReachyHttpClient(
        client: _nasClient(calls: calls, mountOperation: true),
      ),
      eventLog: events,
    );

    await controller.mount(defaultAppConfig);

    expect(controller.state.busy, isFalse);
    expect(controller.state.status?.mounted, isTrue);
    expect(
      calls,
      contains('/api/v1/robot/agent/api/v2/nas/mount:POST'),
    );
    expect(
      calls,
      contains('/api/v1/robot/agent/api/v2/operations/op-mount:GET'),
    );
  });

  test('read write test operation failure surfaces final error', () async {
    final events = EventLogController();
    final controller = NasController(
      httpClient: ReachyHttpClient(
        client: _nasClient(testOperationFails: true),
      ),
      eventLog: events,
    );

    await controller.readWriteTest(defaultAppConfig);

    expect(controller.state.testResult, isNull);
    expect(controller.state.errorMessage, contains('nas_not_mounted'));
    expect(events.entries.first.level, EventLogLevel.error);
    expect(events.entries.first.message, contains('nas_not_mounted'));
  });

  test(
    'discover with form config saves first and keeps mounted state',
    () async {
      final events = EventLogController();
      final calls = <String>[];
      final controller = NasController(
        httpClient: ReachyHttpClient(client: _nasClient(calls: calls)),
        eventLog: events,
      );

      await controller.discoverWithConfig(
        defaultAppConfig,
        const NasConfig(
          enabled: true,
          protocol: 'nfs',
          host: 'nas.local',
          exportPath: '/exports/reachy',
          mountPoint: '/mnt/reachy-media',
          label: 'Studio NAS',
        ),
      );

      expect(calls, [
        '/api/v1/robot/agent/api/v2/nas/config:PUT',
        '/api/v1/robot/agent/api/v2/nas/discover:POST',
      ]);
      expect(controller.state.status?.mounted, isTrue);
      expect(controller.state.status?.config.host, 'nas.local');
    },
  );

  test('unmount clears stale read write test state but keeps config', () async {
    final events = EventLogController();
    final controller = NasController(
      httpClient: ReachyHttpClient(client: _nasClient(mounted: true)),
      eventLog: events,
    );

    await controller.refresh(defaultAppConfig);
    await controller.readWriteTest(defaultAppConfig);
    expect(
      controller.state.hasValidTestFor(controller.state.status!.config, true),
      isTrue,
    );

    await controller.unmount(defaultAppConfig);

    expect(controller.state.status?.mounted, isFalse);
    expect(controller.state.testResult, isNull);
    expect(controller.state.status?.config.host, '192.168.1.105');
  });
}

MockClient _nasClient({
  bool mountFails = false,
  bool mountOperation = false,
  bool mounted = false,
  bool testOperationFails = false,
  List<String>? calls,
}) {
  return MockClient((request) async {
    calls?.add('${request.url.path}:${request.method}');
    final upstreamPath = request.url.path.replaceFirst(
      '/api/v1/robot/agent',
      '',
    );
    if (upstreamPath == '/api/v2/nas/config') {
      if (request.method == 'PUT') {
        return http.Response(
          _ok(
            '{"enabled":true,"protocol":"nfs","host":"nas.local","exportPath":"/exports/reachy","mountPoint":"/mnt/reachy-media","label":"Studio NAS"}',
          ),
          200,
        );
      }
      return http.Response(_ok(_config()), 200);
    }
    if (upstreamPath == '/api/v2/nas/status') {
      return http.Response(
        _ok(mounted ? _mountedStatus() : _blockedStatus()),
        200,
      );
    }
    if (upstreamPath == '/api/v2/nas/discover') {
      return http.Response(
        _ok(
          _mountedStatus(
            host: 'nas.local',
            exportPath: '/exports/reachy',
            label: 'Studio NAS',
          ),
        ),
        200,
      );
    }
    if (upstreamPath == '/api/v2/nas/test') {
      if (testOperationFails) {
        return http.Response(
          _ok(
            '{"operationId":"op-test","module":"nas","kind":"nas.read_write_test","resourceKey":"mount:/mnt/reachy-media","status":"queued","pollUrl":"/api/v2/operations/op-test","accepted":true}',
          ),
          200,
        );
      }
      return http.Response(
        _ok(
          '{"ok":true,"path":"/mnt/reachy-media","bytesWritten":32,"elapsedMs":1}',
        ),
        200,
      );
    }
    if (upstreamPath == '/api/v2/nas/unmount') {
      return http.Response(_ok(_mountedStatus(mounted: false)), 200);
    }
    if (upstreamPath == '/api/v2/nas/mount' && mountFails) {
      return http.Response(
        '{"ok":false,"error":{"code":"nas_export_not_authorized","message":"blocked"},"meta":{"ts":1,"module":"nas","source":"control-agent","version":"test"}}',
        200,
      );
    }
    if (upstreamPath == '/api/v2/nas/mount' && mountOperation) {
      return http.Response(
        _ok(
          '{"operationId":"op-mount","module":"nas","kind":"nas.mount","resourceKey":"mount:/mnt/reachy-media","status":"queued","pollUrl":"/api/v2/operations/op-mount","accepted":true}',
        ),
        200,
      );
    }
    if (upstreamPath == '/api/v2/operations/op-mount') {
      return http.Response(
        _ok(
          '{"operationId":"op-mount","module":"nas","kind":"nas.mount","resourceKey":"mount:/mnt/reachy-media","status":"succeeded","result":${_mountedStatus()}}',
        ),
        200,
      );
    }
    if (upstreamPath == '/api/v2/operations/op-test') {
      return http.Response(
        _ok(
          '{"operationId":"op-test","module":"nas","kind":"nas.read_write_test","resourceKey":"mount:/mnt/reachy-media","status":"failed","error":{"code":"nas_not_mounted","message":"NAS is not mounted"}}',
        ),
        200,
      );
    }
    return http.Response(_ok(_blockedStatus()), 200);
  });
}

String _ok(String data) {
  return '{"ok":true,"data":$data,"meta":{"ts":1,"module":"nas","source":"control-agent","version":"test"}}';
}

String _config() {
  return '{"enabled":true,"protocol":"nfs","host":"192.168.1.105","exportPath":"/volume3/reachy-media","mountPoint":"/mnt/reachy-media","label":"Lab NAS"}';
}

String _blockedStatus() {
  return '{"ok":false,"enabled":true,"config":${_config()},"mounted":false,"errors":[{"code":"nas_export_not_authorized","message":"Export /volume3/reachy-media is not authorized","detail":{"robotIp":"192.168.1.108","suggested":["192.168.1.108","192.168.1.0/24"]}}],"network":{"exports":{"robotIp":"192.168.1.108"}}}';
}

String _mountedStatus({
  bool mounted = true,
  String host = '192.168.1.105',
  String exportPath = '/volume3/reachy-media',
  String label = 'Lab NAS',
}) {
  return '{"ok":$mounted,"enabled":true,"config":{"enabled":true,"protocol":"nfs","host":"$host","exportPath":"$exportPath","mountPoint":"/mnt/reachy-media","label":"$label"},"mounted":$mounted,"readable":$mounted,"writable":$mounted,"errors":[],"filesystem":{"capacity":{"totalBytes":1024,"freeBytes":512,"percent":50.0}}}';
}
