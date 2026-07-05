import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/agent_snapshot_view.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/runtime_mode.dart';

void main() {
  test('detects active runtime by default', () {
    final snapshot = _snapshot({
      'agent.health': _result(true, {'ok': true}),
      'daemon.status': _result(true, {'state': 'running'}),
    });

    expect(inferRuntimeMode(snapshot), RuntimeMode.active);
  });

  test(
    'treats daemon state running as active even when running flag is false',
    () {
      final snapshot = _snapshot({
        'agent.health': _result(true, {'ok': true}),
        'daemon.status': _result(true, {'state': 'running', 'running': false}),
      });

      expect(inferRuntimeMode(snapshot), RuntimeMode.active);
    },
  );

  test(
    'prefers fresh daemon status over stale agent snapshot reachability',
    () {
      final snapshot = _snapshot({
        'agent.health': _result(true, {'ok': true}),
        'daemon.status': _result(true, {'state': 'running', 'running': true}),
        'agent.snapshot': _result(true, {'daemonReachable': false}),
      });

      expect(inferRuntimeMode(snapshot), RuntimeMode.active);
    },
  );

  test('detects deep standby from daemon state and media release', () {
    expect(
      inferRuntimeMode(
        _snapshot({
          'agent.health': _result(true, {'ok': true}),
          'daemon.status': _result(true, {'state': 'stopped'}),
        }),
      ),
      RuntimeMode.deepStandby,
    );
    expect(
      inferRuntimeMode(
        _snapshot({
          'agent.health': _result(true, {'ok': true}),
          'daemon.media': _result(true, {'released': true}),
        }),
      ),
      RuntimeMode.deepStandby,
    );
  });

  test('media released overrides running daemon and robot state', () {
    expect(
      inferRuntimeMode(
        _snapshot({
          'agent.health': _result(true, {'ok': true}),
          'daemon.status': _result(true, {
            'state': 'running',
            'running': true,
            'media_released': true,
          }),
        }),
      ),
      RuntimeMode.deepStandby,
    );

    expect(
      inferRuntimeMode(
        _snapshot({
          'agent.health': _result(true, {'ok': true}),
          'agent.snapshot': _result(
            true,
            AgentSnapshotView(
              timestamp: DateTime(2026, 6, 27, 10),
              agentOk: true,
              raw: {
                'data': {
                  'robot': {'state': 'running'},
                  'media': {'released': true},
                },
              },
              robotState: 'running',
              media: {'released': true, 'available': false},
            ),
          ),
        }),
      ),
      RuntimeMode.deepStandby,
    );

    expect(
      inferRuntimeMode(
        _snapshot({
          'agent.health': _result(true, {'ok': true}),
          'daemon.status': _result(true, {'state': 'running'}),
          'daemon.media': _result(true, {'released': true}),
        }),
      ),
      RuntimeMode.deepStandby,
    );
  });

  test('detects daemon unreachable', () {
    expect(
      inferRuntimeMode(_snapshot({'agent.health': _result(false, null)})),
      RuntimeMode.daemonUnreachable,
    );
  });

  test('keeps active runtime when only optional testbench is offline', () {
    expect(
      inferRuntimeMode(
        _snapshot({
          'agent.health': _result(true, {'ok': true}),
          'daemon.status': _result(true, {'state': 'running'}),
          'testbench.connection': _result(false, null),
        }),
      ),
      RuntimeMode.active,
    );
  });
}

MonitoringSnapshot _snapshot(Map<String, ApiResult<Object?>> results) {
  return MonitoringSnapshot(
    timestamp: DateTime(2026, 6, 27, 10),
    results: results,
  );
}

ApiResult<Object?> _result(bool ok, Object? data) {
  return ApiResult<Object?>(
    ok: ok,
    status: ok ? 200 : 503,
    data: data,
    error: ok ? null : 'offline',
    latencyMs: 10,
    timestamp: DateTime(2026, 6, 27, 10),
  );
}
