import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';

void main() {
  test('command builders use Control Agent command IDs', () {
    expect(buildStopAllCommand().toJson(), {
      'id': 'safety.stop_all',
      'params': <String, Object?>{},
    });
    expect(buildDaemonStartCommand().toJson(), {
      'id': 'daemon.start',
      'params': <String, Object?>{},
    });
    expect(buildDaemonRestartCommand().toJson(), {
      'id': 'daemon.restart',
      'params': <String, Object?>{},
    });
    expect(buildAgentRestartCommand().toJson(), {
      'id': 'agent.restart',
      'params': <String, Object?>{},
    });
    expect(buildResumeCommand(60).toJson(), {
      'id': 'robot.resume',
      'params': {'outputVolume': 60},
    });
    expect(buildMotorModeCommand(ReachyMotorMode.enabled).id, 'motors.enable');
    expect(
      buildMotorModeCommand(ReachyMotorMode.disabled).id,
      'motors.disable',
    );
    expect(buildAudioVolumeCommand(AudioVolumeTarget.output, 150).toJson(), {
      'id': 'audio.set_output_volume',
      'params': {'volume': 100},
    });
    expect(buildAudioVolumeCommand(AudioVolumeTarget.microphone, -2).toJson(), {
      'id': 'audio.set_microphone_volume',
      'params': {'volume': 0},
    });
    expect(buildAudioRouteCommand('  reachy-speaker  ').toJson(), {
      'id': 'audio.route_default',
      'params': {'routeId': 'reachy-speaker'},
    });
    expect(
      buildAudioRepairCommand(
        ReachyCommandId.audioRepairRestartUserAudio,
      ).toJson(),
      {'id': 'audio.repair_restart_user_audio', 'params': <String, Object?>{}},
    );
    expect(
      buildBluetoothPairingCommand(active: true, durationSeconds: 600).toJson(),
      {
        'id': 'bluetooth.pairing_start',
        'params': {'durationSeconds': 300},
      },
    );
    expect(buildBluetoothPairingCommand(active: false).toJson(), {
      'id': 'bluetooth.pairing_stop',
      'params': <String, Object?>{},
    });
    expect(
      buildBluetoothDeviceCommand(
        BluetoothDeviceAction.connect,
        ' 11:22 ',
      ).toJson(),
      {
        'id': 'bluetooth.device_connect',
        'params': {'address': '11:22'},
      },
    );
    expect(
      buildBluetoothAudioSourceCommand(
        BluetoothAudioSourceAction.start,
        address: ' 11:22:33:44:55:66 ',
      ).toJson(),
      {
        'id': 'media.bluetooth_audio.start',
        'params': {'address': '11:22:33:44:55:66'},
      },
    );
    expect(
      buildBluetoothAudioSourceCommand(
        BluetoothAudioSourceAction.stop,
      ).toJson(),
      {'id': 'media.bluetooth_audio.stop', 'params': <String, Object?>{}},
    );
    expect(buildClearAudioMixerCommand().toJson(), {
      'id': 'media.audio_mixer.clear',
      'params': <String, Object?>{},
    });
    expect(buildClearIncomingAudioCommand().toJson(), {
      'id': 'media.clear_incoming_audio',
      'params': <String, Object?>{},
    });
    expect(buildCameraRuntimeCommand(active: true).toJson(), {
      'id': 'media.camera_runtime.start',
      'params': <String, Object?>{},
    });
    expect(buildCameraRuntimeCommand(active: false).toJson(), {
      'id': 'media.camera_runtime.stop',
      'params': <String, Object?>{},
    });
  });

  test('sleep policy defaults match source app defaults', () {
    final params = buildSleepPolicyParams(defaultAppConfig);

    expect(params.toJson(), {
      'stopCurrentApp': true,
      'stopAppNames': ['reachy_mini_testbench'],
      'stopTestbench': true,
      'stopProcessPatterns': <String>[],
    });
  });

  test('deep standby command includes sleep policy params', () {
    final command = buildDeepStandbyCommand(
      const SleepPolicyParams(
        stopCurrentApp: true,
        stopAppNames: ['reachy_mini_testbench'],
        stopTestbench: true,
        stopProcessPatterns: ['python', 'ffmpeg'],
        currentAppName: 'demo',
      ),
    );

    expect(command.toJson(), {
      'id': 'robot.deep_standby',
      'params': {
        'stopCurrentApp': true,
        'stopAppNames': ['reachy_mini_testbench'],
        'stopTestbench': true,
        'stopProcessPatterns': ['python', 'ffmpeg'],
        'currentAppName': 'demo',
      },
    });
  });

  test('command result adapter handles success envelope', () {
    final result = commandResultFromApi(
      buildResumeCommand(60),
      _apiResult(true, {
        'ok': true,
        'data': {
          'commandId': 'robot.resume',
          'requestId': 'req-1',
          'message': 'ok',
          'data': {'resumed': true},
        },
      }),
    );

    expect(result.ok, isTrue);
    expect(result.commandId, 'robot.resume');
    expect(result.requestId, 'req-1');
    expect(result.message, 'ok');
    expect(result.data, {'resumed': true});
  });

  test('command result adapter handles error envelope and HTTP failure', () {
    final envelope = commandResultFromApi(
      buildStopAllCommand(),
      _apiResult(true, {
        'ok': false,
        'error': {'message': 'blocked'},
      }),
    );
    final httpFailure = commandResultFromApi(
      buildStopAllCommand(),
      _apiResult(false, 'offline', status: 503, error: 'offline'),
    );

    expect(envelope.ok, isFalse);
    expect(envelope.error, 'blocked');
    expect(httpFailure.ok, isFalse);
    expect(httpFailure.error, 'offline');
    expect(httpFailure.status, 503);
  });

  test(
    'command result adapter surfaces daemon detail from command failure',
    () {
      final result = commandResultFromApi(
        buildBluetoothAudioSourceCommand(BluetoothAudioSourceAction.start),
        _apiResult(true, {
          'ok': false,
          'error': {
            'code': 'command_failed',
            'message': 'Command failed',
            'detail': {
              'commandId': 'media.bluetooth_audio.start',
              'data': {
                'ok': false,
                'error': 'bluetooth_audio_source_inactive',
                'message':
                    'GstAlsaSrc bluetooth_audio_source streaming stopped',
                'audioMixer': {
                  'lastError':
                      'GstAlsaSrc bluetooth_audio_source streaming stopped',
                },
              },
            },
          },
        }),
      );

      expect(result.ok, isFalse);
      expect(result.commandId, 'media.bluetooth_audio.start');
      expect(
        result.error,
        'GstAlsaSrc bluetooth_audio_source streaming stopped',
      );
      expect(result.data, isA<Map<String, Object?>>());
    },
  );
}

ApiResult<Object?> _apiResult(
  bool ok,
  Object? data, {
  int? status = 200,
  String? error,
}) {
  return ApiResult<Object?>(
    ok: ok,
    status: status,
    data: data,
    error: error,
    latencyMs: 12,
    timestamp: DateTime(2026, 6, 27, 10),
  );
}
