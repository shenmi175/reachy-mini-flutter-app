import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/control/command_controller.dart';
import 'package:reachy_mini_flutter/src/features/control/control_panels.dart';
import 'package:reachy_mini_flutter/src/features/media/media_controller.dart';
import 'package:reachy_mini_flutter/src/features/media/media_models.dart';
import 'package:reachy_mini_flutter/src/features/media/media_page.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_controller.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_client.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';
import 'package:reachy_mini_flutter/src/services/http/reachy_http_client.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/runtime_mode.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/fake_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/websocket/app_websocket_transport.dart';
import 'package:reachy_mini_flutter/src/shared/theme/console_theme.dart';

void main() {
  final copy = copyForLanguage(AppLanguage.en);

  testWidgets('camera tab does not render capture still placeholder', (
    tester,
  ) async {
    final harness = _MediaHarness(copy: copy, tab: MediaTab.camera);

    await _pumpMediaPage(tester, harness);

    expect(find.text(copy.media.startCameraLive), findsOneWidget);
    expect(find.text(copy.media.stopCameraLive), findsOneWidget);
    expect(find.text(copy.media.captureStill), findsNothing);
  });

  testWidgets('audio tab owns bluetooth audio controls and shows hard error', (
    tester,
  ) async {
    final harness = _MediaHarness(copy: copy, tab: MediaTab.audio);

    await _pumpMediaPage(tester, harness);

    expect(find.text(copy.media.startBluetoothAudio), findsOneWidget);
    expect(find.text(copy.media.stopBluetoothAudio), findsOneWidget);
    expect(find.text(copy.media.clearAudioMixer), findsOneWidget);
    expect(
      find.textContaining('Source failed; clear mixer first'),
      findsOneWidget,
    );
    expect(find.textContaining('gst-stream-error-quark:-5'), findsWidgets);
  });

  testWidgets('bluetooth tab keeps pairing/device actions only', (
    tester,
  ) async {
    final harness = _MediaHarness(copy: copy, tab: MediaTab.bluetooth);

    await _pumpMediaPage(tester, harness);

    expect(find.text(copy.media.startPairing), findsOneWidget);
    expect(find.text(copy.media.stopPairing), findsOneWidget);
    expect(find.text(copy.media.startBluetoothAudio), findsNothing);
    expect(find.text(copy.media.stopBluetoothAudio), findsNothing);
  });

  testWidgets('audio tab starts bluetooth source with connected A2DP address', (
    tester,
  ) async {
    ReachyCommandRequest? captured;
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      snapshot: _mediaSnapshot(
        audioMixer: const {
          'available': true,
          'running': true,
          'activeSources': 0,
          'bluetooth': null,
        },
      ),
    );

    await _pumpMediaPage(
      tester,
      harness,
      onCommand:
          (
            context,
            request, {
            required label,
            required requiresConfirmation,
          }) async {
            Object.hash(context, label, requiresConfirmation);
            captured = request;
          },
    );

    await tester.tap(find.text(copy.media.startBluetoothAudio));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.commandId, ReachyCommandId.mediaBluetoothAudioStart);
    expect(captured!.params['address'], 'C8:68:DE:49:E8:08');
  });

  testWidgets('audio tab can restart stale stuttering bluetooth source', (
    tester,
  ) async {
    ReachyCommandRequest? captured;
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      snapshot: _mediaSnapshot(
        audioMixer: const {
          'available': true,
          'running': true,
          'activeSources': 1,
          'maxBufferGapMs': 333,
          'queueUnderrunCount': 350000,
          'stutterRisk': true,
          'stutterLevel': 'bad',
          'bluetooth': {
            'kind': 'bluetooth',
            'running': true,
            'active': true,
            'metadata': {'device': 'bluealsa:PROFILE=a2dp'},
          },
        },
      ),
    );

    await _pumpMediaPage(
      tester,
      harness,
      onCommand:
          (
            context,
            request, {
            required label,
            required requiresConfirmation,
          }) async {
            Object.hash(context, label, requiresConfirmation);
            captured = request;
          },
    );

    await tester.tap(find.text(copy.media.startBluetoothAudio));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.commandId, ReachyCommandId.mediaBluetoothAudioStart);
    expect(captured!.params['address'], 'C8:68:DE:49:E8:08');
  });

  testWidgets('audio tab shows stutter diagnostics in stats pill', (
    tester,
  ) async {
    final harness = _MediaHarness(
      copy: copy,
      tab: MediaTab.audio,
      snapshot: _mediaSnapshot(
        audioMixer: const {
          'available': true,
          'running': true,
          'activeSources': 1,
          'lastBufferGapMs': 11,
          'maxBufferGapMs': 101,
          'queueUnderrunCount': 25,
          'queueOverrunCount': 1,
          'stutterRisk': true,
          'stutterLevel': 'bad',
          'stutterReasons': ['max gap 101ms', 'queue overruns 1'],
          'bluetooth': {
            'kind': 'bluetooth',
            'running': true,
            'active': true,
            'metadata': {'address': 'C8:68:DE:49:E8:08'},
          },
        },
      ),
    );

    await _pumpMediaPage(tester, harness);

    expect(find.textContaining('stutter risk: max gap 101ms'), findsOneWidget);
    expect(find.textContaining('underrun 25'), findsOneWidget);
    expect(find.textContaining('overrun 1'), findsOneWidget);
    expect(find.textContaining('last gap 11ms'), findsOneWidget);
    expect(find.textContaining('max gap 101ms'), findsWidgets);
  });
}

