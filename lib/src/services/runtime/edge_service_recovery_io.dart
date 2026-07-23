import 'dart:convert';
import 'dart:io';

import 'edge_service_recovery.dart';
import 'edge_service_recovery_stub.dart';

typedef EdgeProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

EdgeServiceRecovery createPlatformEdgeServiceRecovery({
  required String serviceName,
}) {
  if (!Platform.isWindows) return const UnsupportedEdgeServiceRecovery();
  return WindowsBackendControllerRecovery();
}

class WindowsBackendControllerRecovery implements EdgeServiceRecovery {
  WindowsBackendControllerRecovery({
    EdgeProcessRunner? processRunner,
    this.controllerPath,
  }) : _processRunner = processRunner ?? _runProcess,
       assert(controllerPath == null || controllerPath != '');

  final EdgeProcessRunner _processRunner;
  final String? controllerPath;

  @override
  bool get supported => true;

  @override
  Future<BackendControllerSnapshot> status() async {
    final result = await _invoke(const ['status', '--json']);
    return BackendControllerSnapshot.fromJson(_decodeLastJson(result));
  }

  @override
  Future<EdgeServiceStartResult> startService() async {
    return _operation(const ['start', '--json-lines']);
  }

  @override
  Future<EdgeServiceStartResult> stopService({
    bool allowRecordingStop = false,
    bool force = false,
  }) async {
    return _operation([
      'stop',
      '--json-lines',
      if (allowRecordingStop) '--allow-recording-stop',
      if (force) '--force',
    ]);
  }

  @override
  Future<EdgeServiceStartResult> restartService({
    bool allowRecordingStop = false,
  }) async {
    return _operation([
      'restart',
      '--json-lines',
      if (allowRecordingStop) '--allow-recording-stop',
    ]);
  }

  @override
  Future<EdgeServiceStartResult> retryFromStage(String stage) {
    return _operation(['retry-from', '--json-lines', '--stage', stage]);
  }

  @override
  Future<EdgeServiceStartResult> repairStartupPolicy() async {
    return _operation(const ['repair-startup-policy', '--json-lines']);
  }

  Future<EdgeServiceStartResult> _operation(List<String> arguments) async {
    try {
      final result = await _invoke(arguments);
      final payload = _decodeLastJson(result);
      final snapshot = BackendControllerSnapshot.fromJson(payload);
      final attached = snapshot.operation?.attached == true;
      final acceptedIncomplete =
          result.exitCode == 0 && snapshot.accepted && !snapshot.completed;
      final ok =
          acceptedIncomplete ||
          (result.exitCode == 0 &&
              (snapshot.actualState == 'running' ||
                  snapshot.actualState == 'off'));
      return EdgeServiceStartResult(
        ok: ok,
        code: acceptedIncomplete
            ? 'backend_operation_attached'
            : ok
            ? snapshot.actualState == 'running'
                  ? 'backend_online'
                  : 'backend_offline'
            : snapshot.errorCode ?? 'backend_operation_failed',
        message: acceptedIncomplete
            ? 'Waiting for the existing backend recovery operation.'
            : ok
            ? snapshot.actualState == 'running'
                  ? 'The computer backend is online.'
                  : 'The computer backend is stopped.'
            : snapshot.errorMessage ?? 'The computer backend operation failed.',
        detail: snapshot.errorDetail,
        completed: !acceptedIncomplete,
        operationId: snapshot.operation?.id ?? snapshot.operationId,
        attached: attached,
      );
    } on ProcessException catch (error) {
      return EdgeServiceStartResult(
        ok: false,
        code: 'backend_controller_unavailable',
        message: 'ReachyBackendController.exe is unavailable.',
        detail: error.message,
      );
    } catch (error) {
      return EdgeServiceStartResult(
        ok: false,
        code: 'backend_controller_invalid_response',
        message: 'The backend controller returned an invalid response.',
        detail: error.toString(),
      );
    }
  }

  Future<ProcessResult> _invoke(List<String> arguments) async {
    final executable = controllerPath ?? _discoverControllerPath();
    return _processRunner(executable, arguments);
  }

  String _discoverControllerPath() {
    final configured = Platform.environment['REACHY_BACKEND_CONTROLLER'];
    if (configured != null && configured.trim().isNotEmpty) return configured;
    final executableDirectory = File(Platform.resolvedExecutable).parent;
    final candidates = <File>[
      File(
        '${executableDirectory.path}${Platform.pathSeparator}ReachyBackendController.exe',
      ),
      File(
        '${Directory.current.path}${Platform.pathSeparator}.reachy-edge${Platform.pathSeparator}controller${Platform.pathSeparator}ReachyBackendController.exe',
      ),
    ];
    for (final candidate in candidates) {
      if (candidate.existsSync()) return candidate.path;
    }
    throw ProcessException(
      'ReachyBackendController.exe',
      const [],
      'Run tools/reachy.ps1 setup to install the backend controller.',
    );
  }

  Map<String, Object?> _decodeLastJson(ProcessResult result) {
    final lines = const LineSplitter()
        .convert('${result.stdout}')
        .map((line) => line.trim())
        .where((line) => line.startsWith('{') && line.endsWith('}'))
        .toList(growable: false);
    if (lines.isEmpty) {
      throw FormatException(
        'No JSON response (exit ${result.exitCode}): ${result.stderr}',
      );
    }
    final decoded = jsonDecode(lines.last);
    if (decoded is! Map) {
      throw const FormatException('Controller JSON is not an object.');
    }
    return Map<String, Object?>.from(decoded);
  }

  static Future<ProcessResult> _runProcess(
    String executable,
    List<String> arguments,
  ) {
    return Process.run(
      executable,
      arguments,
      runInShell: false,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  }
}
