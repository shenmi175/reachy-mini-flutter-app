import '../../core/config/app_config.dart';

abstract interface class ConfigRepository {
  Future<AppConfig> load();

  Future<AppConfig> save(AppConfig config);
}
