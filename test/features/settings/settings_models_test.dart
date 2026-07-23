import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/settings/settings_models.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/runtime/edge_runtime_controller.dart';

void main() {
  test('parses settings exclusively from the Edge unified status', () {
    final timestamp = DateTime.utc(2026, 7, 18, 9, 30);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'edge.status': ApiResult<Object?>(
          ok: true,
          status: 200,
          latencyMs: 7,
          timestamp: timestamp,
          data: {
            'observedAt': '2026-07-18T09:29:58Z',
            'service': {'status': 'running', 'version': '0.4.0'},
            'connections': {
              'robotDaemon': {
                'state': 'online',
                'url': 'http://192.168.1.108:8000',
                'latencyMs': 11,
              },
              'machineAgent': {
                'state': 'online',
                'url': 'http://192.168.1.108:8044',
                'latencyMs': 13,
                'health': {'version': '0.3.45'},
                'snapshot': {
                  'robot': {
                    'name': 'Reachy Mini Wireless',
                    'hardware_id': 'reachy-mini-001',
                    'wlan_ip': '192.168.1.108',
                    'version': '1.8.4',
                    'motor_control_mode': 'disabled',
                  },
                  'apps': {
                    'current': {'name': 'teleop', 'state': 'running'},
                  },
                },
              },
            },
            'media': {
              'audio': {
                'outputVolume': {'volume': 62},
                'microphoneVolume': {'volume': 100},
              },
            },
          },
        ),
      },
    );

    final data = SettingsViewData.fromSnapshot(snapshot);

    expect(data.robotName, 'Reachy Mini Wireless');
    expect(data.hardwareId, 'reachy-mini-001');
    expect(data.wlanIp, '192.168.1.108');
    expect(data.daemonVersion, '1.8.4');
    expect(data.agentVersion, '0.3.45');
    expect(data.edgeVersion, '0.4.0');
    expect(data.edgeConnection, SettingsConnectionStatus.connected);
    expect(data.agentConnection, SettingsConnectionStatus.connected);
    expect(data.daemonConnection, SettingsConnectionStatus.connected);
    expect(data.daemonLatencyMs, 11);
    expect(data.agentLatencyMs, 13);
    expect(data.outputVolume, 62);
    expect(data.microphoneVolume, 100);
    expect(data.motorMode, 'disabled');
    expect(data.activeAppName, 'teleop');
    expect(data.observedAt, DateTime.utc(2026, 7, 18, 9, 29, 58));
  });

  test('native offline state overrides a stale online Edge snapshot', () {
    final timestamp = DateTime.utc(2026, 7, 22, 14, 30);
    final online = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'edge.status': ApiResult<Object?>(
          ok: true,
          status: 200,
          latencyMs: 5,
          timestamp: timestamp,
          data: {
            'observedAt': timestamp.toIso8601String(),
            'service': {'status': 'running', 'version': '0.4.0'},
            'connections': {
              'machineAgent': {
                'state': 'online',
                'snapshot': {
                  'robot': {
                    'name': 'Reachy Mini Wireless',
                    'hardware_id': 'robot-1',
                  },
                },
              },
              'robotDaemon': {'state': 'online'},
            },
          },
        ),
      },
    );
    final failedProbe = ApiResult<Object?>(
      ok: false,
      status: 503,
      latencyMs: 2,
      timestamp: timestamp.add(const Duration(seconds: 1)),
      error: 'connection refused',
    );

    final data = SettingsViewData.fromSources(
      snapshot: online,
      latestEdgeResult: failedProbe,
      edgeStale: true,
      runtime: const EdgeRuntimeState(
        status: EdgeRuntimeStatus.offline,
        desiredState: 'off',
        phase: 'off',
      ),
    );

    expect(data.edgeConnection, SettingsConnectionStatus.disconnected);
    expect(data.agentConnection, SettingsConnectionStatus.disconnected);
    expect(data.daemonConnection, SettingsConnectionStatus.disconnected);
    expect(data.robotName, 'Reachy Mini Wireless');
    expect(data.hardwareId, 'robot-1');
    expect(data.lastKnown, isTrue);
  });

  test(
    'native transition and fault states never reuse online service state',
    () {
      final timestamp = DateTime.utc(2026, 7, 22, 14, 30);
      final snapshot = MonitoringSnapshot(
        timestamp: timestamp,
        results: {
          'edge.status': ApiResult<Object?>(
            ok: true,
            status: 200,
            latencyMs: 5,
            timestamp: timestamp,
            data: {
              'service': {'status': 'running'},
              'connections': {
                'machineAgent': {'state': 'online'},
                'robotDaemon': {'state': 'online'},
              },
            },
          ),
        },
      );

      SettingsViewData viewFor(EdgeRuntimeStatus status) =>
          SettingsViewData.fromSources(
            snapshot: snapshot,
            latestEdgeResult: snapshot.result('edge.status'),
            runtime: EdgeRuntimeState(status: status, phase: status.name),
          );

      for (final status in [
        EdgeRuntimeStatus.checking,
        EdgeRuntimeStatus.startingRuntime,
        EdgeRuntimeStatus.startingLiveKit,
        EdgeRuntimeStatus.startingEdge,
      ]) {
        expect(
          viewFor(status).edgeConnection,
          SettingsConnectionStatus.checking,
        );
      }
      for (final status in [
        EdgeRuntimeStatus.stopping,
        EdgeRuntimeStatus.offline,
        EdgeRuntimeStatus.partial,
        EdgeRuntimeStatus.faulted,
      ]) {
        final data = viewFor(status);
        expect(data.edgeConnection, SettingsConnectionStatus.disconnected);
        expect(data.agentConnection, SettingsConnectionStatus.disconnected);
        expect(data.daemonConnection, SettingsConnectionStatus.disconnected);
      }
      expect(
        viewFor(EdgeRuntimeStatus.degraded).edgeConnection,
        SettingsConnectionStatus.degraded,
      );
    },
  );

  test(
    'failed Edge transport disconnects downstream services while native is on',
    () {
      final timestamp = DateTime.utc(2026, 7, 22, 14, 30);
      final stable = MonitoringSnapshot(
        timestamp: timestamp,
        results: {
          'edge.status': ApiResult<Object?>(
            ok: true,
            status: 200,
            latencyMs: 5,
            timestamp: timestamp,
            data: {
              'service': {'status': 'running'},
              'connections': {
                'machineAgent': {'state': 'online'},
                'robotDaemon': {'state': 'online'},
              },
            },
          ),
        },
      );
      final failed = ApiResult<Object?>(
        ok: false,
        status: 503,
        latencyMs: 1,
        timestamp: timestamp.add(const Duration(seconds: 1)),
        error: 'connection refused',
      );

      final data = SettingsViewData.fromSources(
        snapshot: stable,
        latestEdgeResult: failed,
        runtime: const EdgeRuntimeState(
          status: EdgeRuntimeStatus.online,
          desiredState: 'on',
          phase: 'running',
        ),
      );

      expect(data.edgeConnection, SettingsConnectionStatus.disconnected);
      expect(data.agentConnection, SettingsConnectionStatus.disconnected);
      expect(data.daemonConnection, SettingsConnectionStatus.disconnected);
      expect(data.lastKnown, isTrue);
    },
  );

  test('clamps invalid upstream volume values to the official range', () {
    final timestamp = DateTime.utc(2026, 7, 18);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'edge.status': ApiResult<Object?>(
          ok: true,
          latencyMs: 1,
          timestamp: timestamp,
          data: {
            'media': {
              'audio': {
                'outputVolume': {'volume': -5},
                'microphoneVolume': {'volume': 130},
              },
            },
          },
        ),
      },
    );

    final data = SettingsViewData.fromSnapshot(snapshot);

    expect(data.outputVolume, 0);
    expect(data.microphoneVolume, 100);
  });
}
