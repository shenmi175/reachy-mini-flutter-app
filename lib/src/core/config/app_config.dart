const defaultAppConfig = AppConfig(
  edgeBaseUrl: 'http://127.0.0.1:8050',
  corePollIntervalMs: 2000,
  inventoryPollIntervalMs: 30000,
);

class AppConfig {
  const AppConfig({
    required this.edgeBaseUrl,
    required this.corePollIntervalMs,
    required this.inventoryPollIntervalMs,
  });

  factory AppConfig.defaults() => defaultAppConfig;

  factory AppConfig.fromJson(Map<String, Object?> json) {
    return AppConfig(
      edgeBaseUrl: _stringValue(
        json['edgeBaseUrl'],
        defaultAppConfig.edgeBaseUrl,
      ),
      corePollIntervalMs: _pollIntervalValue(
        json['corePollIntervalMs'] ?? json['pollIntervalMs'],
        defaultAppConfig.corePollIntervalMs,
      ),
      inventoryPollIntervalMs: _pollIntervalValue(
        json['inventoryPollIntervalMs'],
        defaultAppConfig.inventoryPollIntervalMs,
      ),
    ).normalized();
  }

  final String edgeBaseUrl;
  final int corePollIntervalMs;
  final int inventoryPollIntervalMs;

  Map<String, Object> toJson() {
    final value = normalized();
    return {
      'edgeBaseUrl': value.edgeBaseUrl,
      'corePollIntervalMs': value.corePollIntervalMs,
      'inventoryPollIntervalMs': value.inventoryPollIntervalMs,
    };
  }

  AppConfig normalized() {
    return AppConfig(
      edgeBaseUrl: _fallbackString(edgeBaseUrl, defaultAppConfig.edgeBaseUrl),
      corePollIntervalMs: _normalizePollInterval(
        corePollIntervalMs,
        defaultAppConfig.corePollIntervalMs,
      ),
      inventoryPollIntervalMs: _normalizePollInterval(
        inventoryPollIntervalMs,
        defaultAppConfig.inventoryPollIntervalMs,
      ),
    );
  }

  AppConfig copyWith({
    String? edgeBaseUrl,
    int? corePollIntervalMs,
    int? inventoryPollIntervalMs,
  }) {
    return AppConfig(
      edgeBaseUrl: edgeBaseUrl ?? this.edgeBaseUrl,
      corePollIntervalMs: corePollIntervalMs ?? this.corePollIntervalMs,
      inventoryPollIntervalMs:
          inventoryPollIntervalMs ?? this.inventoryPollIntervalMs,
    );
  }
}

String _stringValue(Object? value, String fallback) {
  if (value is! String) return fallback;
  return _fallbackString(value, fallback);
}

String _fallbackString(String value, String fallback) {
  final trimmed = value.trim();
  return trimmed.isEmpty ? fallback : trimmed;
}

int _pollIntervalValue(Object? value, int fallback) {
  if (value is int) return _normalizePollInterval(value, fallback);
  if (value is double && value.isFinite) {
    return _normalizePollInterval(value.round(), fallback);
  }
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return _normalizePollInterval(parsed, fallback);
  }
  return fallback;
}

int _normalizePollInterval(int value, int fallback) {
  if (value <= 0) return fallback;
  return value.clamp(500, 120000);
}
