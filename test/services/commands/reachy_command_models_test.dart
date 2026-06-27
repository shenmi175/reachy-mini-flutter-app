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
    expect(buildResumeCommand(60).toJson(), {
      'id': 'robot.resume',
      'params': {'outputVolume': 60},
    });
    expect(buildMotorModeCommand(ReachyMotorMode.enabled).id, 'motors.enable');
    expect(
      buildMotorModeCommand(ReachyMotorMode.gravityCompensation).id,
      'motors.gravity_compensation',
    );
    expect(
      buildMotorModeCommand(ReachyMotorMode.disabled).id,
      'motors.disable',
    );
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
          'message': 'ok',
          'data': {'resumed': true},
        },
      }),
    );

    expect(result.ok, isTrue);
    expect(result.commandId, 'robot.resume');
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
