import 'agent_snapshot_view.dart';
import 'monitoring_snapshot.dart';

class CpuCoreMetric {
  const CpuCoreMetric({
    required this.id,
    required this.label,
    this.percent,
    this.frequencyMhz,
  });

  final String id;
  final String label;
  final double? percent;
  final double? frequencyMhz;
}

class MemoryMetric {
  const MemoryMetric({
    this.totalMb,
    this.usedMb,
    this.availableMb,
    this.percent,
  });

  final double? totalMb;
  final double? usedMb;
  final double? availableMb;
  final double? percent;
}

class DiskMetric {
  const DiskMetric({
    required this.name,
    this.mount,
    this.filesystem,
    this.totalGb,
    this.usedGb,
    this.availableGb,
    this.percent,
    this.readKbps,
    this.writeKbps,
  });

  final String name;
  final String? mount;
  final String? filesystem;
  final double? totalGb;
  final double? usedGb;
  final double? availableGb;
  final double? percent;
  final double? readKbps;
  final double? writeKbps;
}

class NetworkMetric {
  const NetworkMetric({
    required this.name,
    this.address,
    this.rxKbps,
    this.txKbps,
    this.signalPercent,
    this.ssid,
    this.connected,
  });

  final String name;
  final String? address;
  final double? rxKbps;
  final double? txKbps;
  final double? signalPercent;
  final String? ssid;
  final bool? connected;
}

class SystemMetricsV2 {
  const SystemMetricsV2({
    required this.timestamp,
    required this.cpuPercent,
    required this.cpuCores,
    required this.memory,
    required this.disks,
    required this.network,
    this.cpuTemperatureC,
    this.cpuFrequencyMhz,
    this.loadAverage,
    this.wifi,
    this.uptimeSeconds,
    this.throttled,
    this.raw,
  });

  final DateTime timestamp;
  final double? cpuPercent;
  final List<CpuCoreMetric> cpuCores;
  final double? cpuTemperatureC;
  final double? cpuFrequencyMhz;
  final List<double>? loadAverage;
  final MemoryMetric memory;
  final List<DiskMetric> disks;
  final List<NetworkMetric> network;
  final NetworkMetric? wifi;
  final double? uptimeSeconds;
  final bool? throttled;
  final Object? raw;

  bool get hasAnyValue =>
      cpuPercent != null ||
      cpuTemperatureC != null ||
      memory.percent != null ||
      memory.totalMb != null ||
      disks.isNotEmpty ||
      network.isNotEmpty ||
      wifi != null ||
      uptimeSeconds != null;
}

class SystemMetrics {
  const SystemMetrics({
    this.cpuPercent,
    this.memoryPercent,
    this.diskPercent,
    this.temperatureC,
    this.latencyMs,
    this.v2,
    this.raw,
  });

  final double? cpuPercent;
  final double? memoryPercent;
  final double? diskPercent;
  final double? temperatureC;
  final int? latencyMs;
  final SystemMetricsV2? v2;
  final Object? raw;

  bool get hasAnyValue =>
      cpuPercent != null ||
      memoryPercent != null ||
      diskPercent != null ||
      temperatureC != null ||
      latencyMs != null ||
      v2?.hasAnyValue == true;
}

class TrendPoint {
  const TrendPoint({
    required this.timestamp,
    this.metrics,
    this.agentOnline,
    this.daemonOnline,
    this.cpuPercent,
    this.cpuCores,
    this.memoryPercent,
    this.diskPercent,
    this.cpuTemperatureC,
    this.networkRxKbps,
    this.networkTxKbps,
    this.diskReadKbps,
    this.diskWriteKbps,
    this.wifiSignalPercent,
    this.pollLatencyMs,
    this.headYaw,
    this.headPitch,
    this.motorMean,
    this.daemonOk,
  });

