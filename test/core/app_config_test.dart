import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';

void main() {
  test('defaults expose only the local Edge endpoint and UI polling', () {
    final config = AppConfig.defaults();

    expect(config.edgeBaseUrl, 'http://127.0.0.1:8050');
    expect(config.corePollIntervalMs, 2000);
  });

  test('fromJson ignores retired robot addresses and normalizes UI values', () {
    final config = AppConfig.fromJson({
      'edgeBaseUrl': ' http://edge.local:8050/ ',
      'pollIntervalMs': 100,
      'inventoryPollIntervalMs': -1,
    });

    expect(config.edgeBaseUrl, 'http://edge.local:8050/');
    expect(config.corePollIntervalMs, 500);
    expect(
      config.inventoryPollIntervalMs,
      defaultAppConfig.inventoryPollIntervalMs,
    );
    expect(config.toJson().keys, {
      'edgeBaseUrl',
      'corePollIntervalMs',
      'inventoryPollIntervalMs',
    });
  });
}
