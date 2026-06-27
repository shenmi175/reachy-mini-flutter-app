const reachyHostDefault = '192.168.1.108';

const reachyPorts = ReachyPorts(
  controlAgent: 8044,
  daemonRest: 8000,
  testbench: 8042,
);

const defaultAppConfig = AppConfig(
  agentBaseUrl: 'http://192.168.1.108:8044',
  daemonBaseUrl: 'http://192.168.1.108:8000',
  testbenchBaseUrl: 'http://192.168.1.108:8042',
  corePollIntervalMs: 2000,
  daemonPollIntervalMs: 2000,
  testbenchPollIntervalMs: 5000,
  inventoryPollIntervalMs: 30000,
  sleepStopCurrentApp: true,
  sleepStopTestbench: true,
  sleepStopAppNames: ['reachy_mini_testbench'],
  sleepStopProcessPatterns: '',
  resumeOutputVolume: 60,
);

class ReachyPorts {
  const ReachyPorts({
    required this.controlAgent,
    required this.daemonRest,
    required this.testbench,
  });

  final int controlAgent;
  final int daemonRest;
  final int testbench;
}

class AppConfig {
  const AppConfig({
    required this.agentBaseUrl,
    required this.daemonBaseUrl,
    required this.testbenchBaseUrl,
    required this.corePollIntervalMs,
    required this.daemonPollIntervalMs,
    required this.testbenchPollIntervalMs,
    required this.inventoryPollIntervalMs,
    required this.sleepStopCurrentApp,
    required this.sleepStopTestbench,
    required this.sleepStopAppNames,
    required this.sleepStopProcessPatterns,
    required this.resumeOutputVolume,
  });

  factory AppConfig.defaults() => defaultAppConfig;

  factory AppConfig.fromJson(Map<String, Object?> json) {
    return defaultAppConfig
        .copyWith(
          agentBaseUrl: _stringValue(
            json['agentBaseUrl'],
            defaultAppConfig.agentBaseUrl,
          ),
          daemonBaseUrl: _stringValue(
            json['daemonBaseUrl'],
            defaultAppConfig.daemonBaseUrl,
          ),
          testbenchBaseUrl: _stringValue(
            json['testbenchBaseUrl'],
            defaultAppConfig.testbenchBaseUrl,
          ),
          corePollIntervalMs: _pollIntervalValue(
            json['corePollIntervalMs'] ?? json['pollIntervalMs'],
            defaultAppConfig.corePollIntervalMs,
          ),
          daemonPollIntervalMs: _pollIntervalValue(
            json['daemonPollIntervalMs'],
            defaultAppConfig.daemonPollIntervalMs,
          ),
          testbenchPollIntervalMs: _pollIntervalValue(
            json['testbenchPollIntervalMs'],
            defaultAppConfig.testbenchPollIntervalMs,
          ),
          inventoryPollIntervalMs: _pollIntervalValue(
            json['inventoryPollIntervalMs'],
            defaultAppConfig.inventoryPollIntervalMs,
          ),
          sleepStopCurrentApp: _boolValue(
            json['sleepStopCurrentApp'],
            defaultAppConfig.sleepStopCurrentApp,
          ),
          sleepStopTestbench: _boolValue(
            json['sleepStopTestbench'],
            defaultAppConfig.sleepStopTestbench,
          ),
          sleepStopAppNames: _stringListValue(
            json['sleepStopAppNames'],
            defaultAppConfig.sleepStopAppNames,
          ),
          sleepStopProcessPatterns: _stringValue(
            json['sleepStopProcessPatterns'],
            defaultAppConfig.sleepStopProcessPatterns,
          ),
          resumeOutputVolume: _volumeValue(
            json['resumeOutputVolume'] ?? json['outputVolume'],
            defaultAppConfig.resumeOutputVolume,
          ),
        )
        .normalized();
  }

  final String agentBaseUrl;
  final String daemonBaseUrl;
  final String testbenchBaseUrl;
  final int corePollIntervalMs;
  final int daemonPollIntervalMs;
  final int testbenchPollIntervalMs;
  final int inventoryPollIntervalMs;
  final bool sleepStopCurrentApp;
  final bool sleepStopTestbench;
  final List<String> sleepStopAppNames;
  final String sleepStopProcessPatterns;
  final int resumeOutputVolume;

  Map<String, Object> toJson() {
    final normalizedConfig = normalized();
    return {
      'agentBaseUrl': normalizedConfig.agentBaseUrl,
      'daemonBaseUrl': normalizedConfig.daemonBaseUrl,
      'testbenchBaseUrl': normalizedConfig.testbenchBaseUrl,
      'corePollIntervalMs': normalizedConfig.corePollIntervalMs,
      'daemonPollIntervalMs': normalizedConfig.daemonPollIntervalMs,
      'testbenchPollIntervalMs': normalizedConfig.testbenchPollIntervalMs,
      'inventoryPollIntervalMs': normalizedConfig.inventoryPollIntervalMs,
      'sleepStopCurrentApp': normalizedConfig.sleepStopCurrentApp,
      'sleepStopTestbench': normalizedConfig.sleepStopTestbench,
      'sleepStopAppNames': normalizedConfig.sleepStopAppNames,
      'sleepStopProcessPatterns': normalizedConfig.sleepStopProcessPatterns,
      'resumeOutputVolume': normalizedConfig.resumeOutputVolume,
    };
  }