  final DateTime timestamp;
  final SystemMetrics? metrics;
  final bool? agentOnline;
  final bool? daemonOnline;
  final double? cpuPercent;
  final Map<String, double>? cpuCores;
  final double? memoryPercent;
  final double? diskPercent;
  final double? cpuTemperatureC;
  final double? networkRxKbps;
  final double? networkTxKbps;
  final double? diskReadKbps;
  final double? diskWriteKbps;
  final double? wifiSignalPercent;
  final int? pollLatencyMs;
  final double? headYaw;
  final double? headPitch;
  final double? motorMean;
  final double? daemonOk;

  bool get hasSample =>
      metrics?.hasAnyValue == true ||
      agentOnline != null ||
      daemonOnline != null ||
      cpuPercent != null ||
      memoryPercent != null ||
      diskPercent != null ||
      networkRxKbps != null ||
      networkTxKbps != null ||
      diskReadKbps != null ||
      diskWriteKbps != null ||
      wifiSignalPercent != null ||
      pollLatencyMs != null ||
      headYaw != null ||
      headPitch != null ||
      motorMean != null;
}

class MotorRow {
  const MotorRow({
    required this.name,
    this.position,
    this.target,
    this.temperatureC,
    this.voltage,
    this.mode,
    this.compliant,
    this.raw,
  });

  final String name;
  final double? position;
  final double? target;
  final double? temperatureC;
  final double? voltage;
  final String? mode;
  final bool? compliant;
  final Object? raw;

  bool? get stiff => compliant == null ? null : !compliant!;
}

class ProcessRow {
  const ProcessRow({
    required this.pid,
    required this.name,
    this.displayName,
    this.ownerKind,
    this.username,
    this.status,
    this.cpuPercent,
    this.memoryPercent,
    this.memoryRssMb,
    this.threads,
    this.uptimeSeconds,
    this.command,
    this.raw,
  });

  final int pid;
  final String name;
  final String? displayName;
  final String? ownerKind;
  final String? username;
  final String? status;
  final double? cpuPercent;
  final double? memoryPercent;
  final double? memoryRssMb;
  final int? threads;
  final double? uptimeSeconds;
  final String? command;
  final Object? raw;

  String get title =>
      displayName == null || displayName!.isEmpty ? name : displayName!;
}

class PoseSummary {
  const PoseSummary({this.yaw, this.pitch, this.roll, this.x, this.y, this.z});

  final double? yaw;
  final double? pitch;
  final double? roll;
  final double? x;
  final double? y;
  final double? z;

  bool get hasAnyValue =>
      yaw != null ||
      pitch != null ||
      roll != null ||
      x != null ||
      y != null ||
      z != null;
}

enum ProcessSortKey { cpu, memory, rss, pid, name }

TrendPoint snapshotToTrendPoint(MonitoringSnapshot snapshot) {
  final systemSource =
      snapshot.result('agent.system')?.data ??
      snapshot.result('agent.stats')?.data ??
      _rawAgentSnapshot(snapshot.result('agent.snapshot')?.data);
  final robotSource =
      snapshot.result('agent.robot')?.data ??
      snapshot.result('agent.live.robot')?.data ??
      _rawAgentSnapshot(snapshot.result('agent.snapshot')?.data);
  final latency = _latencyFor(snapshot);
  final metrics = normalizeSystemMetrics(systemSource, latencyMs: latency);
  final pose = extractPose(robotSource);
  final motors = normalizeMotorRows(robotSource);
  final motorMean = _motorMean(motors);

  return _trendPointFromMetrics(
    metrics,
    timestamp: snapshot.timestamp,
    agentOnline: snapshot.result('agent.health')?.ok,
    daemonOnline: snapshot.result('daemon.status')?.ok,
    pose: pose,
    motorMean: motorMean,
  );
}

