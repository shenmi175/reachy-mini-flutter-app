import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/services/runtime/edge_runtime_controller.dart';
import 'package:reachy_mini_flutter/src/services/runtime/edge_service_recovery.dart';
import 'package:reachy_mini_flutter/src/services/runtime/edge_service_recovery_io.dart';

void main() {
  test(
    'health probe accepts only the expected Edge service identity',
    () async {
      final healthy = HttpEdgeHealthProbe(
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/health');
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {'service': 'windows-edge-backend'},
            }),
            200,
          );
        }),
      );
      final wrongService = HttpEdgeHealthProbe(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'ok': true,
              'data': {'service': 'unrelated-service'},
            }),
            200,
          ),
        ),
      );

      expect(await healthy.isHealthy(AppConfig.defaults()), isTrue);
      expect(await wrongService.isHealthy(AppConfig.defaults()), isFalse);
      healthy.close();
      wrongService.close();
    },
  );

  test('backend recovery invokes the independent controller', () async {
    String? executable;
    List<String>? arguments;
    final recovery = WindowsBackendControllerRecovery(
      controllerPath: r'C:\ReachyBackendController.exe',
      processRunner: (value, values) async {
        executable = value;
        arguments = values;
        return ProcessResult(
          42,
          0,
          jsonEncode({
            'desiredState': 'on',
            'actualState': 'running',
            'phase': 'running',
            'revision': 2,
            'components': <String, Object?>{},
          }),
          '',
        );
      },
    );

    final result = await recovery.startService();

    expect(result.ok, isTrue);
    expect(executable, r'C:\ReachyBackendController.exe');
    expect(arguments, ['start', '--json-lines']);
  });

  test('backend recovery surfaces controller hard errors', () async {
    final recovery = WindowsBackendControllerRecovery(
      controllerPath: r'C:\ReachyBackendController.exe',
      processRunner: (_, _) async => ProcessResult(
        42,
        1,
        jsonEncode({
          'desiredState': 'on',
          'actualState': 'faulted',
          'phase': 'faulted',
          'revision': 3,
          'components': <String, Object?>{},
          'error': {
            'code': 'backend_edge_start_access_denied',
            'message': 'denied',
          },
        }),
        '',
      ),
    );

    final result = await recovery.startService();

    expect(result.ok, isFalse);
    expect(result.code, 'backend_edge_start_access_denied');
  });

  test(
    'controller starts the full backend and adopts controller status',
    () async {
      final recovery = _FakeRecovery(
        snapshots: [_snapshot('off', 1), _snapshot('running', 2)],
      );
      final controller = EdgeRuntimeController(
        serviceRecovery: recovery,
        pollInterval: const Duration(days: 1),
      );
      addTearDown(controller.dispose);

      await controller.refresh();
      expect(controller.state.status, EdgeRuntimeStatus.offline);

      final result = await controller.recover();

      expect(result.ok, isTrue);
      expect(recovery.startCalls, 1);
      expect(controller.state.status, EdgeRuntimeStatus.online);
    },
  );

  test('controller exposes a hard fault when backend startup fails', () async {
    final controller = EdgeRuntimeController(
      serviceRecovery: _FakeRecovery(
        snapshots: [_snapshot('off', 1), _snapshot('faulted', 2)],
        result: const EdgeServiceStartResult(
          ok: false,
          code: 'backend_edge_start_access_denied',
          message: 'denied',
        ),
      ),
      pollInterval: const Duration(days: 1),
    );
    addTearDown(controller.dispose);

    await controller.refresh();
    final result = await controller.recover();

    expect(result.ok, isFalse);
    expect(controller.state.status, EdgeRuntimeStatus.faulted);
  });

  test('unchanged health polls do not rebuild the application', () async {
    final controller = EdgeRuntimeController(
      serviceRecovery: _FakeRecovery(
        snapshots: [_snapshot('running', 1), _snapshot('running', 1)],
      ),
      pollInterval: const Duration(days: 1),
    );
    addTearDown(controller.dispose);
    var notifications = 0;
    controller.addListener(() => notifications += 1);

    await controller.refresh();
    await controller.refresh();

    expect(notifications, 1);
    expect(controller.state.status, EdgeRuntimeStatus.online);
  });

  test('partial stack is never reported as online', () async {
    final recovery = _FakeRecovery(
      snapshots: [
        const BackendControllerSnapshot(
          desiredState: 'on',
          actualState: 'partial',
          phase: 'partial',
          revision: 4,
          components: <String, Object?>{
            'livekitService': <String, Object?>{'state': 'stopped'},
            'livekitRuntime': <String, Object?>{'ready': false},
            'edgeRuntime': <String, Object?>{'ready': true},
          },
        ),
      ],
    );
    final controller = EdgeRuntimeController(
      serviceRecovery: recovery,
      pollInterval: const Duration(days: 1),
    );
    addTearDown(controller.dispose);

    await controller.refresh();

    expect(controller.state.status, EdgeRuntimeStatus.partial);
    expect(controller.state.online, isFalse);
    expect(controller.state.desiredOn, isTrue);
  });

  test('controller snapshot exposes native runtime policy and processes', () {
    final snapshot = BackendControllerSnapshot.fromJson({
      'desiredState': 'off',
      'actualState': 'off',
      'phase': 'off',
      'revision': 4,
      'runtimeProvider': 'windows_native',
      'components': <String, Object?>{},
      'startupPolicy': {
        'mode': 'manual',
        'compliant': true,
        'drift': <Object?>[],
      },
      'processes': [
        {
          'role': 'development_toolchain',
          'pid': 42,
          'workingSetBytes': 600 * 1024 * 1024,
          'ownedByReachy': false,
        },
      ],
    });

    expect(snapshot.runtimeProvider, 'windows_native');
    expect(snapshot.startupPolicy['mode'], 'manual');
    expect(snapshot.processes.single['role'], 'development_toolchain');
  });

  test('degraded Edge remains usable without offering recovery', () async {
    final controller = EdgeRuntimeController(
      serviceRecovery: _FakeRecovery(
        snapshots: const [
          BackendControllerSnapshot(
            desiredState: 'on',
            actualState: 'degraded',
            phase: 'degraded',
            revision: 5,
            components: <String, Object?>{
              'edge': <String, Object?>{
                'serviceState': 'running',
                'apiHealthy': false,
                'healthState': 'degraded',
                'consecutiveFailures': 1,
              },
            },
          ),
        ],
      ),
      pollInterval: const Duration(days: 1),
    );
    addTearDown(controller.dispose);

    await controller.refresh();

    expect(controller.state.status, EdgeRuntimeStatus.degraded);
    expect(controller.state.online, isTrue);
    expect(controller.state.needsRecovery, isFalse);
  });

  test('transition snapshots never expose transient topology errors', () async {
    final controller = EdgeRuntimeController(
      serviceRecovery: _FakeRecovery(
        snapshots: const [
          BackendControllerSnapshot(
            desiredState: 'on',
            actualState: 'starting',
            phase: 'starting_edge',
            revision: 6,
            components: <String, Object?>{},
            errorCode: 'backend_edge_ownership_mismatch',
            errorMessage: 'Transient ownership observation.',
          ),
        ],
      ),
      pollInterval: const Duration(days: 1),
    );
    addTearDown(controller.dispose);

    await controller.refresh();

    expect(controller.state.status, EdgeRuntimeStatus.startingEdge);
    expect(controller.state.code, isNull);
    expect(controller.state.message, isNull);
  });

  test(
    'duplicate starts share one Future and conflicting stop is rejected',
    () async {
      final recovery = _ControllableRecovery();
      final controller = EdgeRuntimeController(
        serviceRecovery: recovery,
        pollInterval: const Duration(days: 1),
      );
      addTearDown(controller.dispose);

      final first = controller.startBackend();
      final duplicate = controller.startBackend();
      final conflict = await controller.stopBackend();

      expect(identical(first, duplicate), isTrue);
      expect(recovery.startCalls, 1);
      expect(recovery.stopCalls, 0);
      expect(conflict.code, 'backend_operation_conflict');

      recovery.startCompleter.complete(
        const EdgeServiceStartResult(
          ok: true,
          code: 'backend_online',
          message: 'started',
        ),
      );
      expect((await first).ok, isTrue);
      expect((await duplicate).ok, isTrue);
    },
  );

  test(
    'stage retry replaces the previous fault before invoking controller',
    () async {
      final recovery = _ControllableRecovery();
      final controller = EdgeRuntimeController(
        serviceRecovery: recovery,
        pollInterval: const Duration(days: 1),
      );
      addTearDown(controller.dispose);

      final retry = controller.retryFromStage('edge');

      expect(controller.state.status, EdgeRuntimeStatus.startingEdge);
      expect(controller.state.code, isNull);
      expect(controller.state.retryFromStage, 'edge');
      recovery.startCompleter.complete(
        const EdgeServiceStartResult(
          ok: true,
          code: 'backend_online',
          message: 'started',
        ),
      );
      expect((await retry).ok, isTrue);
      expect(controller.state.status, EdgeRuntimeStatus.online);
      expect(
        (controller.state.components['edgeRuntime'] as Map)['ready'],
        isTrue,
      );
    },
  );
}

