import '../../core/result/api_result.dart';

class NasConfig {
  const NasConfig({
    required this.enabled,
    required this.protocol,
    required this.host,
    required this.exportPath,
    required this.mountPoint,
    this.label,
  });

  factory NasConfig.defaults() {
    return const NasConfig(
      enabled: true,
      protocol: 'nfs',
      host: '',
      exportPath: '',
      mountPoint: '/mnt/reachy-media',
    );
  }

  factory NasConfig.fromJson(Map<String, Object?> json) {
    return NasConfig(
      enabled: json['enabled'] != false,
      protocol: _string(json['protocol'], 'nfs'),
      host: _string(json['host'], ''),
      exportPath: _string(json['exportPath'], ''),
      mountPoint: _string(json['mountPoint'], '/mnt/reachy-media'),
      label: _optionalString(json['label']),
    );
  }

  final bool enabled;
  final String protocol;
  final String host;
  final String exportPath;
  final String mountPoint;
  final String? label;

  Map<String, Object?> toJson() {
    return {
      'enabled': enabled,
      'protocol': protocol,
      'host': host,
      'exportPath': exportPath,
      'mountPoint': mountPoint,
      'label': label,
    };
  }

  String get source => isConfigured ? '$host:$exportPath' : 'Not configured';

  String get signature => '$protocol|$host|$exportPath|$mountPoint';

  bool get isConfigured =>
      host.trim().isNotEmpty && exportPath.trim().isNotEmpty;

  String get displayName {
    final trimmedLabel = label?.trim();
    if (trimmedLabel != null && trimmedLabel.isNotEmpty) return trimmedLabel;
    if (host.trim().isNotEmpty) return host.trim();
    if (exportPath.trim().isNotEmpty) return exportPath.trim();
    return 'NAS storage';
  }
}

class NasStatus {
  const NasStatus({
    required this.ok,
    required this.enabled,
    required this.config,
    required this.mounted,
    required this.errors,
    this.readable,
    this.writable,
    this.mount,
    this.network,
    this.filesystem,
    this.tools,
  });

  factory NasStatus.fromJson(Map<String, Object?> json) {
    return NasStatus(
      ok: json['ok'] == true,
      enabled: json['enabled'] != false,
      config: NasConfig.fromJson(_map(json['config'])),
      mounted: json['mounted'] == true,
      readable: _boolOrNull(json['readable']),
      writable: _boolOrNull(json['writable']),
      errors: [
        for (final item in _list(json['errors'])) NasError.fromJson(_map(item)),
      ],
      mount: _mapOrNull(json['mount']),
      network: _mapOrNull(json['network']),
      filesystem: _mapOrNull(json['filesystem']),
      tools: _mapOrNull(json['tools']),
    );
  }

  final bool ok;
  final bool enabled;
  final NasConfig config;
  final bool mounted;
  final bool? readable;
  final bool? writable;
  final List<NasError> errors;
  final Map<String, Object?>? mount;
  final Map<String, Object?>? network;
  final Map<String, Object?>? filesystem;
  final Map<String, Object?>? tools;

  NasError? get primaryError {
    if (errors.isEmpty) return null;
    final prioritized = [...errors]
      ..sort(
        (left, right) => _errorPriority(left).compareTo(_errorPriority(right)),
      );
    return prioritized.first;
  }

  String? get robotIp {
    final exports = _mapOrNull(network?['exports']);
    return _optionalString(exports?['robotIp']) ??
        _optionalString(_mapOrNull(primaryError?.detail)?['robotIp']);
  }

  List<String> get suggestedAuthorizations {
    final suggestions = _list(_mapOrNull(primaryError?.detail)?['suggested']);
    return [
      for (final item in suggestions)
        if (item is String && item.isNotEmpty) item,
    ];
  }

  String? get capacityLabel {
    final capacity = _mapOrNull(filesystem?['capacity']);
    final total = _num(capacity?['totalBytes']);
    final free = _num(capacity?['freeBytes']);
    final percent = _num(capacity?['percent']);
    if (total == null || free == null) return null;
    return '${_gb(free)} / ${_gb(total)} free${percent == null ? '' : ' (${percent.toStringAsFixed(1)}%)'}';
  }
}

class NasError {
  const NasError({
    required this.code,
    required this.message,
    this.severity,
    this.detail,
  });

  factory NasError.fromJson(Map<String, Object?> json) {
    return NasError(
      code: _string(json['code'], 'nas_error'),
      message: _string(json['message'], 'NAS error'),
      severity: _optionalString(json['severity']),
      detail: _mapOrNull(json['detail']),
    );
  }

  final String code;
  final String message;
  final String? severity;
  final Map<String, Object?>? detail;
}

class NasTestResult {
  const NasTestResult({
    required this.ok,
    this.path,
    this.bytesWritten,
    this.elapsedMs,
  });

  factory NasTestResult.fromJson(Map<String, Object?> json) {
    return NasTestResult(
      ok: json['ok'] == true,
      path: _optionalString(json['path']),
      bytesWritten: _int(json['bytesWritten']),
      elapsedMs: _int(json['elapsedMs']),
    );
  }

  final bool ok;
  final String? path;
  final int? bytesWritten;
  final int? elapsedMs;
}

class NasEnvelope {
  const NasEnvelope({
    required this.ok,
    this.data,
    this.errorCode,
    this.errorMessage,
    this.errorDetail,
  });

  factory NasEnvelope.fromResult(ApiResult<Object?> result) {
    final root = _map(result.data);
    final error = _mapOrNull(root['error']);
    return NasEnvelope(
      ok: result.ok && root['ok'] != false,
      data: _mapOrNull(root['data']),
      errorCode: _optionalString(error?['code']),
      errorMessage: _optionalString(error?['message']) ?? result.error,
      errorDetail: _mapOrNull(error?['detail']),
    );
  }

  final bool ok;
  final Map<String, Object?>? data;
  final String? errorCode;
  final String? errorMessage;
  final Map<String, Object?>? errorDetail;
}

Map<String, Object?> _map(Object? value) {
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

Map<String, Object?>? _mapOrNull(Object? value) {
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return null;
}

List<Object?> _list(Object? value) {
  if (value is List) return value;
  return const [];
}

String _string(Object? value, String fallback) {
  return value is String && value.isNotEmpty ? value : fallback;
}

String? _optionalString(Object? value) {
  return value is String && value.isNotEmpty ? value : null;
}

bool? _boolOrNull(Object? value) {
  return value is bool ? value : null;
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  return null;
}

num? _num(Object? value) {
  return value is num ? value : null;
}

String _gb(num bytes) {
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

int _errorPriority(NasError error) {
  switch (error.code) {
    case 'nas_export_not_authorized':
      return 0;
    case 'nas_helper_missing':
    case 'nas_sudo_unavailable':
    case 'nas_nfs_tools_missing':
    case 'nas_mount_helper_denied':
      return 1;
    case 'nas_export_missing':
    case 'nas_rpc_unreachable':
    case 'nas_nfs_unreachable':
      return 2;
    case 'nas_not_mounted':
    case 'nas_mount_inactive':
    case 'nas_mount_source_mismatch':
      return 3;
    default:
      return 10;
  }
}