SystemMetrics? normalizeSystemMetrics(Object? value, {int? latencyMs}) {
  final v2 = normalizeSystemMetricsV2(value);
  if (v2 == null && latencyMs == null) return null;
  final metrics = SystemMetrics(
    cpuPercent: v2?.cpuPercent,
    memoryPercent: v2?.memory.percent,
    diskPercent: v2?.disks.isNotEmpty == true ? v2!.disks.first.percent : null,
    temperatureC: v2?.cpuTemperatureC,
    latencyMs:
        latencyMs ??
        _int(_record(_systemRoot(value)), const ['latency_ms', 'latencyMs']),
    v2: v2,
    raw: value,
  );
  return metrics.hasAnyValue ? metrics : null;
}

SystemMetricsV2? normalizeSystemMetricsV2(Object? primary, [Object? legacy]) {
  final root =
      _record(_unwrapData(primary, const ['metrics', 'system', 'data'])) ??
      _record(_systemRoot(primary)) ??
      _record(_systemRoot(legacy));
  if (root == null) return null;

  final cpuRoot = _record(root['cpu']) ?? _record(root['processor']) ?? root;
  final memoryRoot =
      _record(root['memory']) ??
      _record(root['ram']) ??
      _record(root['mem']) ??
      root;
  final disks = normalizeDiskMetrics(
    root['disks'] ?? root['disk'] ?? root['disk_usage'] ?? root['storage'],
  );
  if (disks.isEmpty) {
    final fallback = _diskFromRecord('root', root);
    if (_hasDiskMetric(fallback)) disks.add(fallback);
  }
  final network = normalizeNetworkMetrics(
    root['network'] ?? root['networks'] ?? root['interfaces'],
  );
  final wifi =
      _wifiFromRecord(_record(root['wifi']) ?? _record(root['wlan'])) ??
      _firstWifiLike(network);

  final metrics = SystemMetricsV2(
    timestamp:
        _dateTime(root, const ['timestamp', 'time_ms']) ?? DateTime.now(),
    cpuPercent: _percent(cpuRoot, const [
      'percent',
      'usage',
      'cpu_percent',
      'cpu',
      'cpu_usage',
      'cpu_usage_percent',
    ]),
    cpuTemperatureC: _double(cpuRoot, const [
      'temperature_c',
      'temp_c',
      'temperature',
      'cpu_temperature_c',
      'temp',
    ]),
    cpuFrequencyMhz: _double(cpuRoot, const [
      'frequency_mhz',
      'freq_mhz',
      'current_frequency_mhz',
    ]),
    cpuCores: _normalizeCoreMetrics(cpuRoot),
    loadAverage: _normalizeLoadAverage(root['load_average'] ?? root['loadavg']),
    memory: MemoryMetric(
      totalMb: _mb(memoryRoot, const ['total_mb', 'total']),
      usedMb: _mb(memoryRoot, const ['used_mb', 'used']),
      availableMb: _mb(memoryRoot, const [
        'available_mb',
        'available',
        'free_mb',
        'free',
      ]),
      percent:
          _percent(memoryRoot, const [
            'percent',
            'usage',
            'memory_percent',
            'memory',
            'ram_percent',
            'memory_usage_percent',
          ]) ??
          _ratioPercent(
            memoryRoot,
            const ['used_mb', 'used', 'memory_used', 'mem_used'],
            const ['total_mb', 'total', 'memory_total', 'mem_total'],
          ),
    ),
    disks: disks,
    network: network,
    wifi: wifi,
    uptimeSeconds: _double(root, const ['uptime_seconds', 'uptime']),
    throttled: _bool(root, const [
      'throttled',
      'under_voltage',
      'thermal_throttled',
    ]),
    raw: primary ?? legacy,
  );
  return metrics.hasAnyValue ? metrics : null;
}

