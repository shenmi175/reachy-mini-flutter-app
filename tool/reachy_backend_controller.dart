import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

const _serviceName = 'ReachyMiniEdge';
const _liveKitServiceName = 'ReachyMiniLiveKit';
const _resumeTaskName = 'Reachy Mini Backend Resume';
const _schemaVersion = 2;
const _operationMutexName = r'Local\ReachyMiniBackendController';
const _startDeadline = Duration(seconds: 90);
const _stopDeadline = Duration(minutes: 3);
const _restartDeadline = Duration(minutes: 8);

abstract interface class BackendRuntimeProvider {
  String get id;
  String get edgeServiceName;
  String get liveKitServiceName;
}

class WindowsNativeRuntimeProvider implements BackendRuntimeProvider {
  const WindowsNativeRuntimeProvider();

  @override
  String get id => 'windows_native';

  @override
  String get edgeServiceName => _serviceName;

  @override
  String get liveKitServiceName => _liveKitServiceName;
}

Future<void> main(List<String> arguments) async {
  final command = arguments.isEmpty ? 'status' : arguments.first.toLowerCase();
  final jsonLines = arguments.contains('--json-lines');
  final force = arguments.contains('--force');
  final allowRecordingStop = arguments.contains('--allow-recording-stop');
  final retryStage = _argumentValue(arguments, '--stage');
  final controller = BackendController(
    paths: ControllerPaths.discover(),
    emit: (payload) {
      if (jsonLines || command == 'status') {
        stdout.writeln(jsonEncode(payload));
      }
    },
  );

  try {
    final result = switch (command) {
      'status' => await controller.status(),
      'start' => await controller.start(),
      'stop' => await controller.stop(
        force: force,
        allowRecordingStop: allowRecordingStop,
      ),
      'restart' => await controller.restart(
        force: force,
        allowRecordingStop: allowRecordingStop,
      ),
      'retry-from' => await controller.retryFrom(retryStage),
      'repair-startup-policy' => await controller.repairStartupPolicy(),
      _ => throw ControllerFailure(
        'backend_controller_invalid_command',
        'Unknown backend controller command: $command',
      ),
    };
    if (command == 'status' || !jsonLines) stdout.writeln(jsonEncode(result));
    exitCode = result['actualState'] == 'faulted' ? 1 : 0;
  } on ControllerFailure catch (error) {
    final payload = await controller.recordFailure(error);
    stdout.writeln(jsonEncode(payload));
    exitCode = 1;
  } catch (error, stackTrace) {
    final payload = await controller.recordFailure(
      ControllerFailure(
        'backend_controller_unhandled_error',
        error.toString(),
        detail: stackTrace.toString(),
      ),
    );
    stdout.writeln(jsonEncode(payload));
    exitCode = 1;
  }
  await stdout.flush();
  exit(exitCode);
}

String? _argumentValue(List<String> arguments, String name) {
  final prefix = '$name=';
  for (var index = 0; index < arguments.length; index += 1) {
    final value = arguments[index];
    if (value.startsWith(prefix)) return value.substring(prefix.length);
    if (value == name && index + 1 < arguments.length) {
      return arguments[index + 1];
    }
  }
  return null;
}

class ControllerPaths {
  ControllerPaths({
    required this.root,
    required this.machineStateDirectory,
    required this.userPreferenceDirectory,
  });

  factory ControllerPaths.discover() {
    final environmentRoot = Platform.environment['REACHY_ROOT'];
    final candidates = <Directory>[
      if (environmentRoot != null && environmentRoot.trim().isNotEmpty)
        Directory(environmentRoot),
      Directory.current,
      File(Platform.script.toFilePath()).parent,
      File(Platform.resolvedExecutable).parent,
    ];
    Directory? root;
    for (final candidate in candidates) {
      var current = candidate.absolute;
      for (var depth = 0; depth < 6; depth += 1) {
        if (File(
          '${current.path}${Platform.pathSeparator}windows_edge_backend${Platform.pathSeparator}config.example.toml',
        ).existsSync()) {
          root = current;
          break;
        }
        final parent = current.parent;
        if (parent.path == current.path) break;
        current = parent;
      }
      if (root != null) break;
    }
    if (root == null) {
      throw ControllerFailure(
        'backend_root_not_found',
        'Unable to locate the Reachy native backend root.',
      );
    }
    final programData = Platform.environment['PROGRAMDATA'];
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (programData == null || localAppData == null) {
      throw ControllerFailure(
        'backend_windows_data_roots_unavailable',
        'PROGRAMDATA and LOCALAPPDATA are required.',
      );
    }
    return ControllerPaths(
      root: root,
      machineStateDirectory: Directory(
        '$programData${Platform.pathSeparator}ReachyMini${Platform.pathSeparator}state',
      ),
      userPreferenceDirectory: Directory(
        '$localAppData${Platform.pathSeparator}ReachyMini',
      ),
    );
  }

  final Directory root;
  final Directory machineStateDirectory;
  final Directory userPreferenceDirectory;

  File get stateFile => File(
    '${machineStateDirectory.path}${Platform.pathSeparator}backend-controller.json',
  );
  File get lockFile => File(
    '${machineStateDirectory.path}${Platform.pathSeparator}backend-controller.lock',
  );
  File get operationFile => File(
    '${machineStateDirectory.path}${Platform.pathSeparator}backend-operation.json',
  );
  File get healthFile => File(
    '${machineStateDirectory.path}${Platform.pathSeparator}backend-health.json',
  );
  File get runtimeIdentityFile => File(
    '${root.path}${Platform.pathSeparator}.reachy-edge${Platform.pathSeparator}edge-runtime.json',
  );
  File get robotSelectionFile => File(
    '${machineStateDirectory.parent.path}${Platform.pathSeparator}config${Platform.pathSeparator}robot-selection.json',
  );
  File get preferenceFile => File(
    '${userPreferenceDirectory.path}${Platform.pathSeparator}backend-preference.json',
  );
}

Map<String, Object?>? selectControllerStatusError({
  required bool operationActive,
  required String persistedState,
  required String actualState,
  required Map<String, Object?>? topologyFailure,
  required Map<String, Object?>? startupPolicyFailure,
  required Map<String, Object?>? persistedError,
}) {
  final transitionIsAuthoritative =
      operationActive &&
      (persistedState == 'starting' || persistedState == 'stopping');
  if (transitionIsAuthoritative) return null;
  return topologyFailure ??
      startupPolicyFailure ??
      ((actualState == 'faulted' || actualState == 'partial')
          ? persistedError
          : null);
}

class BackendController {
  BackendController({
    required this.paths,
    required this.emit,
    OperationMutex? operationMutex,
    this._runtimeProvider = const WindowsNativeRuntimeProvider(),
    DateTime Function()? now,
  }) : _operationMutex =
           operationMutex ?? WindowsOperationMutex(_operationMutexName),
       _now = now ?? DateTime.now;

  final ControllerPaths paths;
  final void Function(Map<String, Object?> payload) emit;
  final OperationMutex _operationMutex;
  final BackendRuntimeProvider _runtimeProvider;
  final DateTime Function() _now;
  int _revision = 0;
  String? _operationId;
  String? _operationCommand;
  String? _retryFromStage;
  DateTime? _startedAt;
  DateTime? _deadlineAt;
  String _operationPhase = '';
  final Map<int, Map<String, Object?>> _children = {};
  bool _cleanupMode = false;

  Future<Map<String, Object?>> status() async {
    await _ensureDirectories();
    final persisted = await _readJson(paths.stateFile);
    _revision = _asInt(persisted?['revision']);
    final desired = await _readDesiredState();
    var components = await _observeComponents();
    final health = await _readJson(paths.healthFile);
    components = applyEdgeHealthHysteresis(components, health);
    await _writeHealthState(components);
    var actual = _aggregateState(components);
    final operation = await _readJson(paths.operationFile);
    final operationActive = _operationIsActive(operation);
    final topologyFailure = _topologyFailure(components, desiredState: desired);
    final startupPolicy = _asMap(components['startupPolicy']);
    final startupPolicyFailure = startupPolicy?['compliant'] == false
        ? <String, Object?>{
            'code': 'backend_startup_policy_drift',
            'message': 'The permanent manual-start policy has drifted.',
            'detail': jsonEncode(startupPolicy?['drift']),
          }
        : null;
    final persistedState = persisted?['actualState']?.toString() ?? '';
    if (operationActive &&
        (persistedState == 'starting' || persistedState == 'stopping')) {
      actual = persistedState;
    } else if (topologyFailure != null) {
      actual = 'faulted';
    }
    final statusError = selectControllerStatusError(
      operationActive: operationActive,
      persistedState: persistedState,
      actualState: actual,
      topologyFailure: topologyFailure,
      startupPolicyFailure: startupPolicyFailure,
      persistedError: _asMap(persisted?['error']),
    );
    final payload = _payload(
      desiredState: desired,
      actualState: actual,
      phase: operationActive
          ? (persisted?['phase']?.toString() ?? actual)
          : actual,
      components: components,
      error: statusError,
      operationId: persisted?['operationId']?.toString(),
      startedAt: persisted?['startedAt']?.toString(),
      completedAt: persisted?['completedAt']?.toString(),
      operation: _publicOperation(operation),
    );
    return payload;
  }

  Future<ProcessResult> runManagedProcessForTest(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) => _run(
    executable,
    arguments,
    timeout: timeout,
    track: false,
    ignoreOperationDeadline: true,
  );

  Future<void> atomicWriteForTest(File target, Map<String, Object?> payload) =>
      _atomicWrite(target, payload);

  Future<Map<String, Object?>> start() {
    _retryFromStage = null;
    return _runOperation(
      command: 'start',
      desiredState: 'on',
      deadline: _startDeadline,
      action: _startLocked,
    );
  }