class _ControllableRecovery implements EdgeServiceRecovery {
  final startCompleter = Completer<EdgeServiceStartResult>();
  int startCalls = 0;
  int stopCalls = 0;

  @override
  bool get supported => true;

  @override
  Future<BackendControllerSnapshot> status() async => _snapshot('running', 2);

  @override
  Future<EdgeServiceStartResult> startService() {
    startCalls += 1;
    return startCompleter.future;
  }

  @override
  Future<EdgeServiceStartResult> stopService({
    bool allowRecordingStop = false,
    bool force = false,
  }) async {
    stopCalls += 1;
    return const EdgeServiceStartResult(
      ok: true,
      code: 'backend_offline',
      message: 'stopped',
    );
  }

  @override
  Future<EdgeServiceStartResult> restartService({
    bool allowRecordingStop = false,
  }) => startService();

  @override
  Future<EdgeServiceStartResult> retryFromStage(String stage) => startService();

  @override
  Future<EdgeServiceStartResult> repairStartupPolicy() => startService();
}

class _FakeRecovery implements EdgeServiceRecovery {
  _FakeRecovery({
    required this.snapshots,
    this.result = const EdgeServiceStartResult(
      ok: true,
      code: 'backend_online',
      message: 'started',
    ),
  });

  final List<BackendControllerSnapshot> snapshots;
  final EdgeServiceStartResult result;
  int startCalls = 0;
  int stopCalls = 0;
  int _statusIndex = 0;

  @override
  bool get supported => true;

  @override
  Future<BackendControllerSnapshot> status() async {
    final index = _statusIndex < snapshots.length
        ? _statusIndex
        : snapshots.length - 1;
    _statusIndex += 1;
    return snapshots[index];
  }

  @override
  Future<EdgeServiceStartResult> startService() async {
    startCalls += 1;
    return result;
  }

  @override
  Future<EdgeServiceStartResult> stopService({
    bool allowRecordingStop = false,
    bool force = false,
  }) async {
    stopCalls += 1;
    return result;
  }

  @override
  Future<EdgeServiceStartResult> restartService({
    bool allowRecordingStop = false,
  }) => startService();

  @override
  Future<EdgeServiceStartResult> retryFromStage(String stage) => startService();

  @override
  Future<EdgeServiceStartResult> repairStartupPolicy() => startService();
}

BackendControllerSnapshot _snapshot(String state, int revision) {
  return BackendControllerSnapshot(
    desiredState: state == 'running' ? 'on' : 'off',
    actualState: state,
    phase: state,
    revision: revision,
    components: const <String, Object?>{},
    errorCode: state == 'faulted' ? 'backend_start_failed' : null,
    errorMessage: state == 'faulted' ? 'failed' : null,
  );
}
