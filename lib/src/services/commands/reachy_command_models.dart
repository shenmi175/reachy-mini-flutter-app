import '../../core/config/app_config.dart';
import '../../core/result/api_result.dart';

enum ReachyCommandId {
  stopAll('safety.stop_all'),
  daemonStart('daemon.start'),
  deepStandby('robot.deep_standby'),
  resume('robot.resume'),
  motorsEnable('motors.enable'),
  motorsGravityCompensation('motors.gravity_compensation'),
  motorsDisable('motors.disable');

  const ReachyCommandId(this.value);

  final String value;
}

enum ReachyMotorMode {
  enabled,
  gravityCompensation,
  disabled;

  ReachyCommandId get commandId {
    return switch (this) {
      ReachyMotorMode.enabled => ReachyCommandId.motorsEnable,
      ReachyMotorMode.gravityCompensation =>
        ReachyCommandId.motorsGravityCompensation,
      ReachyMotorMode.disabled => ReachyCommandId.motorsDisable,
    };
  }
}

class SleepPolicyParams {
  const SleepPolicyParams({
    required this.stopCurrentApp,
    required this.stopAppNames,
    required this.stopTestbench,
    required this.stopProcessPatterns,
    this.currentAppName,
  });

  final bool stopCurrentApp;
  final List<String> stopAppNames;
  final bool stopTestbench;
  final List<String> stopProcessPatterns;
  final String? currentAppName;

  Map<String, Object?> toJson() {
    return {
      'stopCurrentApp': stopCurrentApp,
      'stopAppNames': stopAppNames,
      'stopTestbench': stopTestbench,
      'stopProcessPatterns': stopProcessPatterns,
      if (currentAppName != null && currentAppName!.trim().isNotEmpty)
        'currentAppName': currentAppName!.trim(),
    };
  }
}

class ReachyCommandRequest {
  const ReachyCommandRequest({
    required this.commandId,
    this.params = const <String, Object?>{},
  });

  final ReachyCommandId commandId;
  final Map<String, Object?> params;

  String get id => commandId.value;

  Map<String, Object?> toJson() {
    return {'id': id, 'params': params};
  }
}

class ReachyCommandResult {
  const ReachyCommandResult({
    required this.ok,
    required this.commandId,
    required this.timestamp,
    required this.latencyMs,
    this.message,
    this.data,
    this.error,
    this.status,
    this.raw,
  });

  final bool ok;
  final String commandId;
  final DateTime timestamp;
  final int latencyMs;
  final String? message;
  final Object? data;
  final String? error;
  final int? status;
  final Object? raw;
}

SleepPolicyParams buildSleepPolicyParams(
  AppConfig config, {
  String? currentAppName,
}) {
  return SleepPolicyParams(
    stopCurrentApp: config.sleepStopCurrentApp,
    stopAppNames: config.sleepStopAppNames,
    stopTestbench: config.sleepStopTestbench,
    stopProcessPatterns: _processPatterns(config.sleepStopProcessPatterns),
    currentAppName: currentAppName,
  );
}

ReachyCommandRequest buildStopAllCommand() {
  return const ReachyCommandRequest(commandId: ReachyCommandId.stopAll);
}

ReachyCommandRequest buildDaemonStartCommand() {
  return const ReachyCommandRequest(commandId: ReachyCommandId.daemonStart);
}

ReachyCommandRequest buildDeepStandbyCommand(SleepPolicyParams params) {
  return ReachyCommandRequest(
    commandId: ReachyCommandId.deepStandby,
    params: params.toJson(),
  );
}

ReachyCommandRequest buildResumeCommand(int outputVolume) {
  return ReachyCommandRequest(
    commandId: ReachyCommandId.resume,
    params: {'outputVolume': outputVolume.clamp(0, 100)},
  );
}

ReachyCommandRequest buildMotorModeCommand(ReachyMotorMode mode) {
  return ReachyCommandRequest(commandId: mode.commandId);
}

ReachyCommandResult commandResultFromApi(
  ReachyCommandRequest command,
  ApiResult<Object?> result,
) {
  final payload = _record(result.data);
  final envelopeData = _record(payload?['data']);
  final payloadError = _record(payload?['error']);
  final commandPayload = envelopeData ?? payload;
  final commandData = _record(commandPayload?['data']);
  final payloadOk = _bool(payload, const ['ok', 'success']);
  final commandOk = result.ok && payloadOk != false && payloadError == null;
  final failureMessage =
      _string(payloadError, const ['message', 'detail']) ??
      _string(commandData, const ['error', 'message', 'detail']) ??
      _string(commandPayload, const ['error', 'message', 'detail']) ??
      result.error ??
      (result.status == null ? 'command failed' : 'HTTP ${result.status}');

  return ReachyCommandResult(
    ok: commandOk,
    commandId:
        _string(commandPayload, const ['commandId', 'command_id', 'id']) ??
        command.id,
    message: _string(commandPayload, const ['message', 'detail', 'status']),
    data: commandPayload?['data'] ?? commandPayload ?? result.data,
    error: commandOk ? null : failureMessage,
    status: result.status,
    latencyMs: result.latencyMs,
    timestamp: result.timestamp,
    raw: result.data,
  );
}

List<String> _processPatterns(String value) {
  return value
      .split(RegExp(r'[\n\r,;]+'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

String? _string(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value == null) continue;
    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return null;
}

bool? _bool(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is bool) return value;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      if (normalized == 'true') return true;
      if (normalized == 'false') return false;
    }
  }
  return null;
}
