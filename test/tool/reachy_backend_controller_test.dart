import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/reachy_backend_controller.dart';

void main() {
  test(
    'Edge health requires three failures and fifteen seconds for partial',
    () {
      final started = DateTime.utc(2026, 7, 19, 12);
      final first = applyEdgeHealthHysteresis(
        _components(apiHealthy: false),
        null,
        observedAt: started,
      );
      final second = applyEdgeHealthHysteresis(
        _components(apiHealthy: false),
        {'components': first},
        observedAt: started.add(const Duration(seconds: 5)),
      );
      final thirdTooSoon = applyEdgeHealthHysteresis(
        _components(apiHealthy: false),
        {'components': second},
        observedAt: started.add(const Duration(seconds: 10)),
      );
      final sustained = applyEdgeHealthHysteresis(
        _components(apiHealthy: false),
        {'components': thirdTooSoon},
        observedAt: started.add(const Duration(seconds: 16)),
      );

      expect(_edge(first)['healthState'], 'degraded');
      expect(_edge(first)['consecutiveFailures'], 1);
      expect(_edge(second)['healthState'], 'degraded');
      expect(_edge(thirdTooSoon)['healthState'], 'degraded');
      expect(_edge(sustained)['healthState'], 'partial');
      expect(_edge(sustained)['consecutiveFailures'], 4);
    },
  );

  test('one success immediately clears Edge health failures', () {
    final now = DateTime.utc(2026, 7, 19, 12);
    final recovered = applyEdgeHealthHysteresis(_components(apiHealthy: true), {
      'components': {
        'edge': {
          'healthState': 'partial',
          'consecutiveFailures': 5,
          'firstFailureAt': now
              .subtract(const Duration(minutes: 1))
              .toIso8601String(),
        },
      },
    }, observedAt: now);

    expect(_edge(recovered)['healthState'], 'running');
    expect(_edge(recovered)['consecutiveFailures'], 0);
    expect(_edge(recovered)['firstFailureAt'], isNull);
  });

  test('a duplicate start attaches to the active operation lease', () async {
    final fixture = await _ControllerFixture.create();
    addTearDown(fixture.dispose);
    final now = DateTime.utc(2026, 7, 20, 1);
    await fixture.paths.operationFile.writeAsString(
      jsonEncode({
        'id': 'existing-operation',
        'command': 'start',
        'state': 'running',
        'phase': 'starting_livekit',
        'ownerPid': 42,
        'startedAt': now.toIso8601String(),
        'lastHeartbeatAt': now.toIso8601String(),
        'deadlineAt': now.add(const Duration(minutes: 6)).toIso8601String(),
      }),
    );
    await fixture.paths.stateFile.writeAsString(
      jsonEncode({
        'desiredState': 'on',
        'actualState': 'starting',
        'phase': 'starting_livekit',
        'revision': 3,
      }),
    );

    final payload = await BackendController(
      paths: fixture.paths,
      emit: (_) {},
      operationMutex: const _BusyMutex(),
      now: () => now,
    ).start();

    expect(payload['accepted'], isTrue);
    expect(payload['completed'], isFalse);
    expect((payload['operation'] as Map)['id'], 'existing-operation');
    expect((payload['operation'] as Map)['attached'], isTrue);
  });

  test('a conflicting stop does not change desired state', () async {
    final fixture = await _ControllerFixture.create();
    addTearDown(fixture.dispose);
    final now = DateTime.utc(2026, 7, 20, 1);
    await fixture.paths.operationFile.writeAsString(
      jsonEncode({
        'id': 'existing-operation',
        'command': 'start',
        'state': 'running',
        'phase': 'starting_edge',
        'deadlineAt': now.add(const Duration(minutes: 6)).toIso8601String(),
      }),
    );
    await fixture.paths.preferenceFile.parent.create(recursive: true);
    await fixture.paths.preferenceFile.writeAsString(
      jsonEncode({'desiredState': 'on'}),
    );
    final controller = BackendController(
      paths: fixture.paths,
      emit: (_) {},
      operationMutex: const _BusyMutex(),
      now: () => now,
    );

    await expectLater(
      controller.stop(),
      throwsA(
        isA<ControllerFailure>().having(
          (error) => error.code,
          'code',
          'backend_operation_conflict',
        ),
      ),
    );
    final desired =
        jsonDecode(await fixture.paths.preferenceFile.readAsString())
            as Map<String, dynamic>;
    expect(desired['desiredState'], 'on');
  });

  test('a timed-out managed process is terminated', () async {
    if (!Platform.isWindows) return;
    final fixture = await _ControllerFixture.create();
    addTearDown(fixture.dispose);
    final controller = BackendController(paths: fixture.paths, emit: (_) {});

    await expectLater(
      controller.runManagedProcessForTest('powershell.exe', const [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        'Start-Sleep -Seconds 30',
      ], timeout: const Duration(milliseconds: 300)),
      throwsA(
        isA<ControllerFailure>().having(
          (error) => error.code,
          'code',
          'backend_operation_timeout',
        ),
      ),
    );
  });

  test('Winsock route probe returns the kernel-selected IPv4 address', () {
    if (!Platform.isWindows) return;
    expect(windowsRouteLocalIpv4ForTest('127.0.0.1'), '127.0.0.1');
  });

  test(
    'controller state replacement survives a transient Windows reader',
    () async {
      if (!Platform.isWindows) return;
      final fixture = await _ControllerFixture.create();
      addTearDown(fixture.dispose);
      await fixture.paths.stateFile.writeAsString(jsonEncode({'revision': 1}));
      final reader = await fixture.paths.stateFile.open(mode: FileMode.read);
      final closeReader = Future<void>.delayed(
        const Duration(milliseconds: 100),
        reader.close,
      );

      await BackendController(
        paths: fixture.paths,
        emit: (_) {},
      ).atomicWriteForTest(fixture.paths.stateFile, {'revision': 2});
      await closeReader;

      expect(jsonDecode(await fixture.paths.stateFile.readAsString()), {
        'revision': 2,
      });
      expect(
        fixture.paths.stateFile.parent.listSync().whereType<File>().where(
          (file) => file.path.endsWith('.tmp'),
        ),
        isEmpty,
      );
    },
  );

  test('stopped services never project PID zero as an owned process', () async {
    if (!Platform.isWindows) return;
    final fixture = await _ControllerFixture.create();
    addTearDown(fixture.dispose);

    final payload = await BackendController(
      paths: fixture.paths,
      emit: (_) {},
    ).status();
    final processes = (payload['processes'] as List).cast<Map>();

    expect(processes.where((process) => process['pid'] == 0), isEmpty);
  });

  test('active transitions suppress transient topology failures', () {
    final failure = <String, Object?>{
      'code': 'backend_edge_ownership_mismatch',
      'message': 'Transient ownership observation.',
    };

    expect(
      selectControllerStatusError(
        operationActive: true,
        persistedState: 'starting',
        actualState: 'starting',
        topologyFailure: failure,
        startupPolicyFailure: null,
        persistedError: null,
      ),
      isNull,
    );
    expect(
      selectControllerStatusError(
        operationActive: false,
        persistedState: 'running',
        actualState: 'faulted',
        topologyFailure: failure,
        startupPolicyFailure: null,
        persistedError: null,
      ),
      same(failure),
    );
  });
}

