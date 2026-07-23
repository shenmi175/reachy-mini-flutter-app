import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/nas/nas_controller.dart';
import 'package:reachy_mini_flutter/src/features/nas/nas_page.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/shared/theme/console_theme.dart';

void main() {
  testWidgets(
    'NAS page renders wizard, controls, and export authorization error',
    (tester) async {
      final events = EventLogController();
      final controller = NasController(
        httpClient: ReachyHttpClient(client: _nasClient()),
        eventLog: events,
      );
      await controller.refresh(defaultAppConfig);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildConsoleTheme(Brightness.light),
          darkTheme: buildConsoleTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              child: NasPage(
                config: defaultAppConfig,
                controller: controller,
                copy: copyForLanguage(AppLanguage.en),
                events: events.entries,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('NAS setup'), findsOneWidget);
      expect(find.text('Discovery'), findsOneWidget);
      expect(find.text('Connection'), findsWidgets);
      expect(find.text('Permission'), findsOneWidget);
      expect(find.text('Storage'), findsOneWidget);
      expect(find.text('Test'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('NAS connection'), findsOneWidget);
      expect(find.text('Mount NAS'), findsOneWidget);
      expect(find.text('Read/write test'), findsOneWidget);
      expect(find.text('nas_export_not_authorized'), findsWidgets);
      expect(find.textContaining('192.168.1.108'), findsWidgets);
    },
  );

  testWidgets('empty NAS config does not show hardcoded defaults', (
    tester,
  ) async {
    final events = EventLogController();
    final controller = NasController(
      httpClient: ReachyHttpClient(client: _nasClient(empty: true)),
      eventLog: events,
    );
    await controller.refresh(defaultAppConfig);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildConsoleTheme(Brightness.light),
        darkTheme: buildConsoleTheme(Brightness.dark),
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: NasPage(
              config: defaultAppConfig,
              controller: controller,
              copy: copyForLanguage(AppLanguage.en),
              events: events.entries,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('NAS config required'), findsOneWidget);
    expect(find.text('NAS storage'), findsWidgets);
    expect(find.textContaining('192.168.1.105'), findsNothing);
    expect(find.textContaining('/volume3/reachy-media'), findsNothing);
    expect(find.textContaining('Reachy NAS'), findsNothing);
  });

  testWidgets('rescan saves current form and keeps mounted UI state', (
    tester,
  ) async {
    final events = EventLogController();
    final calls = <String>[];
    final controller = NasController(
      httpClient: ReachyHttpClient(
        client: _nasClient(mounted: true, calls: calls),
      ),
      eventLog: events,
    );
    await controller.refresh(defaultAppConfig);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildConsoleTheme(Brightness.light),
        darkTheme: buildConsoleTheme(Brightness.dark),
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: NasPage(
              config: defaultAppConfig,
              controller: controller,
              copy: copyForLanguage(AppLanguage.en),
              events: events.entries,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rescan'));
    await tester.pumpAndSettle();

    expect(
      calls,
      contains('/api/v1/robot/agent/api/v2/nas/config:PUT'),
    );
    expect(
      calls,
      contains('/api/v1/robot/agent/api/v2/nas/discover:POST'),
    );
    expect(controller.state.status?.mounted, isTrue);
    expect(find.text('Mounted'), findsWidgets);
    expect(find.text('Read/write test'), findsOneWidget);
  });
}

MockClient _nasClient({
  bool empty = false,
  bool mounted = false,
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
        return http.Response(_ok(mounted ? _mountedConfig() : _config()), 200);
      }
      if (empty) {
        return http.Response(_ok(_emptyConfig()), 200);
      }
      if (mounted) {
        return http.Response(_ok(_mountedConfig()), 200);
      }
      return http.Response(_ok(_config()), 200);
    }
    if (upstreamPath == '/api/v2/nas/status' && empty) {
      return http.Response(_ok(_emptyStatus()), 200);
    }
    if (upstreamPath == '/api/v2/nas/status' && mounted) {
      return http.Response(_ok(_mountedStatus()), 200);
    }
    if (upstreamPath == '/api/v2/nas/discover' && mounted) {
      return http.Response(_ok(_mountedStatus()), 200);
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

String _emptyConfig() {
  return '{"enabled":true,"protocol":"nfs","host":"","exportPath":"","mountPoint":"/mnt/reachy-media","label":null}';
}

String _mountedConfig() {
  return '{"enabled":true,"protocol":"nfs","host":"nas.local","exportPath":"/exports/reachy","mountPoint":"/mnt/reachy-media","label":"Studio NAS"}';
}

String _blockedStatus() {
  return '{"ok":false,"enabled":true,"config":${_config()},"mounted":false,"errors":[{"code":"nas_mount_source_mismatch","message":"Mounted source is stale"},{"code":"nas_export_not_authorized","message":"Export /volume3/reachy-media is not authorized","detail":{"robotIp":"192.168.1.108","suggested":["192.168.1.108","192.168.1.0/24"]}}],"network":{"exports":{"robotIp":"192.168.1.108"}}}';
}

String _emptyStatus() {
  return '{"ok":false,"enabled":true,"config":${_emptyConfig()},"mounted":false,"errors":[{"code":"nas_config_incomplete","message":"NAS host and export path must be configured","detail":{"missing":["host","exportPath"]}}],"network":{"errors":[{"code":"nas_config_incomplete","message":"NAS host and export path must be configured"}]}}';
}

String _mountedStatus() {
  return '{"ok":true,"enabled":true,"config":${_mountedConfig()},"mounted":true,"readable":true,"writable":true,"errors":[],"filesystem":{"capacity":{"totalBytes":1024,"freeBytes":512,"percent":50.0}}}';
}