List<DiskMetric> normalizeDiskMetrics(Object? value) {
  final raw = _unwrapData(value, const ['disks', 'items', 'data']);
  if (raw is Iterable) {
    return raw.indexed
        .map(
          (entry) => _diskFromRecord('disk_${entry.$1 + 1}', _record(entry.$2)),
        )
        .where(_hasDiskMetric)
        .toList(growable: false);
  }
  final record = _record(raw);
  if (record == null) return <DiskMetric>[];
  if (_looksLikeDisk(record)) {
    final metric = _diskFromRecord('root', record);
    return _hasDiskMetric(metric) ? <DiskMetric>[metric] : <DiskMetric>[];
  }
  return record.entries
      .map((entry) => _diskFromRecord(entry.key, _record(entry.value)))
      .where(_hasDiskMetric)
      .toList(growable: false);
}

List<NetworkMetric> normalizeNetworkMetrics(Object? value) {
  final raw = _unwrapData(value, const [
    'network',
    'interfaces',
    'items',
    'data',
  ]);
  if (raw is Iterable) {
    return raw.indexed
        .map(
          (entry) =>
              _networkFromRecord('net_${entry.$1 + 1}', _record(entry.$2)),
        )
        .where(_hasNetworkMetric)
        .toList(growable: false);
  }
  final record = _record(raw);
  if (record == null) return <NetworkMetric>[];
  if (_looksLikeNetwork(record)) {
    final metric = _networkFromRecord('network', record);
    return _hasNetworkMetric(metric)
        ? <NetworkMetric>[metric]
        : <NetworkMetric>[];
  }
  return record.entries
      .map((entry) => _networkFromRecord(entry.key, _record(entry.value)))
      .where(_hasNetworkMetric)
      .toList(growable: false);
}

List<ProcessRow> normalizeProcessRows(Object? value) {
  var raw = _unwrapData(value, const ['processes', 'items', 'data']);
  if (raw is! Iterable) {
    raw = _unwrapData(value, const ['processes', 'processes', 'items', 'data']);
  }
  if (raw is! Iterable) return const <ProcessRow>[];
  final rows = raw
      .map(_processFromRecord)
      .whereType<ProcessRow>()
      .toList(growable: false);
  rows.sort((a, b) => (b.cpuPercent ?? 0).compareTo(a.cpuPercent ?? 0));
  return rows;
}

List<ProcessRow> filterAndSortProcessRows(
  List<ProcessRow> rows,
  String query,
  ProcessSortKey sortBy,
) {
  final text = query.trim().toLowerCase();
  final filtered = text.isEmpty
      ? rows
      : rows.where((row) => _processSearchText(row).contains(text)).toList();
  return sortProcessRows(filtered, sortBy);
}

List<ProcessRow> sortProcessRows(List<ProcessRow> rows, ProcessSortKey sortBy) {
  final next = rows.toList();
  next.sort((a, b) {
    return switch (sortBy) {
      ProcessSortKey.memory => (b.memoryPercent ?? 0).compareTo(
        a.memoryPercent ?? 0,
      ),
      ProcessSortKey.rss => (b.memoryRssMb ?? 0).compareTo(a.memoryRssMb ?? 0),
      ProcessSortKey.pid => a.pid.compareTo(b.pid),
      ProcessSortKey.name => a.name.compareTo(b.name),
      ProcessSortKey.cpu => (b.cpuPercent ?? 0).compareTo(a.cpuPercent ?? 0),
    };
  });
  return next;
}

ProcessRow? topProcessByCpu(List<ProcessRow> rows) {
  return _maxProcessBy(rows, (row) => row.cpuPercent ?? 0);
}

ProcessRow? topProcessByMemory(List<ProcessRow> rows) {
  return _maxProcessBy(rows, (row) => row.memoryRssMb ?? 0);
}

PoseSummary extractPose(Object? value) {
  final root = _record(_rawAgentSnapshot(value));
  if (root == null) return const PoseSummary();
  final head =
      _record(root['head']) ??
      _record(root['head_pose']) ??
      _record(root['pose']) ??
      _record(root['robot']) ??
      root;
  return PoseSummary(
    yaw: _double(head, const ['yaw', 'head_yaw', 'present_yaw']),
    pitch: _double(head, const ['pitch', 'head_pitch', 'present_pitch']),
    roll: _double(head, const ['roll', 'head_roll', 'present_roll']),
    x: _double(head, const ['x']),
    y: _double(head, const ['y']),
    z: _double(head, const ['z']),
  );
}

