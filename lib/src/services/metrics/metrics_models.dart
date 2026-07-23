enum MetricsView {
  overview('overview'),
  disk('disk'),
  network('network'),
  processes('processes');

  const MetricsView(this.value);

  final String value;
}

enum MetricsRange {
  live('live', '实时'),
  fiveMinutes('5m', '5 分钟'),
  thirtyMinutes('30m', '30 分钟'),
  oneHour('1h', '1 小时'),
  sixHours('6h', '6 小时'),
  day('24h', '24 小时');

  const MetricsRange(this.value, this.zhLabel);

  final String value;
  final String zhLabel;
}

class MetricPoint {
  const MetricPoint({required this.timestamp, required this.value});

  final DateTime timestamp;
  final double value;
}

class MetricSeries {
  const MetricSeries({
    required this.id,
    required this.label,
    required this.unit,
    required this.points,
  });

  factory MetricSeries.fromJson(Object? value) {
    final record = _record(value) ?? const <String, Object?>{};
    return MetricSeries(
      id: _string(record['id']) ?? '',
      label: _string(record['label']) ?? '',
      unit: _string(record['unit']) ?? '',
      points: [
        for (final item in _list(record['points'])) ?_pointFromJson(item),
      ],
    );
  }

  final String id;
  final String label;
  final String unit;
  final List<MetricPoint> points;

  double? get latest => points.isEmpty ? null : points.last.value;
}

class MetricCardData {
  const MetricCardData({
    required this.id,
    required this.label,
    required this.unit,
    required this.icon,
    this.value,
  });

  factory MetricCardData.fromJson(Object? value) {
    final record = _record(value) ?? const <String, Object?>{};
    return MetricCardData(
      id: _string(record['id']) ?? '',
      label: _string(record['label']) ?? '',
      value: _double(record['value']),
      unit: _string(record['unit']) ?? '',
      icon: _string(record['icon']) ?? '',
    );
  }

  final String id;
  final String label;
  final double? value;
  final String unit;
  final String icon;
}

class ProcessGroupMetric {
  const ProcessGroupMetric({
    required this.id,
    required this.label,
    this.cpuPercent,
    this.memoryMb,
    this.cpuChart,
    this.memoryChart,
  });

  factory ProcessGroupMetric.fromJson(Object? value) {
    final record = _record(value) ?? const <String, Object?>{};
    return ProcessGroupMetric(
      id: _string(record['id']) ?? '',
      label: _string(record['label']) ?? '',
      cpuPercent: _double(record['cpuPercent']),
      memoryMb: _double(record['memoryMb']),
      cpuChart: _string(record['cpuChart']),
      memoryChart: _string(record['memoryChart']),
    );
  }

  final String id;
  final String label;
  final double? cpuPercent;
  final double? memoryMb;
  final String? cpuChart;
  final String? memoryChart;
}

class DiskMountMetric {
  const DiskMountMetric({
    required this.name,
    required this.mount,
    this.percent,
    this.usedGb,
    this.availableGb,
    this.totalGb,
    this.filesystem,
    this.kind,
    this.device,
    this.status,
    this.isNas = false,
    this.sourceChart,
  });

  factory DiskMountMetric.fromJson(Object? value) {
    final record = _record(value) ?? const <String, Object?>{};
    return DiskMountMetric(
      name: _string(record['name']) ?? '',
      mount: _string(record['mount']) ?? '',
      percent: _double(record['percent']),
      usedGb: _double(record['usedGb']),
      availableGb: _double(record['availableGb']),
      totalGb: _double(record['totalGb']),
      filesystem: _string(record['filesystem']),
      kind: _string(record['kind']),
      device: _string(record['device']),
      status: _string(record['status']),
      isNas: _bool(record['isNas']) ?? false,
      sourceChart: _string(record['sourceChart']),
    );
  }

  final String name;
  final String mount;
  final double? percent;
  final double? usedGb;
  final double? availableGb;
  final double? totalGb;
  final String? filesystem;
  final String? kind;
  final String? device;
  final String? status;
  final bool isNas;
  final String? sourceChart;
}