  Future<Map<String, Object?>> retryFrom(String? stage) {
    if (stage != 'livekit' && stage != 'edge') {
      throw ControllerFailure(
        'backend_controller_invalid_retry_stage',
        'retry-from requires --stage livekit or --stage edge.',
      );
    }
    _retryFromStage = stage;
    return _runOperation(
      command: 'retry-from-$stage',
      desiredState: 'on',
      deadline: _startDeadline,
      action: () => _startLocked(retryFromStage: stage),
    );
  }

  Future<Map<String, Object?>> _startLocked({String? retryFromStage}) async {
    try {
      var existing = await _observeComponents();
      if (_aggregateState(existing) == 'running') {
        return _complete('running', 'running', existing);
      }
      if (retryFromStage == 'livekit') {
        final warnings = <Map<String, Object?>>[];
        await _publishTransition('starting', 'resetting_from_livekit');
        await _stopEdgeService(force: false, warnings: warnings);
        await _stopNativeService(
          _runtimeProvider.liveKitServiceName,
          port: 7880,
          force: false,
          warnings: warnings,
        );
        existing = await _observeComponents();
      }
      final liveKitReady = _liveKitReadyIn(existing);
      if (!liveKitReady) {
        await _publishTransition('starting', 'starting_livekit');
        final liveKitStart = await _run('sc.exe', [
          'start',
          _runtimeProvider.liveKitServiceName,
        ]);
        if (liveKitStart.exitCode != 0 &&
            await _serviceState(_runtimeProvider.liveKitServiceName) !=
                'running') {
          _requireSuccess(
            liveKitStart,
            liveKitStart.exitCode == 5
                ? 'backend_livekit_start_access_denied'
                : 'backend_livekit_service_unavailable',
            'Windows could not start the native LiveKit service.',
          );
        }
        await _waitUntil(
          _nativeLiveKitReady,
          const Duration(seconds: 45),
          'backend_livekit_connection_timeout',
          'The native LiveKit service did not become ready before its connection deadline.',
        );
      }
      await _abortIfTurnedOff();
      await _publishTransition('starting', 'starting_edge');
      // A partial previous startup can leave the WinSW service transiently
      // RUNNING while an older Python child still owns port 8050.  Starting
      // on top of that state makes the new service crash and the healthy
      // orphan can incorrectly satisfy the API probe.  For a non-running
      // aggregate state, first perform a symmetric service stop and remove
      // only a verified Reachy Edge orphan, then start from a clean port.
      final edgeWarnings = <Map<String, Object?>>[];
      await _stopEdgeService(force: false, warnings: edgeWarnings);
      final start = await _run('sc.exe', [
        'start',
        _runtimeProvider.edgeServiceName,
      ]);
      if (start.exitCode != 0 && !await _edgeServiceRunning()) {
        _requireSuccess(
          start,
          start.exitCode == 5
              ? 'backend_edge_start_access_denied'
              : 'backend_edge_start_failed',
          'Windows could not start the Reachy Edge service.',
        );
      }
      await _waitUntil(
        _edgeReady,
        const Duration(seconds: 30),
        'backend_edge_connection_timeout',
        'Reachy Edge API did not become healthy before its connection deadline.',
      );
      // Publish the successful readiness gate before collecting the slower
      // diagnostic process inventory.  The Flutter connection orchestrator
      // uses this transition to close the Edge stage within its own 30 second
      // deadline; ancillary WMIC/startup-policy collection must not turn an
      // already healthy service into a UI timeout.
      await _publishTransition(
        'starting',
        'validating_topology',
        includeDiagnostics: false,
      );
      // Commit the operation terminal state from ownership/health evidence.
      // Full process inventory and startup-policy diagnostics are read-only
      // observations and are refreshed by the next status poll; keeping them
      // out of the critical path ensures retry-from-edge respects its 30s
      // connection-stage budget.
      final components = await _observeComponents(includeDiagnostics: false);
      if (_aggregateState(components) != 'running') {
        throw ControllerFailure(
          'backend_readiness_incomplete',
          'Backend startup completed with incomplete component readiness.',
          detail: jsonEncode(components),
        );
      }
      return _complete('running', 'running', components);
    } on ControllerFailure {
      await _rollbackStart();
      rethrow;
    }
  }

  Future<Map<String, Object?>> stop({
    bool force = false,
    bool allowRecordingStop = false,
  }) => _runOperation(
    command: 'stop',
    desiredState: 'off',
    deadline: _stopDeadline,
    action: () =>
        _stopLocked(force: force, allowRecordingStop: allowRecordingStop),
  );

  Future<Map<String, Object?>> _stopLocked({
    required bool force,
    required bool allowRecordingStop,
    bool completeOperation = true,
  }) async {
    if (!force && !allowRecordingStop && await _recordingRunning()) {
      throw ControllerFailure(
        'backend_recording_confirmation_required',
        'A recording is active and must be confirmed before stopping the backend.',
      );
    }
    await _publishTransition('stopping', 'stopping_media');
    final warnings = <Map<String, Object?>>[];
    if (await _edgeApiHealthy()) {
      await _stopActiveMedia(
        force: force,
        allowRecordingStop: allowRecordingStop,
        warnings: warnings,
      );
    }
    await _publishTransition('stopping', 'stopping_edge');
    await _stopEdgeService(force: force, warnings: warnings);
    await _publishTransition('stopping', 'stopping_livekit');
    await _stopNativeService(
      _runtimeProvider.liveKitServiceName,
      port: 7880,
      force: force,
      warnings: warnings,
    );
    final components = await _observeComponents();
    final actual = _aggregateState(components);
    if (actual != 'off') {
      throw ControllerFailure(
        'backend_stop_incomplete',
        'Backend shutdown left running Reachy components.',
        detail: jsonEncode({'components': components, 'warnings': warnings}),
      );
    }
    if (!completeOperation) {
      return {
        'actualState': 'off',
        'phase': warnings.isEmpty ? 'off' : 'off_with_warnings',
        'components': components,
        'warnings': warnings,
      };
    }
    return _complete(
      'off',
      warnings.isEmpty ? 'off' : 'off_with_warnings',
      components,
      warnings: warnings,
    );
  }

  Future<Map<String, Object?>> restart({
    bool force = false,
    bool allowRecordingStop = false,
  }) => _runOperation(
    command: 'restart',
    desiredState: 'on',
    deadline: _restartDeadline,
    action: () async {
      await _stopLocked(
        force: force,
        allowRecordingStop: allowRecordingStop,
        completeOperation: false,
      );
      return _startLocked();
    },
  );

  Future<Map<String, Object?>> repairStartupPolicy() async {
    final desired = await _readDesiredState();
    return _runOperation(
      command: 'repair-startup-policy',
      desiredState: desired,
      deadline: const Duration(minutes: 1),
      action: () async {
        await _publishTransition('starting', 'repairing_startup_policy');
        for (final serviceName in [
          _runtimeProvider.liveKitServiceName,
          _runtimeProvider.edgeServiceName,
        ]) {
          final result = await _run('sc.exe', [
            'config',
            serviceName,
            'start=',
            'demand',
          ]);
          _requireSuccess(
            result,
            'backend_startup_policy_repair_failed',
            'The service manual-start policy could not be applied.',
          );
        }
        await _run('schtasks.exe', [
          '/Delete',
          '/TN',
          _resumeTaskName,
          '/F',
        ], allowMissing: true);
        await _run('reg.exe', [
          'delete',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run',
          '/v',
          'Docker Desktop',
          '/f',
        ], allowMissing: true);
        final components = await _observeComponents();
        if (_asMap(components['startupPolicy'])?['compliant'] != true) {
          throw ControllerFailure(
            'backend_startup_policy_repair_failed',
            'The manual-start policy is still not compliant.',
            detail: jsonEncode(components['startupPolicy']),
          );
        }
        return _complete(
          _aggregateState(components),
          'startup_policy_repaired',
          components,
        );
      },
    );
  }

  Future<Map<String, Object?>> recordFailure(ControllerFailure error) async {
    try {
      await _ensureDirectories();
      if (!error.persist) {
        final current = await status();
        return {
          ...current,
          'accepted': false,
          'completed': false,
          'error': {
            'code': error.code,
            'message': error.message,
            if (error.detail != null) 'detail': error.detail,
          },
        };
      }
      final desired = await _readDesiredState();
      final components = await _observeComponents();
      final operation = await _readJson(paths.operationFile);
      final payload = _payload(
        desiredState: desired,
        actualState: 'faulted',
        phase: 'faulted',
        components: components,
        error: {
          'code': error.code,
          'message': error.message,
          if (error.detail != null) 'detail': error.detail,
        },
        operationId: _operationId,
        startedAt: _startedAt?.toUtc().toIso8601String(),
        completedAt: DateTime.now().toUtc().toIso8601String(),
        operation: _publicOperation(operation),
      );
      await _writeState(payload);
      return payload;
    } catch (_) {
      return {
        'schemaVersion': _schemaVersion,
        'desiredState': 'unknown',
        'actualState': 'faulted',
        'phase': 'faulted',
        'error': {
          'code': error.code,
          'message': error.message,
          if (error.detail != null) 'detail': error.detail,
        },
      };
    }
  }

  Future<Map<String, Object?>> _runOperation({
    required String command,
    required String desiredState,
    required Duration deadline,
    required Future<Map<String, Object?>> Function() action,
  }) async {
    await _ensureDirectories();
    final acquisition = await _operationMutex.tryAcquire();
    if (!acquisition.acquired) {
      return _attachOperation(command);
    }
    try {
      final previous = await _readJson(paths.operationFile);
      if (acquisition.abandoned || _operationIsActive(previous)) {
        await _cleanupAbandonedOperation(previous);
      }
      _beginOperation(command, deadline);
      await _writeDesiredState(desiredState);
      await _writeOperationLease(state: 'running');
      try {
        return await action();
      } on ControllerFailure catch (error) {
        await _writeOperationLease(state: 'failed', error: error);
        rethrow;
      } catch (error, stackTrace) {
        final failure = ControllerFailure(
          'backend_controller_unhandled_error',
          error.toString(),
          detail: stackTrace.toString(),
        );
        await _writeOperationLease(state: 'failed', error: failure);
        throw failure;
      }
    } finally {
      await _operationMutex.release();
    }
  }