class _BusyMutex implements OperationMutex {
  const _BusyMutex();

  @override
  Future<MutexAcquisition> tryAcquire() async =>
      const MutexAcquisition(acquired: false);

  @override
  Future<void> release() async {}
}

class _ControllerFixture {
  const _ControllerFixture(this.directory, this.paths);

  static Future<_ControllerFixture> create() async {
    final directory = await Directory.systemTemp.createTemp(
      'reachy-controller-test-',
    );
    final root = Directory('${directory.path}${Platform.pathSeparator}root');
    final machine = Directory(
      '${directory.path}${Platform.pathSeparator}machine',
    );
    final user = Directory('${directory.path}${Platform.pathSeparator}user');
    await root.create(recursive: true);
    await machine.create(recursive: true);
    await user.create(recursive: true);
    return _ControllerFixture(
      directory,
      ControllerPaths(
        root: root,
        machineStateDirectory: machine,
        userPreferenceDirectory: user,
      ),
    );
  }

  final Directory directory;
  final ControllerPaths paths;

  Future<void> dispose() => directory.delete(recursive: true);
}

Map<String, Object?> _components({required bool apiHealthy}) => {
  'edge': <String, Object?>{
    'serviceState': 'running',
    'apiHealthy': apiHealthy,
  },
};

Map<Object?, Object?> _edge(Map<String, Object?> value) =>
    value['edge']! as Map<Object?, Object?>;
