import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/telemetry_models.dart';

void main() {
  test('normalizes system metrics from common shapes', () {
    final metrics = normalizeSystemMetrics({
      'system': {
        'cpu': 0.5,
        'memory_used': 4,
        'memory_total': 8,
        'disk_percent': '75%',
        'temperature_c': 42.5,
      },
    }, latencyMs: 13);

    expect(metrics, isNotNull);
    expect(metrics!.cpuPercent, 50);
    expect(metrics.memoryPercent, 50);
    expect(metrics.diskPercent, 75);
    expect(metrics.temperatureC, 42.5);
    expect(metrics.latencyMs, 13);
  });

  test('normalizes Reachy Agent nested system metrics', () {
    final metrics = normalizeSystemMetrics({
      'timestamp': 1782500656201,
      'cpu': {'percent': 48.5, 'temperature_c': 46.3},
      'memory': {'total_mb': 3796.7, 'used_mb': 1080.3, 'percent': 28.5},
      'disks': [
        {'name': 'root', 'mount': '/', 'percent': 69.6},
      ],
    }, latencyMs: 21);

    expect(metrics, isNotNull);
    expect(metrics!.cpuPercent, 48.5);
    expect(metrics.memoryPercent, 28.5);
    expect(metrics.diskPercent, 69.6);
    expect(metrics.temperatureC, 46.3);
    expect(metrics.latencyMs, 21);
  });

  test('normalizes motor rows from maps and lists', () {
    final rows = normalizeMotorRows({
      'robot': {
        'motors': {
          'neck.yaw': {
            'position': 1.2,
            'target_position': 1.5,
            'temperature': 35,
            'voltage': 12.1,
            'mode': 'ready',
          },
        },
      },
    });

    expect(rows, hasLength(1));
    expect(rows.single.name, 'neck.yaw');
    expect(rows.single.position, 1.2);
    expect(rows.single.target, 1.5);
    expect(rows.single.temperatureC, 35);
    expect(rows.single.voltage, 12.1);
    expect(rows.single.mode, 'ready');
  });

  test('normalizes v2 disk network process and pose data', () {
    final metrics = normalizeSystemMetricsV2({
      'cpu': {
        'percent': 40,
        'cores': [
          {'id': '0', 'percent': 20},
          {'id': '1', 'percent': 60},
        ],
      },
      'memory': {'percent': 30},
      'disks': [
        {'name': 'root', 'mount': '/', 'percent': 70, 'read_kbps': 12},
      ],
      'network': [
        {
          'name': 'wlan0',
          'ip': '192.168.1.108',
          'rx_kbps': 5,
          'tx_kbps': 6,
          'signal_percent': 80,
        },
      ],
    });
    final processes = normalizeProcessRows({
      'processes': [
        {
          'pid': 1,
          'name': 'python',
          'display_name': 'Reachy daemon',
          'owner_kind': 'reachy-daemon',
          'cpu_percent': 10,
          'rss': 1048576,
          'cmdline': ['python', '-m', 'reachy_mini.daemon.app.main'],
        },
        {'pid': 2, 'name': 'agent', 'cpu_percent': 80, 'memory_percent': 5},
      ],
    });
    final pose = extractPose({
      'head': {'yaw': 1.5, 'pitch': -2.0},
    });

    expect(metrics?.cpuCores, hasLength(2));
    expect(metrics?.disks.single.readKbps, 12);
    expect(metrics?.network.single.rxKbps, 5);
    expect(metrics?.wifi?.signalPercent, 80);
    expect(processes.first.name, 'agent');
    expect(processes.last.name, 'python');
    expect(processes.last.displayName, 'Reachy daemon');
    expect(processes.last.title, 'Reachy daemon');
    expect(
      filterAndSortProcessRows(processes, 'reachy-daemon', ProcessSortKey.cpu),
      hasLength(1),
    );
    expect(pose.yaw, 1.5);
    expect(pose.pitch, -2.0);
  });

  test('builds trend point from monitoring snapshot', () {
    final timestamp = DateTime(2026, 6, 26, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': _result(true, timestamp, {'ok': true}, latencyMs: 8),
        'daemon.status': _result(true, timestamp, {'running': true}),
        'agent.system': _result(true, timestamp, {'cpu_percent': 80}),
      },
    );

    final point = snapshotToTrendPoint(snapshot);

    expect(point.timestamp, timestamp);
    expect(point.agentOnline, isTrue);
    expect(point.daemonOnline, isTrue);
    expect(point.metrics?.cpuPercent, 80);
    expect(point.metrics?.latencyMs, 8);
  });
}

ApiResult<Object?> _result(
  bool ok,
  DateTime timestamp,
  Object? data, {
  int latencyMs = 1,
}) {
  return ApiResult<Object?>(
    ok: ok,
    status: ok ? 200 : null,
    data: data,
    latencyMs: latencyMs,
    timestamp: timestamp,
  );
}