class NetworkInterfaceMetric {
  const NetworkInterfaceMetric({
    required this.name,
    this.rxKbps,
    this.txKbps,
    this.ip,
    this.status,
    this.signalPercent,
    this.signalDbm,
    this.ssid,
    this.band,
    this.channel,
    this.gateway,
    this.dns = const <String>[],
    this.linkSpeedMbps,
    this.latencyMs,
    this.packetLossPercent,
    this.sourceChart,
  });

  factory NetworkInterfaceMetric.fromJson(Object? value) {
    final record = _record(value) ?? const <String, Object?>{};
    return NetworkInterfaceMetric(
      name: _string(record['name']) ?? '',
      rxKbps: _double(record['rxKbps']),
      txKbps: _double(record['txKbps']),
      ip: _string(record['ip']),
      status: _string(record['status']),
      signalPercent: _double(record['signalPercent']),
      signalDbm: _double(record['signalDbm']),
      ssid: _string(record['ssid']),
      band: _string(record['band']),
      channel: _double(record['channel'])?.round(),
      gateway: _string(record['gateway']),
      dns: [for (final item in _list(record['dns'])) ?_string(item)],
      linkSpeedMbps: _double(record['linkSpeedMbps']),
      latencyMs: _double(record['latencyMs']),
      packetLossPercent: _double(record['packetLossPercent']),
      sourceChart: _string(record['sourceChart']),
    );
  }

  final String name;
  final double? rxKbps;
  final double? txKbps;
  final String? ip;
  final String? status;
  final double? signalPercent;
  final double? signalDbm;
  final String? ssid;
  final String? band;
  final int? channel;
  final String? gateway;
  final List<String> dns;
  final double? linkSpeedMbps;
  final double? latencyMs;
  final double? packetLossPercent;
  final String? sourceChart;
}

class MetricsEvent {
  const MetricsEvent({
    required this.level,
    required this.message,
    required this.source,
  });

  factory MetricsEvent.fromJson(Object? value) {
    final record = _record(value) ?? const <String, Object?>{};
    return MetricsEvent(
      level: _string(record['level']) ?? 'info',
      message: _string(record['message']) ?? '',
      source: _string(record['source']) ?? 'netdata',
    );
  }

  final String level;
  final String message;
  final String source;
}

class MetricsPayload {
  const MetricsPayload({
    required this.view,
    required this.range,
    required this.sourceReachable,
    required this.sourceComponents,
    required this.series,
    required this.cards,
    required this.diskMounts,
    required this.networkInterfaces,
    required this.processGroups,
    required this.recentSamples,
    required this.events,
    required this.missingCharts,
    this.sourceLatencyMs,
    this.error,
    this.errorCode,
    this.raw,
  });

  factory MetricsPayload.empty({
    MetricsView view = MetricsView.overview,
    MetricsRange range = MetricsRange.live,
    String? error,
    String? errorCode,
  }) {
    return MetricsPayload(
      view: view,
      range: range,
      sourceReachable: false,
      sourceComponents: const <String>[],
      series: const <MetricSeries>[],
      cards: const <MetricCardData>[],
      diskMounts: const <DiskMountMetric>[],
      networkInterfaces: const <NetworkInterfaceMetric>[],
      processGroups: const <ProcessGroupMetric>[],
      recentSamples: const <Map<String, Object?>>[],
      events: const <MetricsEvent>[],
      missingCharts: const <String>[],
      error: error,
      errorCode: errorCode,
    );
  }

