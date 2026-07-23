import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/services/storage/shared_preferences_config_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('loads defaults when no config is stored', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final repository = SharedPreferencesConfigRepository(
      preferences: preferences,
      key: 'test-config-defaults',
    );

    expect(await repository.load(), defaultAppConfig);
  });

  test('saves and loads normalized non-sensitive config', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final repository = SharedPreferencesConfigRepository(
      preferences: preferences,
      key: 'test-config-save',
    );
    final saved = await repository.save(
      defaultAppConfig.copyWith(
        edgeBaseUrl: ' http://edge.local:8050 ',
        corePollIntervalMs: 50,
      ),
    );

    final loaded = await repository.load();

    expect(saved.edgeBaseUrl, 'http://edge.local:8050');
    expect(loaded.edgeBaseUrl, 'http://edge.local:8050');
    expect(loaded.corePollIntervalMs, 500);
  });

  test('falls back to defaults when stored JSON is invalid', () async {
    SharedPreferences.setMockInitialValues({'test-config-invalid': 'not-json'});
    final preferences = await SharedPreferences.getInstance();
    final repository = SharedPreferencesConfigRepository(
      preferences: preferences,
      key: 'test-config-invalid',
    );

    expect(await repository.load(), defaultAppConfig);
  });
}