  Future<Map<String, Object?>> _attachOperation(String requestedCommand) async {
    Map<String, dynamic>? operation;
    final leaseWait = Stopwatch()..start();
    do {
      operation = await _readJson(paths.operationFile);
      if (_operationIsActive(operation)) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    } while (leaseWait.elapsed < const Duration(seconds: 2));
    if (!_operationIsActive(operation)) {
      throw ControllerFailure(
        'backend_operation_conflict',
        'Another backend controller owns the operation mutex.',
        detail: jsonEncode({'requestedCommand': requestedCommand}),
        persist: false,
      );
    }
    final activeCommand = operation?['command']?.toString() ?? '';
    if (!_commandsCanAttach(requestedCommand, activeCommand)) {
      throw ControllerFailure(
        'backend_operation_conflict',
        'A conflicting backend operation is already in progress.',
        detail: jsonEncode({
          'requestedCommand': requestedCommand,
          'activeOperation': _publicOperation(operation),
        }),
        persist: false,
      );
    }
    final persisted = await _readJson(paths.stateFile) ?? <String, dynamic>{};
    return {
      ...persisted,
      'accepted': true,
      'completed': false,
      'operation': {...?_publicOperation(operation), 'attached': true},
    };
  }

  bool _commandsCanAttach(String requested, String active) {
    if (requested == active) return true;
    bool desiredOn(String command) =>
        command == 'start' ||
        command == 'restart' ||
        command.startsWith('retry-from-');
    return desiredOn(requested) && desiredOn(active);
  }

  void _beginOperation(String command, Duration deadline) {
    _operationId =
        '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';
    _operationCommand = command;
    _startedAt = _now().toUtc();
    _deadlineAt = _startedAt!.add(deadline);
    _operationPhase = command == 'stop' ? 'stopping' : 'starting';
    _children.clear();
  }

  bool _operationIsActive(Map<String, dynamic>? operation) {
    if (operation?['state'] != 'running') return false;
    final deadline = DateTime.tryParse(
      operation?['deadlineAt']?.toString() ?? '',
    );
    return deadline != null && _now().toUtc().isBefore(deadline.toUtc());
  }

  Map<String, Object?>? _publicOperation(
    Map<String, dynamic>? operation, {
    bool attached = false,
  }) {
    if (operation == null || operation.isEmpty) return null;
    return {
      'id': operation['id'],
      'command': operation['command'],
      'state': operation['state'],
      'phase': operation['phase'],
      'ownerPid': operation['ownerPid'],
      'startedAt': operation['startedAt'],
      'lastHeartbeatAt': operation['lastHeartbeatAt'],
      'deadlineAt': operation['deadlineAt'],
      'completedAt': operation['completedAt'],
      'attached': attached || operation['attached'] == true,
      'childProcesses': operation['childProcesses'] ?? const [],
      if (operation['error'] != null) 'error': operation['error'],
    };
  }

  Future<void> _writeOperationLease({
    required String state,
    ControllerFailure? error,
  }) async {
    if (_operationId == null || _operationCommand == null) return;
    final now = _now().toUtc().toIso8601String();
    await _atomicWrite(paths.operationFile, {
      'schemaVersion': _schemaVersion,
      'id': _operationId,
      'command': _operationCommand,
      'state': state,
      'phase': _operationPhase,
      'ownerPid': pid,
      'startedAt': _startedAt?.toIso8601String(),
      'lastHeartbeatAt': now,
      'deadlineAt': _deadlineAt?.toIso8601String(),
      'completedAt': state == 'running' ? null : now,
      'attached': false,
      'childProcesses': _children.values.toList(growable: false),
      if (error != null)
        'error': {
          'code': error.code,
          'message': error.message,
          if (error.detail != null) 'detail': error.detail,
        },
    });
  }

  Future<void> _cleanupAbandonedOperation(
    Map<String, dynamic>? operation,
  ) async {
    if (operation?['state'] != 'running') return;
    final children = operation?['childProcesses'];
    if (children is! List) return;
    final failures = <String>[];
    for (final value in children) {
      final child = _asMap(value);
      final childPid = _asInt(child?['pid']);
      if (childPid <= 0 || !await _recordedProcessMatches(child!)) continue;
      if (!await _terminateProcessTree(childPid)) failures.add('$childPid');
    }
    if (failures.isNotEmpty) {
      throw ControllerFailure(
        'backend_child_cleanup_failed',
        'Abandoned backend child processes could not be terminated.',
        detail: 'pids=${failures.join(',')}',
      );
    }
  }

  Future<void> _publishTransition(
    String state,
    String phase, {
    bool includeDiagnostics = true,
  }) async {
    _operationPhase = phase;
    await _writeOperationLease(state: 'running');
    final payload = _payload(
      desiredState: await _readDesiredState(),
      actualState: state,
      phase: phase,
      components: await _observeComponents(
        includeDiagnostics: includeDiagnostics,
      ),
      operationId: _operationId,
      startedAt: _startedAt?.toIso8601String(),
      operation: _currentOperationPublic(),
    );
    await _writeState(payload);
    emit(payload);
  }

  Future<Map<String, Object?>> _complete(
    String state,
    String phase,
    Map<String, Object?> components, {
    List<Map<String, Object?>> warnings = const [],
  }) async {
    _operationPhase = phase;
    final payload = _payload(
      desiredState: await _readDesiredState(),
      actualState: state,
      phase: phase,
      components: components,
      operationId: _operationId,
      startedAt: _startedAt?.toIso8601String(),
      completedAt: DateTime.now().toUtc().toIso8601String(),
      warnings: warnings,
      operation: _currentOperationPublic(state: 'completed'),
    );
    await _writeState(payload);
    await _writeOperationLease(state: 'completed');
    emit(payload);
    return payload;
  }