List<MotorRow> normalizeMotorRows(Object? value) {
  final source = _motorSource(value);
  if (source == null) return const [];
  final rows = <MotorRow>[];

  if (source is List) {
    for (var i = 0; i < source.length; i += 1) {
      final row = _motorRow(source[i], fallbackName: 'motor-$i');
      if (row != null) rows.add(row);
    }
  } else {
    final record = _record(source);
    if (record == null) return const [];
    for (final entry in record.entries) {
      final row = _motorRow(entry.value, fallbackName: entry.key);
      if (row != null) rows.add(row);
    }
  }

  rows.sort((a, b) => a.name.compareTo(b.name));
  return rows;
}

TrendPoint _trendPointFromMetrics(
  SystemMetrics? metrics, {
  required DateTime timestamp,
  bool? agentOnline,
  bool? daemonOnline,
  PoseSummary? pose,
  double? motorMean,
}) {
  final v2 = metrics?.v2;
  final cpuCores = _corePercentMap(v2?.cpuCores ?? const []);
  final firstNetwork = v2?.network.isNotEmpty == true
      ? v2!.network.first
      : null;
  final firstDisk = v2?.disks.isNotEmpty == true ? v2!.disks.first : null;
  return TrendPoint(
    timestamp: timestamp,
    metrics: metrics,
    agentOnline: agentOnline,
    daemonOnline: daemonOnline,
    cpuPercent: metrics?.cpuPercent,
    cpuCores: cpuCores,
    memoryPercent: metrics?.memoryPercent,
    diskPercent: metrics?.diskPercent,
    cpuTemperatureC: metrics?.temperatureC,
    networkRxKbps: firstNetwork?.rxKbps,
    networkTxKbps: firstNetwork?.txKbps,
    diskReadKbps: firstDisk?.readKbps,
    diskWriteKbps: firstDisk?.writeKbps,
    wifiSignalPercent: v2?.wifi?.signalPercent,
    pollLatencyMs: metrics?.latencyMs,
    headYaw: pose?.yaw,
    headPitch: pose?.pitch,
    motorMean: motorMean,
    daemonOk: daemonOnline == null
        ? null
        : daemonOnline
        ? 1
        : 0,
  );
}

Object? _rawAgentSnapshot(Object? value) {
  if (value is AgentSnapshotView) return value.raw;
  return value;
}

int? _latencyFor(MonitoringSnapshot snapshot) {
  final candidates = [
    snapshot.result('agent.health')?.latencyMs,
    snapshot.result('agent.snapshot')?.latencyMs,
    snapshot.result('agent.system')?.latencyMs,
  ];
  for (final value in candidates) {
    if (value != null && value >= 0) return value;
  }
  return null;
}

Object? _motorSource(Object? value) {
  final raw = _rawAgentSnapshot(value);
  if (raw is List) return raw;
  final record = _record(raw);
  if (record == null) return null;
  for (final key in const [
    'motors',
    'joints',
    'joint_states',
    'motor_status',
    'motorStatus',
  ]) {
    final child = record[key];
    if (child != null) return child;
  }
  final robot = _record(record['robot']) ?? _record(record['daemon']);
  if (robot != null) return _motorSource(robot);
  return null;
}

MotorRow? _motorRow(Object? value, {required String fallbackName}) {
  final record = _record(value);
  if (record == null) return null;
  final name =
      _string(record, const ['name', 'id', 'joint', 'joint_name']) ??
      fallbackName;
  return MotorRow(
    name: name,
    position: _double(record, const [
      'position',
      'present_position',
      'current_position',
      'currentPosition',
      'presentPosition',
      'angle',
    ]),
    target: _double(record, const [
      'target',
      'target_position',
      'goal_position',
      'goalPosition',
    ]),
    temperatureC: _double(record, const [
      'temperature',
      'temperature_c',
      'temperatureC',
      'temp',
    ]),
    voltage: _double(record, const ['voltage', 'volts', 'v', 'voltage_v']),
    mode: _string(record, const [
      'mode',
      'state',
      'status',
      'control_mode',
      'controlMode',
    ]),
    compliant: _bool(record, const ['compliant', 'is_compliant']),
    raw: value,
  );
}

