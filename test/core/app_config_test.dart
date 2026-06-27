import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';

void main() {
  test('defaults use the confirmed Reachy Mini LAN target', () {
    final config = AppConfig.defaults();

    expect(config.agentBaseUrl, 'http://192.168.1.108:8044');
    expect(config.daemonBaseUrl, 'http://192.168.1.108:8000');
    expect(config.testbenchBaseUrl, 'http://192.168.1.108:8042');
    expect(config.sleepStopCurrentApp, isTrue);
    expect(config.sleepStopTestbench, isTrue);
    expect(config.sleepStopAppNames, ['reachy_mini_testbench']);
    expect(config.sleepStopProcessPatterns, '');
    expect(config.resumeOutputVolume, 60);
  });

  test('fromJson normalizes URLs, poll intervals, and command defaults', () {
    final config = AppConfig.fromJson({
      'agentBaseUrl': ' http://192.168.1.200:8044/ ',
      'daemonBaseUrl': '',
      'testbenchBaseUrl': 'http://192.168.1.200:8042',
      'pollIntervalMs': 100,
      'daemonPollIntervalMs': 240000,
      'testbenchPollIntervalMs': '1500',
      'inventoryPollIntervalMs': -1,
      'sleepStopCurrentApp': false,
      'sleepStopTestbench': 'true',
      'sleepStopAppNames': [' demo ', '', 'demo', 'reachy_mini_testbench'],
      'sleepStopProcessPatterns': ' python, ffmpeg ',
      'resumeOutputVolume': 140,
    });

    expect(config.agentBaseUrl, 'http://192.168.1.200:8044/');
    expect(config.daemonBaseUrl, defaultAppConfig.daemonBaseUrl);
    expect(config.corePollIntervalMs, 500);
    expect(config.daemonPollIntervalMs, 120000);
    expect(config.testbenchPollIntervalMs, 1500);
    expect(
      config.inventoryPollIntervalMs,
      defaultAppConfig.inventoryPollIntervalMs,
    );
    expect(config.sleepStopCurrentApp, isFalse);
    expect(config.sleepStopTestbench, isTrue);
    expect(config.sleepStopAppNames, ['demo', 'reachy_mini_testbench']);
    expect(config.sleepStopProcessPatterns, 'python, ffmpeg');
    expect(config.resumeOutputVolume, 100);
  });
}