Future<void> _pumpMediaPage(
  WidgetTester tester,
  _MediaHarness harness, {
  CommandIntentHandler? onCommand,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: buildConsoleTheme(Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MediaPage(
            agentOnline: true,
            commandState: const CommandState(),
            config: defaultAppConfig,
            controller: harness.controller,
            copy: harness.copy,
            onCommand: onCommand ?? _noopCommand,
            overviewState: OverviewState.initial().copyWith(
              snapshot: harness.snapshot,
            ),
            runtimeMode: RuntimeMode.active,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _noopCommand(
  BuildContext context,
  ReachyCommandRequest request, {
  required String label,
  required bool requiresConfirmation,
}) async {
  Object.hash(context, request, label, requiresConfirmation);
}

class _MediaHarness {
  _MediaHarness({
    required this.copy,
    required MediaTab tab,
    MonitoringSnapshot? snapshot,
  }) : controller = MediaController(
         httpClient: ReachyHttpClient(),
         commandClient: _FakeCommandClient(),
         eventLog: EventLogController(),
         webRtcRuntime: FakeWebRtcRuntime(),
         webSocketTransport: _FakeWebSocketTransport(),
       ),
       snapshot = snapshot ?? _mediaSnapshot() {
    controller.setTab(tab, copy.media);
  }

  final AppCopy copy;
  final MediaController controller;
  final MonitoringSnapshot snapshot;
}

class _FakeCommandClient implements ReachyCommandClient {
  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) async {
    return ReachyCommandResult(
      ok: true,
      commandId: command.id,
      timestamp: DateTime(2026, 6, 28, 10),
      latencyMs: 1,
      data: const {'ok': true},
    );
  }
}

class _FakeWebSocketTransport implements AppWebSocketTransport {
  @override
  Future<AppWebSocketConnection> connect(Uri uri) async {
    return _FakeWebSocketConnection();
  }
}

class _FakeWebSocketConnection implements AppWebSocketConnection {
  final _messages = StreamController<String>.broadcast();

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> send(String text) async {}

  @override
  Future<void> close([int? code, String? reason]) async {
    await _messages.close();
  }
}

MonitoringSnapshot _mediaSnapshot({Map<String, Object?>? audioMixer}) {
  final timestamp = DateTime(2026, 6, 28, 10);
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {
      'daemon.media': okSnapshotResult({
        'ready': true,
        'state': 'ready',
      }, timestamp: timestamp),
      'daemon.camera': okSnapshotResult({
        'sources': [
          {'id': 'daemon-webrtc', 'name': 'Daemon WebRTC', 'kind': 'webrtc'},
        ],
      }, timestamp: timestamp),
      'agent.audio_routes': okSnapshotResult({
        'ok': false,
        'routes': [
          {
            'id': 'bluealsa-reachy-speaker',
            'name': 'Daemon audio mixer Bluetooth source',
            'kind': 'daemon-audio-mixer',
            'default': true,
            'isReachySpeaker': true,
          },
        ],
      }, timestamp: timestamp),
      'daemon.audio_mixer': okSnapshotResult(
        audioMixer ??
            {
              'available': true,
              'running': true,
              'activeSources': 0,
              'lastError':
                  'GstAlsaSrc bluetooth_audio_source streaming stopped',
              'lastErrorCode': 'gst-stream-error-quark:-5',
              'lastFailedSource': 'bluetooth',
              'bluetooth': {
                'kind': 'bluetooth',
                'running': true,
                'active': false,
                'metadata': {'address': 'C8:68:DE:49:E8:08'},
              },
            },
        timestamp: timestamp,
      ),
      'agent.bluetooth_status': okSnapshotResult({
        'available': true,
        'controller': {'powered': true},
        'pairing': {'active': false},
        'connectedDevices': [
          {
            'address': 'C8:68:DE:49:E8:08',
            'name': 'Mate 60 RS',
            'connected': true,
            'paired': true,
            'trusted': true,
            'capabilities': ['A2DP Source', 'AVRCP'],
          },
        ],
      }, timestamp: timestamp),
    },
  );
}