Object? _systemRoot(Object? value) {
  final raw = _rawAgentSnapshot(value);
  final record = _record(raw);
  if (record == null) return raw;
  for (final key in const ['system', 'stats', 'metrics', 'host']) {
    final child = _record(record[key]);
    if (child != null) return child;
  }
  final diagnostics = _record(record['diagnostics']);
  if (diagnostics != null) {
    final child =
        _record(diagnostics['system']) ?? _record(diagnostics['stats']);
    if (child != null) return child;
  }
  return record;
}

DiskMetric _diskFromRecord(String name, Map<String, Object?>? root) {
  return DiskMetric(
    name: _string(root, const ['name', 'device', 'filesystem']) ?? name,
    mount: _string(root, const ['mount', 'mountpoint', 'mounted_on', 'path']),
    filesystem: _string(root, const ['filesystem', 'fs', 'type']),
    totalGb: _gb(root, const ['total_gb', 'total', 'size_gb', 'size']),
    usedGb: _gb(root, const ['used_gb', 'used']),
    availableGb: _gb(root, const [
      'available_gb',
      'available',
      'free_gb',
      'free',
    ]),
    percent: _percent(root, const [
      'percent',
      'usage',
      'disk_percent',
      'disk',
      'disk_usage',
      'disk_usage_percent',
    ]),
    readKbps: _double(root, const ['read_kbps', 'read_rate_kbps']),
    writeKbps: _double(root, const ['write_kbps', 'write_rate_kbps']),
  );
}

NetworkMetric _networkFromRecord(String name, Map<String, Object?>? root) {
  return NetworkMetric(
    name: _string(root, const ['name', 'interface', 'iface']) ?? name,
    address: _string(root, const ['address', 'ip', 'ipv4']),
    rxKbps: _double(root, const ['rx_kbps', 'receive_kbps', 'download_kbps']),
    txKbps: _double(root, const ['tx_kbps', 'transmit_kbps', 'upload_kbps']),
    signalPercent: _percent(root, const [
      'signal_percent',
      'signal',
      'quality_percent',
      'quality',
    ]),
    ssid: _string(root, const ['ssid', 'wifi_ssid']),
    connected: _bool(root, const ['connected', 'up', 'is_up']),
  );
}

NetworkMetric? _wifiFromRecord(Map<String, Object?>? root) {
  if (root == null) return null;
  final metric = _networkFromRecord('wifi', root);
  return _hasNetworkMetric(metric) ? metric : null;
}

NetworkMetric? _firstWifiLike(List<NetworkMetric> network) {
  for (final item in network) {
    if (item.ssid != null || item.signalPercent != null) return item;
  }
  return null;
}

ProcessRow? _processFromRecord(Object? item) {
  final root = _record(item);
  final pid = _int(root, const ['pid', 'process_id']);
  if (pid == null) return null;
  final name =
      _string(root, const ['name', 'process', 'exe', 'program']) ?? 'pid $pid';
  final rssMb =
      _double(root, const [
        'memoryRssMb',
        'memory_rss_mb',
        'rss_mb',
        'memory_mb',
        'resident_mb',
      ]) ??
      _bytesToMb(_double(root, const ['rss', 'rss_bytes', 'memory_rss']));
  return ProcessRow(
    pid: pid,
    name: name,
    displayName: _string(root, const [
      'displayName',
      'display_name',
      'display',
    ]),
    ownerKind: _string(root, const ['ownerKind', 'owner_kind', 'owner']),
    username: _string(root, const ['username', 'user']),
    status: _string(root, const ['status', 'state']),
    cpuPercent: _double(root, const [
      'cpuPercent',
      'cpu_percent',
      'cpu',
      'cpu_usage_percent',
    ]),
    memoryPercent: _double(root, const [
      'memoryPercent',
      'memory_percent',
      'mem_percent',
      'memory',
    ]),
    memoryRssMb: rssMb,
    threads: _int(root, const ['threads', 'num_threads']),
    uptimeSeconds: _double(root, const ['uptime_seconds', 'age_seconds']),
    command: _command(root),
    raw: item,
  );
}