  factory MetricsPayload.fromJson(
    Object? value, {
    required MetricsView fallbackView,
    required MetricsRange fallbackRange,
  }) {
    final record = _record(value) ?? const <String, Object?>{};
    final source = _record(record['source']) ?? const <String, Object?>{};
    final tables = _record(record['tables']) ?? const <String, Object?>{};
    return MetricsPayload(
      view: _viewFromValue(record['view']) ?? fallbackView,
      range: _rangeFromValue(record['range']) ?? fallbackRange,
      sourceReachable: _bool(source['reachable']) ?? false,
      sourceComponents: [
        for (final item in _list(source['components'])) ?_string(item),
      ],
      sourceLatencyMs: _double(source['latencyMs'])?.round(),
      series: [
        for (final item in _list(record['series'])) MetricSeries.fromJson(item),
      ].where((series) => series.points.isNotEmpty).toList(growable: false),
      cards: [
        for (final item in _list(record['cards']))
          MetricCardData.fromJson(item),
      ].where((card) => card.value != null).toList(growable: false),
      diskMounts:
          [
                for (final item in _list(tables['diskMounts']))
                  DiskMountMetric.fromJson(item),
              ]
              .where((row) => row.name.isNotEmpty || row.mount.isNotEmpty)
              .toList(growable: false),
      networkInterfaces: [
        for (final item in _list(tables['networkInterfaces']))
          NetworkInterfaceMetric.fromJson(item),
      ].where((row) => row.name.isNotEmpty).toList(growable: false),
      processGroups:
          [
                for (final item in _list(tables['processGroups']))
                  ProcessGroupMetric.fromJson(item),
              ]
              .where((row) => row.id.isNotEmpty || row.label.isNotEmpty)
              .toList(growable: false),
      recentSamples: [
        for (final item in _list(tables['recentSamples'])) ?_record(item),
      ],
      events: [
        for (final item in _list(record['events'])) MetricsEvent.fromJson(item),
      ].where((event) => event.message.isNotEmpty).toList(growable: false),
      missingCharts: [
        for (final item in _list(record['missingCharts'])) ?_string(item),
      ],
      error: _string(record['error']),
      errorCode: _string(record['errorCode']),
      raw: value,
    );
  }

  final MetricsView view;
  final MetricsRange range;
  final bool sourceReachable;
  final List<String> sourceComponents;
  final int? sourceLatencyMs;
  final List<MetricSeries> series;
  final List<MetricCardData> cards;
  final List<DiskMountMetric> diskMounts;
  final List<NetworkInterfaceMetric> networkInterfaces;
  final List<ProcessGroupMetric> processGroups;
  final List<Map<String, Object?>> recentSamples;
  final List<MetricsEvent> events;
  final List<String> missingCharts;
  final String? error;
  final String? errorCode;
  final Object? raw;

  bool get hasData =>
      series.isNotEmpty ||
      cards.isNotEmpty ||
      diskMounts.isNotEmpty ||
      networkInterfaces.isNotEmpty ||
      processGroups.isNotEmpty;

  MetricCardData? card(String id) {
    for (final card in cards) {
      if (card.id == id) return card;
    }
    return null;
  }
}

MetricPoint? _pointFromJson(Object? value) {
  final record = _record(value);
  if (record == null) return null;
  final timestamp = _dateFromNumber(_double(record['ts']));
  final pointValue = _double(record['value']);
  if (timestamp == null || pointValue == null) return null;
  return MetricPoint(timestamp: timestamp, value: pointValue);
}

MetricsView? _viewFromValue(Object? value) {
  final text = _string(value);
  if (text == null) return null;
  for (final view in MetricsView.values) {
    if (view.value == text) return view;
  }
  return null;
}

MetricsRange? _rangeFromValue(Object? value) {
  final text = _string(value);
  if (text == null) return null;
  for (final range in MetricsRange.values) {
    if (range.value == text) return range;
  }
  return null;
}

DateTime? _dateFromNumber(double? value) {
  if (value == null) return null;
  final milliseconds = value < 100000000000 ? value * 1000 : value;
  return DateTime.fromMillisecondsSinceEpoch(milliseconds.round());
}

List<Object?> _list(Object? value) {
  if (value is Iterable) return value.toList(growable: false);
  return const <Object?>[];
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

String? _string(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

double? _double(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return null;
}

bool? _bool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    if (const ['true', 'yes', 'ok', 'up', 'online'].contains(normalized)) {
      return true;
    }
    if (const ['false', 'no', 'down', 'offline'].contains(normalized)) {
      return false;
    }
  }
  return null;
}
