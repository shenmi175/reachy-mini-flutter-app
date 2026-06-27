class ApiResult<T> {
  const ApiResult({
    required this.ok,
    required this.latencyMs,
    required this.timestamp,
    this.status,
    this.data,
    this.text,
    this.error,
    this.ignored = false,
    this.ignoredReason,
  });

  final bool ok;
  final int? status;
  final T? data;
  final String? text;
  final String? error;
  final bool ignored;
  final String? ignoredReason;
  final int latencyMs;
  final DateTime timestamp;

  bool get failed => !ok && !ignored;
}