List<CpuCoreMetric> _normalizeCoreMetrics(Map<String, Object?>? root) {
  final raw =
      root?['cores'] ??
      root?['per_core'] ??
      root?['cpu_per_core'] ??
      root?['core_percent'];
  if (raw is! Iterable) return const <CpuCoreMetric>[];
  final cores = <CpuCoreMetric>[];
  var index = 0;
  for (final item in raw) {
    final id = index.toString();
    if (item is num && item.isFinite) {
      cores.add(
        CpuCoreMetric(
          id: id,
          label: 'CPU $id',
          percent: _clampPercent(item.toDouble()),
        ),
      );
    } else {
      final record = _record(item);
      if (record != null) {
        final coreId = _string(record, const ['id', 'name', 'label']) ?? id;
        cores.add(
          CpuCoreMetric(
            id: coreId,
            label: _string(record, const ['label', 'name']) ?? 'CPU $coreId',
            percent: _percent(record, const [
              'percent',
              'usage',
              'cpu_percent',
            ]),
            frequencyMhz: _double(record, const ['frequency_mhz', 'freq_mhz']),
          ),
        );
      }
    }
    index += 1;
  }
  return cores;
}

Map<String, double>? _corePercentMap(List<CpuCoreMetric> cores) {
  final values = <String, double>{};
  for (final core in cores) {
    final percent = core.percent;
    if (percent != null && percent.isFinite) values[core.id] = percent;
  }
  return values.isEmpty ? null : values;
}

List<double>? _normalizeLoadAverage(Object? value) {
  if (value is Iterable) {
    final values = value
        .map((item) => double.tryParse(item.toString()))
        .whereType<double>()
        .toList();
    return values.isEmpty ? null : values;
  }
  if (value is String) {
    final values = value
        .split(RegExp(r'[,\s]+'))
        .map(double.tryParse)
        .whereType<double>()
        .toList();
    return values.isEmpty ? null : values;
  }
  return null;
}

bool _hasDiskMetric(DiskMetric metric) {
  return metric.percent != null ||
      metric.totalGb != null ||
      metric.mount != null;
}

bool _looksLikeDisk(Map<String, Object?> root) {
  return const [
    'total',
    'total_gb',
    'used',
    'used_gb',
    'disk_percent',
    'disk_usage_percent',
    'mount',
  ].any(root.containsKey);
}

bool _hasNetworkMetric(NetworkMetric metric) {
  return metric.rxKbps != null ||
      metric.txKbps != null ||
      metric.signalPercent != null ||
      metric.address != null ||
      metric.ssid != null;
}

bool _looksLikeNetwork(Map<String, Object?> root) {
  return const [
    'rx_kbps',
    'tx_kbps',
    'address',
    'ip',
    'ssid',
    'signal_percent',
  ].any(root.containsKey);
}

double? _motorMean(List<MotorRow> motors) {
  final positions = motors
      .map((row) => row.position)
      .whereType<double>()
      .toList();
  if (positions.isEmpty) return null;
  return positions.reduce((a, b) => a + b) / positions.length;
}

ProcessRow? _maxProcessBy(
  List<ProcessRow> rows,
  double Function(ProcessRow) valueOf,
) {
  ProcessRow? best;
  var bestValue = double.negativeInfinity;
  for (final row in rows) {
    final value = valueOf(row);
    if (value > bestValue) {
      best = row;
      bestValue = value;
    }
  }
  return best;
}

