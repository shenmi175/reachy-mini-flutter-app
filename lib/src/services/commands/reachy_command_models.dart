import '../../core/config/app_config.dart';
import '../../core/result/api_result.dart';

enum ReachyCommandId {
  stopAll('safety.stop_all'),
  daemonStart('daemon.start'),
  daemonRestart('daemon.restart'),
  agentRestart('agent.restart'),
  deepStandby('robot.deep_standby'),
  resume('robot.resume'),
  motorsEnable('motors.enable'),
  motorsDisable('motors.disable'),
  audioReadOutputVolume('audio.read_output_volume'),
  audioSetOutputVolume('audio.set_output_volume'),
  audioSetMicrophoneVolume('audio.set_microphone_volume'),
  audioRouteDefault('audio.route_default'),
  audioRepairRestartUserAudio('audio.repair_restart_user_audio'),
  bluetoothPairingStart('bluetooth.pairing_start'),
  bluetoothPairingStop('bluetooth.pairing_stop'),
  bluetoothDeviceTrust('bluetooth.device_trust'),
  bluetoothDeviceConnect('bluetooth.device_connect'),
  bluetoothDeviceDisconnect('bluetooth.device_disconnect'),
  bluetoothDeviceForget('bluetooth.device_forget'),
  mediaBluetoothAudioStart('media.bluetooth_audio.start'),
  mediaBluetoothAudioStop('media.bluetooth_audio.stop'),
  mediaBluetoothAudioStatus('media.bluetooth_audio.status'),
  mediaCameraRuntimeStart('media.camera_runtime.start'),
  mediaCameraRuntimeStop('media.camera_runtime.stop'),
  mediaCameraRuntimeStatus('media.camera_runtime.status'),
  mediaWebRtcPttStart('media.webrtc_ptt.start'),
  mediaWebRtcPttStop('media.webrtc_ptt.stop'),
  mediaClearIncomingAudio('media.clear_incoming_audio'),
  mediaAudioMixerClear('media.audio_mixer.clear');

  const ReachyCommandId(this.value);

  final String value;
}

enum BluetoothAudioSourceAction {
  start,
  stop,
  status;

  ReachyCommandId get commandId {
    return switch (this) {
      BluetoothAudioSourceAction.start =>
        ReachyCommandId.mediaBluetoothAudioStart,
      BluetoothAudioSourceAction.stop =>
        ReachyCommandId.mediaBluetoothAudioStop,
      BluetoothAudioSourceAction.status =>
        ReachyCommandId.mediaBluetoothAudioStatus,
    };
  }
}

enum AudioVolumeTarget {
  output,
  microphone;

  ReachyCommandId get commandId {
    return switch (this) {
      AudioVolumeTarget.output => ReachyCommandId.audioSetOutputVolume,
      AudioVolumeTarget.microphone => ReachyCommandId.audioSetMicrophoneVolume,
    };
  }
}

enum BluetoothDeviceAction {
  trust,
  connect,
  disconnect,
  forget;

  ReachyCommandId get commandId {
    return switch (this) {
      BluetoothDeviceAction.trust => ReachyCommandId.bluetoothDeviceTrust,
      BluetoothDeviceAction.connect => ReachyCommandId.bluetoothDeviceConnect,
      BluetoothDeviceAction.disconnect =>
        ReachyCommandId.bluetoothDeviceDisconnect,
      BluetoothDeviceAction.forget => ReachyCommandId.bluetoothDeviceForget,
    };
  }
}

enum ReachyMotorMode {
  enabled,
  disabled;

  ReachyCommandId get commandId {
    return switch (this) {
      ReachyMotorMode.enabled => ReachyCommandId.motorsEnable,
      ReachyMotorMode.disabled => ReachyCommandId.motorsDisable,
    };
  }
}

class AudioRouteCommandParams {
  const AudioRouteCommandParams({required this.routeId});

  final String routeId;

  Map<String, Object?> toJson() {
    return {'routeId': routeId.trim()};
  }
}

class AudioVolumeCommandParams {
  const AudioVolumeCommandParams({required this.target, required this.volume});

  final AudioVolumeTarget target;
  final int volume;

  Map<String, Object?> toJson() {
    return {'volume': volume.clamp(0, 100)};
  }
}

class BluetoothPairingParams {
  const BluetoothPairingParams({this.durationSeconds = 120});

  final int durationSeconds;

  Map<String, Object?> toJson() {
    return {'durationSeconds': durationSeconds.clamp(10, 300)};
  }
}

class BluetoothDeviceCommandParams {
  const BluetoothDeviceCommandParams({
    required this.action,
    required this.address,
  });

  final BluetoothDeviceAction action;
  final String address;

  Map<String, Object?> toJson() {
    return {'address': address.trim()};
  }
}

class BluetoothAudioSourceCommandParams {
  const BluetoothAudioSourceCommandParams({this.address});

  final String? address;