  Map<String, Object?> _payload({
    required String desiredState,
    required String actualState,
    required String phase,
    required Map<String, Object?> components,
    Map<String, Object?>? error,
    String? operationId,
    String? startedAt,
    String? completedAt,
    List<Map<String, Object?>> warnings = const [],
    Map<String, Object?>? operation,
  }) {
    final ownership =
        _asMap(components['ownership']) ?? const <String, Object?>{};
    return {
      'schemaVersion': _schemaVersion,
      'runtimeProvider': _runtimeProvider.id,
      'desiredState': desiredState,
      'actualState': actualState,
      'phase': phase,
      'revision': ++_revision,
      'operationId': operationId,
      'components': components,
      'edge': components['edge'],
      'startupPolicy': components['startupPolicy'],
      'processes': components['processes'],
      'error': error,
      'warnings': warnings,
      'startedAt': startedAt,
      'completedAt': completedAt,
      'accepted': true,
      'completed': completedAt != null,
      'operation': operation,
      'retryFromStage': _retryFromStage,
      'ownership': ownership,
      'recovery': {
        'attempt': _asInt(_asMap(components['edge'])?['recoveryAttempt']),
        'maxAttempts': 1,
        'lastExitCode': _asMap(components['edge'])?['lastExitCode'],
        'lastFailureAt': _asMap(components['edge'])?['lastFailureAt'],
      },
      'connectionAttempt': _localConnectionAttempt(
        desiredState: desiredState,
        actualState: actualState,
        phase: phase,
        components: components,
        error: error,
      ),
      'observedAt': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Map<String, Object?> _currentOperationPublic({String state = 'running'}) => {
    'id': _operationId,
    'command': _operationCommand,
    'state': state,
    'phase': _operationPhase,
    'ownerPid': pid,
    'startedAt': _startedAt?.toIso8601String(),
    'lastHeartbeatAt': _now().toUtc().toIso8601String(),
    'deadlineAt': _deadlineAt?.toIso8601String(),
    'completedAt': state == 'running' ? null : _now().toUtc().toIso8601String(),
    'attached': false,
    'childProcesses': _children.values.toList(growable: false),
  };

  Future<Map<String, Object?>> _observeComponents({
    bool includeDiagnostics = true,
  }) async {
    final liveKitServiceState = await _serviceState(
      _runtimeProvider.liveKitServiceName,
    );
    final liveKitServicePid = await _servicePidFor(
      _runtimeProvider.liveKitServiceName,
    );
    final liveKitPortOwner = await _portOwner(7880);
    final serviceState = await _edgeServiceState();
    final serviceRunning = serviceState == 'running';
    final ownership = await _observeOwnership();
    final apiHealthy =
        serviceRunning && ownership['ready'] == true && await _edgeApiHealthy();
    final liveKitRuntimeParentPid = liveKitPortOwner > 0
        ? await _processParentPid(liveKitPortOwner)
        : 0;
    final liveKitDescendantValid =
        liveKitPortOwner > 0 &&
        (liveKitPortOwner == liveKitServicePid ||
            liveKitRuntimeParentPid == liveKitServicePid);
    final liveKitReady =
        liveKitServiceState == 'running' &&
        liveKitPortOwner > 0 &&
        liveKitDescendantValid;
    final processes = includeDiagnostics
        ? await _observeProcesses(
            liveKitServicePid: liveKitServicePid,
            liveKitRuntimePid: liveKitPortOwner,
            edgeServicePid: _asInt(ownership['servicePid']),
            edgeRuntimePid: _asInt(ownership['runtimePid']),
          )
        : const <Map<String, Object?>>[];
    return {
      'livekitService': {
        'state': liveKitServiceState,
        'pid': liveKitServicePid,
      },
      'livekitRuntime': {
        'ready': liveKitReady,
        'pid': liveKitPortOwner,
        'port': 7880,
        'portOwner': liveKitPortOwner,
        'servicePid': liveKitServicePid,
        'descendantValid': liveKitDescendantValid,
      },
      'edgeService': {'state': serviceState, 'pid': ownership['servicePid']},
      'edgeRuntime': {
        'ready': apiHealthy && ownership['ready'] == true,
        'pid': ownership['runtimePid'],
        'port': 8050,
        'portOwner': ownership['portOwner'],
      },
      'mediaBridge': includeDiagnostics
          ? await _observeMediaBridge()
          : const <String, Object?>{'state': 'checking'},
      'edge': {
        'serviceState': serviceState,
        'apiHealthy': apiHealthy,
        'pid': ownership['servicePid'],
        'portOwner': ownership['portOwner'],
      },
      'ownership': ownership,
      'startupPolicy': includeDiagnostics
          ? await _observeStartupPolicy()
          : const <String, Object?>{
              'mode': 'manual',
              'compliant': true,
              'drift': <Object?>[],
              'observing': true,
            },
      'processes': processes,
    };
  }

  Future<int> _processParentPid(int processId) async {
    if (processId <= 0) return 0;
    final result = await _run(
      'wmic.exe',
      [
        'process',
        'where',
        'ProcessId=$processId',
        'get',
        'ParentProcessId',
        '/value',
      ],
      timeout: const Duration(seconds: 5),
      allowMissing: true,
    );
    final match = RegExp(
      r'ParentProcessId\s*=\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(result.stdout);
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }

  Future<Map<String, Object?>> _observeMediaBridge() async {
    final status = await _getEdgeMediaStatus();
    final data = _asMap(status?['data']);
    final video = _asMap(data?['video']);
    final bridge = _asMap(video?['bridge']);
    return bridge ?? const <String, Object?>{'state': 'stopped'};
  }

  Future<Map<String, Object?>> _observeStartupPolicy() async {
    final drift = <Map<String, Object?>>[];
    for (final serviceName in [
      _runtimeProvider.liveKitServiceName,
      _runtimeProvider.edgeServiceName,
    ]) {
      final result = await _run(
        'sc.exe',
        ['qc', serviceName],
        timeout: const Duration(seconds: 5),
        allowMissing: true,
      );
      final manual = RegExp(
        r'START_TYPE\s*:\s*3\s+DEMAND_START',
        caseSensitive: false,
      ).hasMatch(result.stdout);
      if (result.exitCode == 0 && !manual) {
        drift.add({
          'kind': 'service_start_type',
          'service': serviceName,
          'expected': 'DEMAND_START',
        });
      }
    }
    final task = await _run(
      'schtasks.exe',
      ['/Query', '/TN', _resumeTaskName],
      timeout: const Duration(seconds: 5),
      allowMissing: true,
    );
    if (task.exitCode == 0) {
      drift.add({
        'kind': 'scheduled_task',
        'name': _resumeTaskName,
        'expected': 'absent',
      });
    }
    final dockerRun = await _run(
      'reg.exe',
      [
        'query',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run',
        '/v',
        'Docker Desktop',
      ],
      timeout: const Duration(seconds: 5),
      allowMissing: true,
    );
    if (dockerRun.exitCode == 0) {
      drift.add({
        'kind': 'external_autostart',
        'name': 'Docker Desktop',
        'expected': 'absent',
      });
    }
    return {
      'mode': 'manual',
      'compliant': drift.isEmpty,
      'drift': drift,
      if (drift.isNotEmpty) 'code': 'backend_startup_policy_drift',
    };
  }

  Future<List<Map<String, Object?>>> _observeProcesses({
    required int liveKitServicePid,
    required int liveKitRuntimePid,
    required int edgeServicePid,
    required int edgeRuntimePid,
  }) async {
    final result = await _run(
      'wmic.exe',
      [
        'process',
        'get',
        'Name,ProcessId,ParentProcessId,CreationDate,ExecutablePath,WorkingSetSize',
        '/format:csv',
      ],
      timeout: const Duration(seconds: 8),
      allowMissing: true,
    );
    if (result.exitCode != 0) return const <Map<String, Object?>>[];
    final rows = <Map<String, Object?>>[];
    for (final line in const LineSplitter().convert(result.stdout)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('Node,')) continue;
      final columns = trimmed.split(',');
      if (columns.length < 7) continue;
      final name = columns[3].trim();
      final processId = int.tryParse(columns[5].trim()) ?? 0;
      final normalized = name.toLowerCase();
      // SCM reports PID 0 for a stopped service.  PID 0 is the Windows System
      // Idle Process and must never inherit Reachy ownership or termination
      // eligibility merely because a stopped component also reports zero.
      final knownReachy =
          processId > 0 &&
          (processId == liveKitServicePid ||
              processId == liveKitRuntimePid ||
              processId == edgeServicePid ||
              processId == edgeRuntimePid);
      final developer = const {
        'dartaotruntime.exe',
        'dartvm.exe',
        'dart.exe',
        'flutter_tester.exe',
      }.contains(normalized);
      final external =
          normalized == 'vmmemwsl' ||
          normalized == 'docker desktop.exe' ||
          normalized == 'com.docker.backend.exe' ||
          normalized == 'com.docker.build.exe' ||
          normalized == 'wsl.exe' ||
          normalized == 'wslhost.exe';
      if (!knownReachy && !developer && !external) continue;
      final role = processId == liveKitServicePid
          ? 'livekit_service'
          : processId == liveKitRuntimePid
          ? 'livekit_runtime'
          : processId == edgeServicePid
          ? 'edge_service'
          : processId == edgeRuntimePid
          ? 'edge_runtime'
          : developer
          ? 'development_toolchain'
          : 'external_runtime';
      rows.add({
        'role': role,
        'pid': processId,
        'parentPid': int.tryParse(columns[4].trim()) ?? 0,
        'startedAt': columns[1].trim(),
        'executable': columns[2].trim(),
        'name': name,
        'serviceIdentity': switch (role) {
          'livekit_service' ||
          'livekit_runtime' => _runtimeProvider.liveKitServiceName,
          'edge_service' || 'edge_runtime' => _runtimeProvider.edgeServiceName,
          _ => null,
        },
        'port': processId == liveKitRuntimePid
            ? 7880
            : processId == edgeRuntimePid
            ? 8050
            : null,
        'workingSetBytes': int.tryParse(columns[6].trim()) ?? 0,
        'ownedByReachy': knownReachy,
        'health': knownReachy
            ? 'observed'
            : developer
            ? 'development_only'
            : 'external_not_managed',
        'terminable': knownReachy,
      });
    }
    return rows;
  }

  Future<Map<String, Object?>> _observeOwnership() async {
    final servicePid = await _servicePid();
    final portOwner = await _portOwner(8050);
    final identity = await _readJson(paths.runtimeIdentityFile);
    final runtimePid = _asInt(identity?['pid']);
    final parentPid = _asInt(identity?['parentPid']);
    final workingDirectory = identity?['workingDirectory']?.toString() ?? '';
    final identityMatches =
        identity?['service'] == 'windows-edge-backend' &&
        _asInt(identity?['bindPort']) == 8050 &&
        runtimePid > 0 &&
        runtimePid == portOwner &&
        workingDirectory.isNotEmpty &&
        File(workingDirectory).absolute.path.toLowerCase() ==
            paths.root.absolute.path.toLowerCase();
    final descendantValid =
        identityMatches && servicePid > 0 && parentPid == servicePid;
    return {
      'servicePid': servicePid,
      'runtimePid': runtimePid,
      'runtimeParentPid': parentPid,
      'portOwner': portOwner,
      'runtimeIdentityValid': identityMatches,
      'descendantValid': descendantValid,
      'ready': identityMatches && descendantValid,
    };
  }

  String _aggregateState(Map<String, Object?> components) {
    final liveKitService = _asMap(components['livekitService']);
    final liveKitRuntime = _asMap(components['livekitRuntime']);
    final edge = _asMap(components['edge']);
    final ownership = _asMap(components['ownership']);
    final liveKitReady =
        liveKitService?['state'] == 'running' &&
        liveKitRuntime?['ready'] == true;
    final edgeReady =
        edge?['serviceState'] == 'running' &&
        edge?['apiHealthy'] == true &&
        ownership?['ready'] == true;
    if (liveKitReady && edgeReady) return 'running';
    if (liveKitReady &&
        edge?['serviceState'] == 'running' &&
        edge?['healthState'] == 'degraded' &&
        ownership?['ready'] == true) {
      return 'degraded';
    }
    final liveKitStopped = const {
      'stopped',
      'missing',
    }.contains(liveKitService?['state']);
    if (liveKitStopped && edge?['serviceState'] == 'stopped') return 'off';
    return 'partial';
  }

  bool _liveKitReadyIn(Map<String, Object?> components) {
    final service = _asMap(components['livekitService']);
    final runtime = _asMap(components['livekitRuntime']);
    return service?['state'] == 'running' && runtime?['ready'] == true;
  }

  Map<String, Object?> _localConnectionAttempt({
    required String desiredState,
    required String actualState,
    required String phase,
    required Map<String, Object?> components,
    required Map<String, Object?>? error,
  }) {
    final liveKitReady = _liveKitReadyIn(components);
    final edge = _asMap(components['edge']);
    final ownership = _asMap(components['ownership']);
    final edgeReady =
        edge?['serviceState'] == 'running' &&
        edge?['apiHealthy'] == true &&
        ownership?['ready'] == true;
    final active = actualState == 'starting';
    final failedStage = error == null
        ? null
        : liveKitReady
        ? 'edge'
        : 'livekit';
    return {
      'state': actualState == 'running'
          ? 'succeeded'
          : active
          ? 'active'
          : error != null && desiredState == 'on'
          ? 'failed'
          : 'idle',
      'startedAt': _startedAt?.toIso8601String(),
      'deadlineAt': _deadlineAt?.toIso8601String(),
      'failedStage': failedStage,
      'manualRetryRequired': error != null && desiredState == 'on',
      'retryFromStage': _retryFromStage,
      'stages': [
        {
          'id': 'livekit',
          'state': liveKitReady
              ? 'succeeded'
              : phase == 'starting_livekit' || phase == 'resetting_from_livekit'
              ? 'active'
              : 'pending',
          'evidence': components['livekitRuntime'],
        },
        {
          'id': 'edge',
          'state': edgeReady
              ? 'succeeded'
              : phase == 'starting_edge'
              ? 'active'
              : 'pending',
          'evidence': components['edgeRuntime'],
        },
      ],
    };
  }

  Map<String, Object?>? _topologyFailure(
    Map<String, Object?> components, {
    required String desiredState,
  }) {
    final liveKitService = _asMap(components['livekitService']);
    final liveKitRuntime = _asMap(components['livekitRuntime']);
    final edge = _asMap(components['edge']);
    final ownership = _asMap(components['ownership']);
    final liveKitReady =
        liveKitService?['state'] == 'running' &&
        liveKitRuntime?['ready'] == true;
    final edgeRunning = edge?['serviceState'] == 'running';
    if (edgeRunning && ownership?['ready'] != true) {
      return {
        'code': 'backend_edge_ownership_mismatch',
        'message':
            'Edge is running but port 8050 is not owned by its WinSW service tree.',
        'detail': jsonEncode(ownership),
      };
    }
    if (edgeRunning && !liveKitReady) {
      return {
        'code': 'backend_topology_inconsistent',
        'message': 'Edge is running without its native LiveKit runtime.',
        'detail': jsonEncode({
          'livekitService': liveKitService,
          'livekitRuntime': liveKitRuntime,
          'edge': edge,
        }),
      };
    }
    if (desiredState == 'on' && liveKitReady && !edgeRunning) {
      return {
        'code': 'backend_crash_recovery_exhausted',
        'message': 'Edge stopped after its single automatic recovery attempt.',
        'detail': jsonEncode({
          'livekitService': liveKitService,
          'livekitRuntime': liveKitRuntime,
          'edge': edge,
        }),
      };
    }
    return null;
  }

  Future<String> _serviceState(String serviceName) async {
    final result = await _run(
      'sc.exe',
      ['query', serviceName],
      timeout: const Duration(seconds: 5),
      allowMissing: true,
    );
    if (result.exitCode != 0) return 'missing';
    final match = RegExp(
      r'STATE\s*:\s*(\d+)\s+([A-Z_]+)',
    ).firstMatch(result.stdout);
    if (match == null) return 'unknown';
    return switch (match.group(1)) {
      '1' => 'stopped',
      '2' => 'start_pending',
      '3' => 'stop_pending',
      '4' => 'running',
      '5' => 'continue_pending',
      '6' => 'pause_pending',
      '7' => 'paused',
      _ => (match.group(2) ?? 'unknown').toLowerCase(),
    };
  }

  Future<String> _edgeServiceState() =>
      _serviceState(_runtimeProvider.edgeServiceName);

  Future<bool> _edgeServiceRunning() async =>
      await _edgeServiceState() == 'running';

  Future<int> _servicePidFor(String serviceName) async {
    final result = await _run(
      'sc.exe',
      ['queryex', serviceName],
      timeout: const Duration(seconds: 5),
      allowMissing: true,
    );
    final match = RegExp(r'PID\s*:\s*(\d+)').firstMatch(result.stdout);
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }

  Future<int> _servicePid() => _servicePidFor(_runtimeProvider.edgeServiceName);

  Future<bool> _nativeLiveKitReady() async {
    if (await _serviceState(_runtimeProvider.liveKitServiceName) != 'running') {
      return false;
    }
    final owner = await _portOwner(7880);
    if (owner <= 0) return false;
    try {
      final socket = await Socket.connect(
        '127.0.0.1',
        7880,
        timeout: const Duration(seconds: 2),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _stopNativeService(
    String serviceName, {
    required int port,
    required bool force,
    required List<Map<String, Object?>> warnings,
  }) async {
    final beforePid = await _servicePidFor(serviceName);
    final state = await _serviceState(serviceName);
    if (state == 'running' || state == 'paused') {
      final result = await _run('sc.exe', ['stop', serviceName]);
      if (result.exitCode != 0) {
        final warning = _processWarning(
          'backend_livekit_service_stop_failed',
          result,
        );
        if (!force) {
          throw ControllerFailure(
            'backend_livekit_service_stop_failed',
            'Windows could not stop the native LiveKit service.',
            detail: jsonEncode(warning),
          );
        }
        warnings.add(warning);
      }
    }
    try {
      await _waitUntil(
        () async {
          final current = await _serviceState(serviceName);
          return current == 'stopped' || current == 'missing';
        },
        const Duration(seconds: 45),
        'backend_livekit_service_stop_timeout',
        'The native LiveKit service did not stop within 45 seconds.',
      );
    } on ControllerFailure catch (error) {
      if (!force) rethrow;
      warnings.add({'code': error.code, 'detail': error.detail});
    }
    final owner = await _portOwner(port);
    if (owner == 0) return;
    // Only the exact service wrapper or its one observed runtime owner may be
    // considered here. Unknown port owners are reported and never killed.
    if (owner != beforePid) {
      final failure = ControllerFailure(
        'backend_process_ownership_mismatch',
        'The native LiveKit port remains owned by an unverified process.',
        detail:
            'service=$serviceName servicePid=$beforePid port=$port owner=$owner',
      );
      if (!force) throw failure;
      warnings.add({'code': failure.code, 'detail': failure.detail});
    }
  }

  Future<int> _portOwner(int port) async {
    final result = await _run(
      'netstat.exe',
      ['-ano', '-p', 'tcp'],
      timeout: const Duration(seconds: 8),
      allowMissing: true,
    );
    for (final line in const LineSplitter().convert(result.stdout)) {
      if (!line.contains(':$port ') ||
          !line.toUpperCase().contains('LISTENING')) {
        continue;
      }
      final columns = line.trim().split(RegExp(r'\s+'));
      return int.tryParse(columns.last) ?? 0;
    }
    return 0;
  }

  Future<bool> _edgeApiHealthy() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:8050/api/v1/health'),
      );
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      final response = await request.close().timeout(
        const Duration(seconds: 3),
      );
      if (response.statusCode != 200) return false;
      final body = await utf8.decoder.bind(response).join();
      final decoded = jsonDecode(body);
      return decoded is Map &&
          decoded['ok'] == true &&
          decoded['data'] is Map &&
          (decoded['data'] as Map)['service'] == 'windows-edge-backend';
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _edgeReady() async {
    if (!await _edgeServiceRunning()) return false;
    final ownership = await _observeOwnership();
    if (ownership['ready'] != true) return false;
    return _edgeApiHealthy();
  }

  Future<void> _stopEdgeService({
    required bool force,
    required List<Map<String, Object?>> warnings,
  }) async {
    var serviceState = await _edgeServiceState();
    if (serviceState == 'running' || serviceState == 'paused') {
      final result = await _run('sc.exe', [
        'stop',
        _runtimeProvider.edgeServiceName,
      ]);
      if (result.exitCode != 0 && !force) {
        _requireSuccess(
          result,
          result.exitCode == 5
              ? 'backend_edge_stop_access_denied'
              : 'backend_edge_stop_failed',
          'Windows could not stop the Reachy Edge service.',
        );
      }
      if (result.exitCode != 0) {
        warnings.add(_processWarning('backend_edge_stop_failed', result));
      }
      serviceState = await _edgeServiceState();
    }
    if (serviceState != 'stopped' && serviceState != 'missing') {
      try {
        await _waitUntil(
          () async {
            final current = await _edgeServiceState();
            return current == 'stopped' || current == 'missing';
          },
          const Duration(seconds: 45),
          'backend_edge_stop_timeout',
          'Reachy Edge service did not reach STOPPED within 45 seconds.',
        );
      } on ControllerFailure catch (error) {
        if (!force || error.code != 'backend_edge_stop_timeout') rethrow;
        warnings.add({'code': error.code, 'detail': error.detail});
      }
    }
    await _clearOrphanEdgeProcess(force: force, warnings: warnings);
  }

  Future<void> _clearOrphanEdgeProcess({
    required bool force,
    required List<Map<String, Object?>> warnings,
  }) async {
    final ownership = await _observeOwnership();
    final owner = _asInt(ownership['portOwner']);
    if (owner == 0) return;
    if (ownership['runtimeIdentityValid'] != true) {
      final failure = ControllerFailure(
        'backend_edge_port_conflict',
        'Port 8050 is owned by a process whose Reachy identity cannot be proven.',
        detail: jsonEncode(ownership),
      );
      if (!force) throw failure;
      warnings.add({'code': failure.code, 'detail': failure.detail});
      return;
    }
    final cleaned = await _terminateProcessTree(owner);
    if (!cleaned && await _portOwner(8050) != 0) {
      final failure = ControllerFailure(
        'backend_child_cleanup_failed',
        'The verified Reachy Edge process tree could not be stopped.',
        detail: jsonEncode(ownership),
      );
      if (!force) throw failure;
      warnings.add({'code': failure.code, 'detail': failure.detail});
      return;
    }
    await _waitUntil(
      () async => await _portOwner(8050) == 0,
      const Duration(seconds: 15),
      'backend_edge_port_close_timeout',
      'Reachy Edge stopped but port 8050 remained open.',
    );
  }

  Future<bool> _recordingRunning() async {
    final status = await _getEdgeMediaStatus();
    final data = _asMap(status?['data']);
    final recording = _asMap(data?['recording']);
    return recording?['running'] == true || recording?['state'] == 'recording';
  }

  Future<void> _stopActiveMedia({
    required bool force,
    required bool allowRecordingStop,
    required List<Map<String, Object?>> warnings,
  }) async {
    final status = await _getEdgeMediaStatus();
    final data = _asMap(status?['data']);
    final recording = _asMap(data?['recording']);
    final recordingRunning =
        recording?['running'] == true || recording?['state'] == 'recording';
    if (recordingRunning && allowRecordingStop) {
      await _postEdge(
        '/api/v1/media/recordings/stop',
        timeout: const Duration(seconds: 45),
      );
    }
    final bridge = _asMap(_asMap(data?['video'])?['bridge']);
    final bridgeActive =
        bridge?['running'] == true || _asInt(bridge?['activeLeaseCount']) > 0;
    // A stopped bridge has no PTT gate to drain. Calling the endpoint anyway
    // produces edge_media_bridge_not_running and used to turn an otherwise
    // clean shutdown into off_with_warnings.
    if (bridgeActive) {
      try {
        await _postEdge('/api/v1/media/voice/ptt/stop');
      } catch (error) {
        warnings.add({
          'code': 'backend_ptt_stop_warning',
          'detail': error.toString(),
        });
      }
    }
    if (bridgeActive) {
      try {
        await _postEdge('/api/v1/media/bridge/stop', body: const {});
      } catch (error) {
        if (!force) rethrow;
        warnings.add({
          'code': 'backend_bridge_stop_warning',
          'detail': error.toString(),
        });
      }
    }
  }

  Future<Map<String, dynamic>?> _getEdgeMediaStatus() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final response = await (await client.getUrl(
        Uri.parse('http://127.0.0.1:8050/api/v1/media/status'),
      )).close().timeout(const Duration(seconds: 5));
      final body = await utf8.decoder.bind(response).join();
      final decoded = jsonDecode(body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _postEdge(
    String path, {
    Map<String, Object?>? body,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:8050$path'),
      );
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body ?? const {}));
      final response = await request.close().timeout(timeout);
      final responseBody = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ControllerFailure(
          'backend_media_cleanup_failed',
          'Edge media cleanup failed for $path.',
          detail: responseBody,
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _rollbackStart() async {
    final warnings = <Map<String, Object?>>[];
    _cleanupMode = true;
    try {
      try {
        await _stopEdgeService(force: true, warnings: warnings);
      } catch (_) {}
      try {
        await _stopNativeService(
          _runtimeProvider.liveKitServiceName,
          port: 7880,
          force: true,
          warnings: warnings,
        );
      } catch (_) {}
    } finally {
      _cleanupMode = false;
    }
  }

  Future<void> _abortIfTurnedOff() async {
    if (await _readDesiredState() != 'on') {
      throw ControllerFailure(
        'backend_start_cancelled',
        'Backend startup was cancelled because the desired state is off.',
      );
    }
  }

  Future<void> _waitUntil(
    Future<bool> Function() predicate,
    Duration timeout,
    String code,
    String message,
  ) async {
    final requestedDeadline = _now().add(timeout);
    final deadline =
        !_cleanupMode &&
            _deadlineAt != null &&
            _deadlineAt!.isBefore(requestedDeadline)
        ? _deadlineAt!
        : requestedDeadline;
    var lastHeartbeat = DateTime.fromMillisecondsSinceEpoch(0);
    while (_now().isBefore(deadline)) {
      if (await predicate()) return;
      if (_operationId != null &&
          _now().difference(lastHeartbeat) >= const Duration(seconds: 2)) {
        await _writeOperationLease(state: 'running');
        lastHeartbeat = _now();
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (!_cleanupMode &&
        _deadlineAt != null &&
        !_now().isBefore(_deadlineAt!)) {
      throw ControllerFailure(
        'backend_operation_timeout',
        'The backend operation exceeded its hard deadline.',
        detail:
            'command=$_operationCommand phase=$_operationPhase deadline=${_deadlineAt!.toIso8601String()}',
      );
    }
    throw ControllerFailure(code, message);
  }

  Future<ProcessResult> _run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 30),
    Map<String, String> environment = const {},
    bool allowMissing = false,
    bool track = true,
    bool ignoreOperationDeadline = false,
  }) async {
    final effectiveTimeout = _effectiveTimeout(
      timeout,
      ignoreOperationDeadline: ignoreOperationDeadline,
    );
    Process process;
    try {
      process = await Process.start(
        executable,
        arguments,
        workingDirectory: paths.root.path,
        environment: environment,
        includeParentEnvironment: true,
        runInShell: false,
      );
    } on ProcessException catch (error) {
      if (allowMissing) return ProcessResult(0, 127, '', error.message);
      throw ControllerFailure(
        'backend_process_unavailable',
        'Required executable is unavailable: $executable',
        detail: error.message,
      );
    }
    final startedAt = _now().toUtc();
    if (track && _operationId != null) {
      _children[process.pid] = {
        'pid': process.pid,
        'executable': executable,
        'arguments': arguments,
        'startedAt': startedAt.toIso8601String(),
      };
      await _writeOperationLease(state: 'running');
    }
    final stdoutFuture = const Utf8Decoder(
      allowMalformed: true,
    ).bind(process.stdout).join();
    final stderrFuture = const Utf8Decoder(
      allowMalformed: true,
    ).bind(process.stderr).join();
    int code;
    try {
      code = await process.exitCode.timeout(effectiveTimeout);
    } on TimeoutException {
      final terminated = await _terminateProcessTree(process.pid);
      try {
        await process.exitCode.timeout(const Duration(seconds: 5));
      } on TimeoutException {
        // The verified process tree cleanup result below is authoritative.
      }
      if (!terminated) {
        unawaited(stdoutFuture.catchError((_) => ''));
        unawaited(stderrFuture.catchError((_) => ''));
        throw ControllerFailure(
          'backend_child_cleanup_failed',
          'A timed-out backend child process could not be terminated.',
          detail: 'pid=${process.pid} executable=$executable',
        );
      }
      await Future.wait<String>([stdoutFuture, stderrFuture]);
      throw ControllerFailure(
        'backend_operation_timeout',
        'A backend child process exceeded its deadline and was terminated.',
        detail:
            'pid=${process.pid} executable=$executable timeout=${effectiveTimeout.inSeconds}s',
      );
    } finally {
      _children.remove(process.pid);
      if (track && _operationId != null) {
        await _writeOperationLease(state: 'running');
      }
    }
    final stdoutValue = await stdoutFuture;
    final stderrValue = await stderrFuture;
    return ProcessResult(process.pid, code, stdoutValue, stderrValue);
  }

  Duration _effectiveTimeout(
    Duration requested, {
    required bool ignoreOperationDeadline,
  }) {
    if (ignoreOperationDeadline || _cleanupMode || _deadlineAt == null) {
      return requested;
    }
    final remaining = _deadlineAt!.difference(_now());
    if (remaining <= Duration.zero) {
      throw ControllerFailure(
        'backend_operation_timeout',
        'The backend operation exceeded its hard deadline.',
        detail: 'command=$_operationCommand phase=$_operationPhase',
      );
    }
    return remaining < requested ? remaining : requested;
  }

  Future<bool> _terminateProcessTree(int processId) async {
    if (processId <= 0) return true;
    if (!Platform.isWindows) {
      return Process.killPid(processId, ProcessSignal.sigkill);
    }
    return _forceTerminateTree(processId);
  }

  Future<bool> _forceTerminateTree(int processId) async {
    if (!Platform.isWindows) return Process.killPid(processId);
    final api = _WindowsMutexApi.instance;
    final terminated = api.terminateProcessTree(processId);
    final deadline = _now().add(const Duration(seconds: 5));
    while (_now().isBefore(deadline)) {
      if (!api.isProcessActive(processId)) return terminated;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return false;
  }

  Future<bool> _processExists(int processId) async {
    if (processId <= 0) return false;
    if (Platform.isWindows) {
      return _WindowsMutexApi.instance.isProcessActive(processId);
    }
    return Directory('/proc/$processId').exists();
  }

  Future<bool> _recordedProcessMatches(Map<String, Object?> child) async {
    final processId = _asInt(child['pid']);
    if (processId <= 0 || !await _processExists(processId)) return false;
    final script =
        '\$p=Get-CimInstance Win32_Process -Filter "ProcessId=$processId"; '
        'if (\$null -ne \$p) { [pscustomobject]@{ executable=\$p.ExecutablePath; commandLine=\$p.CommandLine; startedAt=(Get-Process -Id $processId).StartTime.ToUniversalTime().ToString("o") } | ConvertTo-Json -Compress }';
    final result = await _run(
      'powershell.exe',
      ['-NoLogo', '-NoProfile', '-NonInteractive', '-Command', script],
      timeout: const Duration(seconds: 8),
      allowMissing: true,
      track: false,
      ignoreOperationDeadline: true,
    );
    if (result.exitCode != 0 || result.stdout.trim().isEmpty) return false;
    try {
      final current = Map<String, dynamic>.from(jsonDecode(result.stdout));
      final recordedExecutable =
          child['executable']?.toString().toLowerCase() ?? '';
      final executable = current['executable']?.toString().toLowerCase() ?? '';
      final commandLine =
          current['commandLine']?.toString().toLowerCase() ?? '';
      final arguments = child['arguments'];
      final firstArgument = arguments is List && arguments.isNotEmpty
          ? arguments.first.toString().toLowerCase()
          : '';
      final recordedStart = DateTime.tryParse(
        child['startedAt']?.toString() ?? '',
      );
      final actualStart = DateTime.tryParse(
        current['startedAt']?.toString() ?? '',
      );
      final startMatches =
          recordedStart != null &&
          actualStart != null &&
          recordedStart.toUtc().difference(actualStart.toUtc()).abs() <=
              const Duration(seconds: 3);
      return startMatches &&
          (executable.endsWith(recordedExecutable) ||
              commandLine.contains(recordedExecutable)) &&
          (firstArgument.isEmpty || commandLine.contains(firstArgument));
    } catch (_) {
      return false;
    }
  }

  void _requireSuccess(ProcessResult result, String code, String message) {
    if (result.exitCode == 0) return;
    throw ControllerFailure(
      code,
      message,
      detail: _bounded('${result.stdout}\n${result.stderr}'),
    );
  }

  Map<String, Object?> _processWarning(String code, ProcessResult result) => {
    'code': code,
    'exitCode': result.exitCode,
    'detail': _bounded('${result.stdout}\n${result.stderr}'),
  };

  String _bounded(String value) {
    final trimmed = value.trim();
    return trimmed.length <= 2000
        ? trimmed
        : trimmed.substring(trimmed.length - 2000);
  }

  Future<void> _ensureDirectories() async {
    await paths.machineStateDirectory.create(recursive: true);
    await paths.userPreferenceDirectory.create(recursive: true);
  }

  Future<String> _readDesiredState() async {
    final value = await _readJson(paths.preferenceFile);
    return value?['desiredState'] == 'on' ? 'on' : 'off';
  }

  Future<void> _writeDesiredState(String desiredState) async {
    await _atomicWrite(paths.preferenceFile, {
      'schemaVersion': _schemaVersion,
      'desiredState': desiredState,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<Map<String, dynamic>?> _readJson(File file) async {
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeState(Map<String, Object?> payload) =>
      _atomicWrite(paths.stateFile, payload);

  Future<void> _writeHealthState(Map<String, Object?> components) async {
    final mutex = WindowsOperationMutex(
      r'Local\ReachyMiniBackendControllerHealth',
    );
    final acquisition = await mutex.tryAcquire();
    if (!acquisition.acquired) return;
    try {
      await _atomicWrite(paths.healthFile, {
        'schemaVersion': _schemaVersion,
        'observedAt': _now().toUtc().toIso8601String(),
        'components': {'edge': _asMap(components['edge'])},
      });
    } finally {
      await mutex.release();
    }
  }

  Future<void> _atomicWrite(File target, Map<String, Object?> payload) async {
    await target.parent.create(recursive: true);
    final temporary = File(
      '${target.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await temporary.writeAsString(jsonEncode(payload), flush: true);
    if (!Platform.isWindows) {
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      return;
    }

    const moveFileReplaceExisting = 0x00000001;
    const moveFileWriteThrough = 0x00000008;
    final api = _WindowsMutexApi.instance;
    final sourcePointer = api.allocateWide(temporary.path);
    final targetPointer = api.allocateWide(target.path);
    var lastError = 0;
    try {
      // A status reader can briefly hold the old JSON file without delete
      // sharing. MoveFileEx keeps the old complete file visible until the
      // replacement succeeds; bounded retries absorb that normal Windows
      // sharing window without deleting the authoritative state first.
      for (var attempt = 0; attempt < 20; attempt += 1) {
        if (api.moveFileEx(
              sourcePointer,
              targetPointer,
              moveFileReplaceExisting | moveFileWriteThrough,
            ) !=
            0) {
          return;
        }
        lastError = api.lastError();
        if (attempt < 19) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
    } finally {
      api.free(sourcePointer.cast<Void>());
      api.free(targetPointer.cast<Void>());
      if (await temporary.exists()) {
        try {
          await temporary.delete();
        } catch (_) {
          // The structured failure below retains the path and Win32 error.
        }
      }
    }
    throw ControllerFailure(
      'backend_state_write_failed',
      'Windows could not atomically replace controller state.',
      detail: jsonEncode({'path': target.path, 'win32': lastError}),
      persist: false,
    );
  }

  Map<String, Object?>? _asMap(Object? value) {
    if (value is Map<String, Object?>) return value;
    if (value is Map) return Map<String, Object?>.from(value);
    return null;
  }

  int _asInt(Object? value) =>
      value is int ? value : int.tryParse('$value') ?? 0;
}

Map<String, Object?> applyEdgeHealthHysteresis(
  Map<String, Object?> components,
  Map<String, Object?>? persisted, {
  DateTime? observedAt,
}) {
  Map<String, Object?>? record(Object? value) {
    if (value is Map<String, Object?>) return value;
    if (value is Map) return Map<String, Object?>.from(value);
    return null;
  }

  int integer(Object? value) =>
      value is int ? value : int.tryParse('$value') ?? 0;

  final edge = Map<String, Object?>.from(
    record(components['edge']) ?? const {},
  );
  final serviceRunning = edge['serviceState'] == 'running';
  final apiHealthy = edge['apiHealthy'] == true;
  final now = (observedAt ?? DateTime.now()).toUtc();
  final previousEdge = record(record(persisted?['components'])?['edge']);

  if (!serviceRunning) {
    edge.addAll({
      'healthState': 'offline',
      'consecutiveFailures': 0,
      'firstFailureAt': null,
      'lastApiSuccessAt': previousEdge?['lastApiSuccessAt'],
    });
  } else if (apiHealthy) {
    edge.addAll({
      'healthState': 'running',
      'consecutiveFailures': 0,
      'firstFailureAt': null,
      'lastApiSuccessAt': now.toIso8601String(),
    });
  } else {
    final failures = integer(previousEdge?['consecutiveFailures']) + 1;
    final previousFirstFailure = DateTime.tryParse(
      previousEdge?['firstFailureAt']?.toString() ?? '',
    );
    final firstFailure = previousFirstFailure ?? now;
    final failureAge = now.difference(firstFailure.toUtc());
    final sustained =
        failures >= 3 && failureAge >= const Duration(seconds: 15);
    edge.addAll({
      'healthState': sustained ? 'partial' : 'degraded',
      'consecutiveFailures': failures,
      'firstFailureAt': firstFailure.toIso8601String(),
      'lastApiSuccessAt': previousEdge?['lastApiSuccessAt'],
    });
  }

  return {...components, 'edge': edge};
}

String? windowsRouteLocalIpv4ForTest(String target) => Platform.isWindows
    ? _WindowsNetworkApi.instance.routeLocalIpv4(target)
    : null;

class MutexAcquisition {
  const MutexAcquisition({required this.acquired, this.abandoned = false});

  final bool acquired;
  final bool abandoned;
}

abstract interface class OperationMutex {
  Future<MutexAcquisition> tryAcquire();

  Future<void> release();
}

class WindowsOperationMutex implements OperationMutex {
  WindowsOperationMutex(this.name);

  static const _waitObject0 = 0x00000000;
  static const _waitAbandoned = 0x00000080;
  static const _waitTimeout = 0x00000102;
  final String name;
  int _handle = 0;
  static bool _fallbackHeld = false;

  @override
  Future<MutexAcquisition> tryAcquire() async {
    if (!Platform.isWindows) {
      if (_fallbackHeld) return const MutexAcquisition(acquired: false);
      _fallbackHeld = true;
      return const MutexAcquisition(acquired: true);
    }
    final api = _WindowsMutexApi.instance;
    final namePointer = api.allocateWide(name);
    try {
      final handle = api.createMutex(nullptr, 0, namePointer);
      if (handle == 0) {
        throw ControllerFailure(
          'backend_operation_mutex_unavailable',
          'Windows could not create the backend operation mutex.',
          detail: 'win32=${api.lastError()}',
          persist: false,
        );
      }
      final wait = api.waitForSingleObject(handle, 0);
      if (wait == _waitTimeout) {
        api.closeHandle(handle);
        return const MutexAcquisition(acquired: false);
      }
      if (wait != _waitObject0 && wait != _waitAbandoned) {
        api.closeHandle(handle);
        throw ControllerFailure(
          'backend_operation_mutex_unavailable',
          'Windows could not acquire the backend operation mutex.',
          detail: 'wait=$wait win32=${api.lastError()}',
          persist: false,
        );
      }
      _handle = handle;
      return MutexAcquisition(
        acquired: true,
        abandoned: wait == _waitAbandoned,
      );
    } finally {
      api.free(namePointer.cast<Void>());
    }
  }

  @override
  Future<void> release() async {
    if (!Platform.isWindows) {
      _fallbackHeld = false;
      return;
    }
    final handle = _handle;
    _handle = 0;
    if (handle == 0) return;
    final api = _WindowsMutexApi.instance;
    api.releaseMutex(handle);
    api.closeHandle(handle);
  }
}

typedef _CreateMutexNative =
    IntPtr Function(Pointer<Void>, Int32, Pointer<Uint16>);
typedef _CreateMutexDart = int Function(Pointer<Void>, int, Pointer<Uint16>);
typedef _WaitNative = Uint32 Function(IntPtr, Uint32);
typedef _WaitDart = int Function(int, int);
typedef _HandleNative = Int32 Function(IntPtr);
typedef _HandleDart = int Function(int);
typedef _LastErrorNative = Uint32 Function();
typedef _LastErrorDart = int Function();
typedef _OpenProcessNative = IntPtr Function(Uint32, Int32, Uint32);
typedef _OpenProcessDart = int Function(int, int, int);
typedef _GetExitCodeProcessNative = Int32 Function(IntPtr, Pointer<Uint32>);
typedef _GetExitCodeProcessDart = int Function(int, Pointer<Uint32>);
typedef _CreateSnapshotNative = IntPtr Function(Uint32, Uint32);
typedef _CreateSnapshotDart = int Function(int, int);
typedef _ProcessEntryNative = Int32 Function(IntPtr, Pointer<_ProcessEntry32W>);
typedef _ProcessEntryDart = int Function(int, Pointer<_ProcessEntry32W>);
typedef _TerminateProcessNative = Int32 Function(IntPtr, Uint32);
typedef _TerminateProcessDart = int Function(int, int);
typedef _MoveFileExNative =
    Int32 Function(Pointer<Uint16>, Pointer<Uint16>, Uint32);
typedef _MoveFileExDart = int Function(Pointer<Uint16>, Pointer<Uint16>, int);
typedef _MallocNative = Pointer<Void> Function(IntPtr);
typedef _MallocDart = Pointer<Void> Function(int);
typedef _FreeNative = Void Function(Pointer<Void>);
typedef _FreeDart = void Function(Pointer<Void>);

class _WindowsMutexApi {
  _WindowsMutexApi._()
    : createMutex = DynamicLibrary.open(
        'kernel32.dll',
      ).lookupFunction<_CreateMutexNative, _CreateMutexDart>('CreateMutexW'),
      waitForSingleObject = DynamicLibrary.open(
        'kernel32.dll',
      ).lookupFunction<_WaitNative, _WaitDart>('WaitForSingleObject'),
      releaseMutex = DynamicLibrary.open(
        'kernel32.dll',
      ).lookupFunction<_HandleNative, _HandleDart>('ReleaseMutex'),
      closeHandle = DynamicLibrary.open(
        'kernel32.dll',
      ).lookupFunction<_HandleNative, _HandleDart>('CloseHandle'),
      lastError = DynamicLibrary.open(
        'kernel32.dll',
      ).lookupFunction<_LastErrorNative, _LastErrorDart>('GetLastError'),
      openProcess = DynamicLibrary.open(
        'kernel32.dll',
      ).lookupFunction<_OpenProcessNative, _OpenProcessDart>('OpenProcess'),
      getExitCodeProcess = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<_GetExitCodeProcessNative, _GetExitCodeProcessDart>(
            'GetExitCodeProcess',
          ),
      createToolhelp32Snapshot = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<_CreateSnapshotNative, _CreateSnapshotDart>(
            'CreateToolhelp32Snapshot',
          ),
      process32First = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<_ProcessEntryNative, _ProcessEntryDart>(
            'Process32FirstW',
          ),
      process32Next = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<_ProcessEntryNative, _ProcessEntryDart>(
            'Process32NextW',
          ),
      terminateProcess = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<_TerminateProcessNative, _TerminateProcessDart>(
            'TerminateProcess',
          ),
      moveFileEx = DynamicLibrary.open(
        'kernel32.dll',
      ).lookupFunction<_MoveFileExNative, _MoveFileExDart>('MoveFileExW'),
      malloc = DynamicLibrary.open(
        'msvcrt.dll',
      ).lookupFunction<_MallocNative, _MallocDart>('malloc'),
      free = DynamicLibrary.open(
        'msvcrt.dll',
      ).lookupFunction<_FreeNative, _FreeDart>('free');

  static final instance = _WindowsMutexApi._();
  final _CreateMutexDart createMutex;
  final _WaitDart waitForSingleObject;
  final _HandleDart releaseMutex;
  final _HandleDart closeHandle;
  final _LastErrorDart lastError;
  final _OpenProcessDart openProcess;
  final _GetExitCodeProcessDart getExitCodeProcess;
  final _CreateSnapshotDart createToolhelp32Snapshot;
  final _ProcessEntryDart process32First;
  final _ProcessEntryDart process32Next;
  final _TerminateProcessDart terminateProcess;
  final _MoveFileExDart moveFileEx;
  final _MallocDart malloc;
  final _FreeDart free;

  Pointer<Uint16> allocateWide(String value) {
    final units = value.codeUnits;
    final pointer = malloc((units.length + 1) * 2).cast<Uint16>();
    if (pointer == nullptr) throw StateError('malloc failed');
    final target = pointer.asTypedList(units.length + 1);
    target.setAll(0, units);
    target[units.length] = 0;
    return pointer;
  }

  bool isProcessActive(int processId) {
    const processQueryLimitedInformation = 0x1000;
    const stillActive = 259;
    final handle = openProcess(processQueryLimitedInformation, 0, processId);
    if (handle == 0) return false;
    final exitCode = malloc(4).cast<Uint32>();
    if (exitCode == nullptr) {
      closeHandle(handle);
      return false;
    }
    try {
      return getExitCodeProcess(handle, exitCode) != 0 &&
          exitCode.value == stillActive;
    } finally {
      free(exitCode.cast<Void>());
      closeHandle(handle);
    }
  }

  bool terminateProcessTree(int rootProcessId) {
    const th32csSnapProcess = 0x00000002;
    const processTerminate = 0x0001;
    const processQueryLimitedInformation = 0x1000;
    final snapshot = createToolhelp32Snapshot(th32csSnapProcess, 0);
    if (snapshot == -1 || snapshot == 0) return false;
    final entry = malloc(sizeOf<_ProcessEntry32W>()).cast<_ProcessEntry32W>();
    if (entry == nullptr) {
      closeHandle(snapshot);
      return false;
    }
    final parents = <int, int>{};
    try {
      entry.ref.dwSize = sizeOf<_ProcessEntry32W>();
      var hasEntry = process32First(snapshot, entry) != 0;
      while (hasEntry) {
        parents[entry.ref.processId] = entry.ref.parentProcessId;
        entry.ref.dwSize = sizeOf<_ProcessEntry32W>();
        hasEntry = process32Next(snapshot, entry) != 0;
      }
    } finally {
      free(entry.cast<Void>());
      closeHandle(snapshot);
    }
    final ordered = <int>[];
    void addTree(int parent) {
      for (final child
          in parents.entries
              .where((item) => item.value == parent)
              .map((item) => item.key)
              .toList(growable: false)) {
        addTree(child);
      }
      ordered.add(parent);
    }

    addTree(rootProcessId);
    var success = true;
    for (final processId in ordered) {
      final handle = openProcess(
        processTerminate | processQueryLimitedInformation,
        0,
        processId,
      );
      if (handle == 0) {
        if (isProcessActive(processId)) success = false;
        continue;
      }
      try {
        if (terminateProcess(handle, 1) == 0 && isProcessActive(processId)) {
          success = false;
        }
      } finally {
        closeHandle(handle);
      }
    }
    return success;
  }
}

typedef _WsaStartupNative = Int32 Function(Uint16, Pointer<Void>);
typedef _WsaStartupDart = int Function(int, Pointer<Void>);
typedef _WsaCleanupNative = Int32 Function();
typedef _WsaCleanupDart = int Function();
typedef _SocketNative = IntPtr Function(Int32, Int32, Int32);
typedef _SocketDart = int Function(int, int, int);
typedef _SocketAddressNative = Int32 Function(IntPtr, Pointer<Void>, Int32);
typedef _SocketAddressDart = int Function(int, Pointer<Void>, int);
typedef _GetSocketNameNative =
    Int32 Function(IntPtr, Pointer<Void>, Pointer<Int32>);
typedef _GetSocketNameDart = int Function(int, Pointer<Void>, Pointer<Int32>);
typedef _CloseSocketNative = Int32 Function(IntPtr);
typedef _CloseSocketDart = int Function(int);

class _WindowsNetworkApi {
  _WindowsNetworkApi._()
    : startup = DynamicLibrary.open(
        'ws2_32.dll',
      ).lookupFunction<_WsaStartupNative, _WsaStartupDart>('WSAStartup'),
      cleanup = DynamicLibrary.open(
        'ws2_32.dll',
      ).lookupFunction<_WsaCleanupNative, _WsaCleanupDart>('WSACleanup'),
      createSocket = DynamicLibrary.open(
        'ws2_32.dll',
      ).lookupFunction<_SocketNative, _SocketDart>('socket'),
      connectSocket = DynamicLibrary.open(
        'ws2_32.dll',
      ).lookupFunction<_SocketAddressNative, _SocketAddressDart>('connect'),
      getSocketName = DynamicLibrary.open(
        'ws2_32.dll',
      ).lookupFunction<_GetSocketNameNative, _GetSocketNameDart>('getsockname'),
      closeSocket = DynamicLibrary.open(
        'ws2_32.dll',
      ).lookupFunction<_CloseSocketNative, _CloseSocketDart>('closesocket');

  static final instance = _WindowsNetworkApi._();
  final _WsaStartupDart startup;
  final _WsaCleanupDart cleanup;
  final _SocketDart createSocket;
  final _SocketAddressDart connectSocket;
  final _GetSocketNameDart getSocketName;
  final _CloseSocketDart closeSocket;

  String? routeLocalIpv4(String target) {
    final parts = target.split('.').map(int.tryParse).toList(growable: false);
    if (parts.length != 4 || parts.any((part) => part == null)) return null;
    final allocator = _WindowsMutexApi.instance;
    final wsaData = allocator.malloc(512);
    if (wsaData == nullptr) return null;
    var started = false;
    var socketHandle = -1;
    try {
      if (startup(0x0202, wsaData) != 0) return null;
      started = true;
      const afInet = 2;
      const socketDatagram = 2;
      const udpProtocol = 17;
      socketHandle = createSocket(afInet, socketDatagram, udpProtocol);
      if (socketHandle == -1) return null;
      final remote = allocator.malloc(16).cast<Uint8>();
      final local = allocator.malloc(16).cast<Uint8>();
      final localLength = allocator.malloc(4).cast<Int32>();
      if (remote == nullptr || local == nullptr || localLength == nullptr) {
        if (remote != nullptr) allocator.free(remote.cast<Void>());
        if (local != nullptr) allocator.free(local.cast<Void>());
        if (localLength != nullptr) allocator.free(localLength.cast<Void>());
        return null;
      }
      try {
        remote.asTypedList(16).fillRange(0, 16, 0);
        local.asTypedList(16).fillRange(0, 16, 0);
        remote[0] = afInet;
        remote[1] = 0;
        const targetPort = 8000;
        remote[2] = targetPort >> 8;
        remote[3] = targetPort & 0xff;
        for (var index = 0; index < 4; index += 1) {
          remote[4 + index] = parts[index]!;
        }
        if (connectSocket(socketHandle, remote.cast<Void>(), 16) != 0) {
          return null;
        }
        localLength.value = 16;
        if (getSocketName(socketHandle, local.cast<Void>(), localLength) != 0) {
          return null;
        }
        return [local[4], local[5], local[6], local[7]].join('.');
      } finally {
        allocator.free(remote.cast<Void>());
        allocator.free(local.cast<Void>());
        allocator.free(localLength.cast<Void>());
      }
    } finally {
      if (socketHandle != -1) closeSocket(socketHandle);
      if (started) cleanup();
      allocator.free(wsaData);
    }
  }
}

final class _ProcessEntry32W extends Struct {
  @Uint32()
  external int dwSize;

  @Uint32()
  external int cntUsage;

  @Uint32()
  external int processId;

  @IntPtr()
  external int defaultHeapId;

  @Uint32()
  external int moduleId;

  @Uint32()
  external int threadCount;

  @Uint32()
  external int parentProcessId;

  @Int32()
  external int basePriority;

  @Uint32()
  external int flags;

  @Array(260)
  external Array<Uint16> executableFile;
}

class ControllerFailure implements Exception {
  ControllerFailure(
    this.code,
    this.message, {
    this.detail,
    this.persist = true,
  });

  final String code;
  final String message;
  final String? detail;
  final bool persist;

  @override
  String toString() => '$code: $message${detail == null ? '' : ' ($detail)'}';
}