  AppConfig normalized() {
    return AppConfig(
      agentBaseUrl: _fallbackString(
        agentBaseUrl,
        defaultAppConfig.agentBaseUrl,
      ),
      daemonBaseUrl: _fallbackString(
        daemonBaseUrl,
        defaultAppConfig.daemonBaseUrl,
      ),
      testbenchBaseUrl: _fallbackString(
        testbenchBaseUrl,
        defaultAppConfig.testbenchBaseUrl,
      ),
      corePollIntervalMs: _normalizePollInterval(
        corePollIntervalMs,
        defaultAppConfig.corePollIntervalMs,
      ),
      daemonPollIntervalMs: _normalizePollInterval(
        daemonPollIntervalMs,
        defaultAppConfig.daemonPollIntervalMs,
      ),
      testbenchPollIntervalMs: _normalizePollInterval(
        testbenchPollIntervalMs,
        defaultAppConfig.testbenchPollIntervalMs,
      ),
      inventoryPollIntervalMs: _normalizePollInterval(
        inventoryPollIntervalMs,
        defaultAppConfig.inventoryPollIntervalMs,
      ),
      sleepStopCurrentApp: sleepStopCurrentApp,
      sleepStopTestbench: sleepStopTestbench,
      sleepStopAppNames: _normalizeStringList(
        sleepStopAppNames,
        defaultAppConfig.sleepStopAppNames,
      ),
      sleepStopProcessPatterns: sleepStopProcessPatterns.trim(),
      resumeOutputVolume: _normalizeVolume(
        resumeOutputVolume,
        defaultAppConfig.resumeOutputVolume,
      ),
    );
  }

  AppConfig copyWith({
    String? agentBaseUrl,
    String? daemonBaseUrl,
    String? testbenchBaseUrl,
    int? corePollIntervalMs,
    int? daemonPollIntervalMs,
    int? testbenchPollIntervalMs,
    int? inventoryPollIntervalMs,
    bool? sleepStopCurrentApp,
    bool? sleepStopTestbench,
    List<String>? sleepStopAppNames,
    String? sleepStopProcessPatterns,
    int? resumeOutputVolume,
  }) {
    return AppConfig(
      agentBaseUrl: agentBaseUrl ?? this.agentBaseUrl,
      daemonBaseUrl: daemonBaseUrl ?? this.daemonBaseUrl,
      testbenchBaseUrl: testbenchBaseUrl ?? this.testbenchBaseUrl,
      corePollIntervalMs: corePollIntervalMs ?? this.corePollIntervalMs,
      daemonPollIntervalMs: daemonPollIntervalMs ?? this.daemonPollIntervalMs,
      testbenchPollIntervalMs:
          testbenchPollIntervalMs ?? this.testbenchPollIntervalMs,
      inventoryPollIntervalMs:
          inventoryPollIntervalMs ?? this.inventoryPollIntervalMs,
      sleepStopCurrentApp: sleepStopCurrentApp ?? this.sleepStopCurrentApp,
      sleepStopTestbench: sleepStopTestbench ?? this.sleepStopTestbench,
      sleepStopAppNames: sleepStopAppNames ?? this.sleepStopAppNames,
      sleepStopProcessPatterns:
          sleepStopProcessPatterns ?? this.sleepStopProcessPatterns,
      resumeOutputVolume: resumeOutputVolume ?? this.resumeOutputVolume,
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

bool _boolValue(Object? value, bool fallback) {
  if (value is bool) return value;
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    if (normalized == 'true') return true;
    if (normalized == 'false') return false;
  }
  return fallback;
}

List<String> _stringListValue(Object? value, List<String> fallback) {
  if (value is Iterable) {
    return _normalizeStringList(
      value.map((item) => item.toString()).toList(growable: false),
      fallback,
    );
  }
  if (value is String) {
    return _normalizeStringList(value.split(','), fallback);
  }
  return fallback;
}

List<String> _normalizeStringList(
  Iterable<String> value,
  List<String> fallback,
) {
  final seen = <String>{};
  final normalized = <String>[];
  for (final item in value) {
    final trimmed = item.trim();
    if (trimmed.isEmpty || seen.contains(trimmed)) continue;
    seen.add(trimmed);
    normalized.add(trimmed);
  }
  return normalized.isEmpty
      ? List.unmodifiable(fallback)
      : List.unmodifiable(normalized);
}

int _volumeValue(Object? value, int fallback) {
  if (value is int) return _normalizeVolume(value, fallback);
  if (value is double && value.isFinite) {
    return _normalizeVolume(value.round(), fallback);
  }
  if (value is String) {
    final parsed = int.tryParse(value.trim());
    if (parsed != null) return _normalizeVolume(parsed, fallback);
  }
  return fallback;
}

int _normalizeVolume(int value, int fallback) {
  if (value < 0) return fallback;
  return value.clamp(0, 100);
}