  Map<String, Object?> toJson() {
    return {
      if (address != null && address!.trim().isNotEmpty)
        'address': address!.trim(),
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
    this.requestId,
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
  final String? requestId;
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

ReachyCommandRequest buildDaemonRestartCommand() {
  return const ReachyCommandRequest(commandId: ReachyCommandId.daemonRestart);
}

ReachyCommandRequest buildAgentRestartCommand() {
  return const ReachyCommandRequest(commandId: ReachyCommandId.agentRestart);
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

ReachyCommandRequest buildAudioRouteCommand(String routeId) {
  final params = AudioRouteCommandParams(routeId: routeId);
  return ReachyCommandRequest(
    commandId: ReachyCommandId.audioRouteDefault,
    params: params.toJson(),
  );
}

ReachyCommandRequest buildAudioRepairCommand(ReachyCommandId commandId) {
  assert(commandId == ReachyCommandId.audioRepairRestartUserAudio);
  return ReachyCommandRequest(commandId: commandId);
}

ReachyCommandRequest buildAudioVolumeCommand(
  AudioVolumeTarget target,
  int volume,
) {
  final params = AudioVolumeCommandParams(target: target, volume: volume);
  return ReachyCommandRequest(
    commandId: target.commandId,
    params: params.toJson(),
  );
}

ReachyCommandRequest buildBluetoothPairingCommand({
  required bool active,
  int durationSeconds = 120,
}) {
  return ReachyCommandRequest(
    commandId: active
        ? ReachyCommandId.bluetoothPairingStart
        : ReachyCommandId.bluetoothPairingStop,
    params: active
        ? BluetoothPairingParams(durationSeconds: durationSeconds).toJson()
        : const <String, Object?>{},
  );
}

ReachyCommandRequest buildBluetoothDeviceCommand(
  BluetoothDeviceAction action,
  String address,
) {
  final params = BluetoothDeviceCommandParams(action: action, address: address);
  return ReachyCommandRequest(
    commandId: action.commandId,
    params: params.toJson(),
  );
}

ReachyCommandRequest buildBluetoothAudioSourceCommand(
  BluetoothAudioSourceAction action, {
  String? address,
}) {
  final params = BluetoothAudioSourceCommandParams(address: address);
  return ReachyCommandRequest(
    commandId: action.commandId,
    params:
        action == BluetoothAudioSourceAction.stop ||
            action == BluetoothAudioSourceAction.status
        ? const <String, Object?>{}
        : params.toJson(),
  );
}

ReachyCommandRequest buildClearAudioMixerCommand() {
  return const ReachyCommandRequest(
    commandId: ReachyCommandId.mediaAudioMixerClear,
  );
}

ReachyCommandRequest buildClearIncomingAudioCommand() {
  return const ReachyCommandRequest(
    commandId: ReachyCommandId.mediaClearIncomingAudio,
  );
}

ReachyCommandRequest buildCameraRuntimeCommand({required bool active}) {
  return ReachyCommandRequest(
    commandId: active
        ? ReachyCommandId.mediaCameraRuntimeStart
        : ReachyCommandId.mediaCameraRuntimeStop,
  );
}

ReachyCommandRequest buildWebRtcPttCommand({required bool active}) {
  return ReachyCommandRequest(
    commandId: active
        ? ReachyCommandId.mediaWebRtcPttStart
        : ReachyCommandId.mediaWebRtcPttStop,
  );
}

ReachyCommandResult commandResultFromApi(
  ReachyCommandRequest command,
  ApiResult<Object?> result,
) {
  final payload = _record(result.data);
  final envelopeData = _record(payload?['data']);
  final payloadError = _record(payload?['error']);
  final errorDetail = _record(payloadError?['detail']);
  final errorData = _record(errorDetail?['data']);
  final commandPayload = envelopeData ?? payload;
  final commandData = _record(commandPayload?['data']);
  final payloadOk = _bool(payload, const ['ok', 'success']);
  final commandOk = result.ok && payloadOk != false && payloadError == null;
  final failureMessage =
      _string(errorData, const ['message', 'error', 'detail']) ??
      _string(commandData, const ['message', 'error', 'detail']) ??
      _string(commandPayload, const ['message', 'error', 'detail']) ??
      _string(payloadError, const ['message', 'detail']) ??
      _string(commandData, const ['error', 'message', 'detail']) ??
      _string(commandPayload, const ['error', 'message', 'detail']) ??
      result.error ??
      (result.status == null ? 'command failed' : 'HTTP ${result.status}');

  return ReachyCommandResult(
    ok: commandOk,
    commandId:
        _string(commandPayload, const ['commandId', 'command_id', 'id']) ??
        _string(errorDetail, const ['commandId', 'command_id', 'id']) ??
        command.id,
    message: _string(commandPayload, const ['message', 'detail', 'status']),
    requestId:
        _string(commandPayload, const ['requestId', 'request_id']) ??
        _string(errorDetail, const ['requestId', 'request_id']),
    data: commandPayload?['data'] ?? errorData ?? commandPayload ?? result.data,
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
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num || value is bool) return value.toString();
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
