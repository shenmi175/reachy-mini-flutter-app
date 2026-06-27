import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/app_config.dart';
import 'config_repository.dart';

class SharedPreferencesConfigRepository implements ConfigRepository {
  factory SharedPreferencesConfigRepository({
    SharedPreferences? preferences,
    String key = 'reachy-mini-control-config-v1',
  }) {
    return SharedPreferencesConfigRepository._(preferences, key);
  }

  SharedPreferencesConfigRepository._(this._preferences, this.key);

  final String key;
  SharedPreferences? _preferences;

  @override
  Future<AppConfig> load() async {
    final preferences = await _instance();
    final saved = preferences.getString(key);
    if (saved == null || saved.trim().isEmpty) {
      return AppConfig.defaults();
    }

    try {
      final decoded = jsonDecode(saved);
      if (decoded is Map<String, Object?>) {
        return AppConfig.fromJson(decoded);
      }
      if (decoded is Map) {
        return AppConfig.fromJson(Map<String, Object?>.from(decoded));
      }
    } catch (_) {
      return AppConfig.defaults();
    }
    return AppConfig.defaults();
  }

  @override
  Future<AppConfig> save(AppConfig config) async {
    final normalized = config.normalized();
    final preferences = await _instance();
    await preferences.setString(key, jsonEncode(normalized.toJson()));
    return normalized;
  }

  Future<SharedPreferences> _instance() async {
    return _preferences ??= await SharedPreferences.getInstance();
  }
}