String _processSearchText(ProcessRow row) {
  return '${row.pid} ${row.title} ${row.name} ${row.ownerKind ?? ''} ${row.command ?? ''} ${row.username ?? ''}'
      .toLowerCase();
}

Object? _unwrapData(Object? value, List<String> keys) {
  var current = value;
  for (final key in keys) {
    final root = _record(current);
    if (root == null || !root.containsKey(key)) continue;
    current = root[key];
  }
  final envelope = _record(current);
  if (envelope != null &&
      envelope.containsKey('ok') &&
      envelope.containsKey('data')) {
    return envelope['data'];
  }
  return current;
}

DateTime? _dateTime(Map<String, Object?>? record, List<String> keys) {
  final value = _double(record, keys);
  if (value == null) return null;
  if (value > 100000000000) {
    return DateTime.fromMillisecondsSinceEpoch(value.round());
  }
  if (value > 1000000000) {
    return DateTime.fromMillisecondsSinceEpoch((value * 1000).round());
  }
  return null;
}

double? _percent(Map<String, Object?>? record, List<String> keys) {
  final value = _double(record, keys);
  if (value == null) return null;
  if (value >= 0 && value <= 1) return _clampPercent(value * 100);
  return _clampPercent(value);
}

double? _ratioPercent(
  Map<String, Object?>? record,
  List<String> usedKeys,
  List<String> totalKeys,
) {
  final used = _double(record, usedKeys);
  final total = _double(record, totalKeys);
  if (used == null || total == null || total <= 0) return null;
  return _clampPercent(used / total * 100);
}

double? _mb(Map<String, Object?>? record, List<String> keys) {
  return _scaledBytes(record, keys, megabyte: true);
}

double? _gb(Map<String, Object?>? record, List<String> keys) {
  return _scaledBytes(record, keys, megabyte: false);
}

double? _scaledBytes(
  Map<String, Object?>? record,
  List<String> keys, {
  required bool megabyte,
}) {
  final value = _double(record, keys);
  if (value == null) return null;
  final joined = keys.join('_');
  if (joined.contains('_mb')) return megabyte ? value : value / 1024;
  if (joined.contains('_gb')) return megabyte ? value * 1024 : value;
  if (value > 1024 * 1024 * 20) {
    return megabyte ? value / (1024 * 1024) : value / (1024 * 1024 * 1024);
  }
  return value;
}

double? _bytesToMb(double? value) {
  if (value == null) return null;
  return value / (1024 * 1024);
}

double? _double(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is num && value.isFinite) return value.toDouble();
    if (value is String) {
      final normalized = value.trim().replaceAll('%', '');
      final parsed = double.tryParse(normalized);
      if (parsed != null && parsed.isFinite) return parsed;
    }
  }
  return null;
}

int? _int(Map<String, Object?>? record, List<String> keys) {
  return _double(record, keys)?.round();
}

String? _string(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value == null) continue;
    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return null;
}

bool? _bool(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is bool) return value;
    if (value is num) return value > 0;
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if (const [
        'true',
        'yes',
        'ok',
        'running',
        'ready',
        'connected',
        'up',
      ].contains(normalized)) {
        return true;
      }
      if (const [
        'false',
        'no',
        'error',
        'offline',
        'stopped',
        'down',
      ].contains(normalized)) {
        return false;
      }
    }
  }
  return null;
}

String? _command(Map<String, Object?>? root) {
  final command = _string(root, const ['command', 'cmd', 'cmdline']);
  if (command != null) return command;
  final cmdline = root?['cmdline'];
  if (cmdline is Iterable) {
    final text = cmdline.map((part) => part.toString()).join(' ').trim();
    return text.isEmpty ? null : text;
  }
  return null;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

double _clampPercent(double value) => value.clamp(0, 100).toDouble();
