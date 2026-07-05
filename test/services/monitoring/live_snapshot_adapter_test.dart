import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/live_models.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/live_snapshot_adapter.dart';

void main() {
  test('merges full live snapshot into monitoring results', () {
    final snapshot = mergeLiveSnapshot(
      null,
      const LiveEventEnvelope(
        raw: {},
        type: 'snapshot',
        payload: {
          'agent': {'ok': true, 'version': '0.1.0'},
          'robot': {'state': 'running', 'ready': true},
          'system': {'cpu_percent': 12},
        },
      ),
    );

    expect(snapshot.result('agent.health')?.ok, isTrue);
    expect(snapshot.result('agent.snapshot')?.ok, isTrue);
    expect(snapshot.result('daemon.status')?.ok, isTrue);
    expect(snapshot.result('agent.system')?.data, {'cpu_percent': 12});
  });

  test('robot topic updates robot and daemon status', () {
    final snapshot = mergeLiveSnapshot(
      null,
      const LiveEventEnvelope(
        raw: {},
        topic: LiveTopic.robot,
        type: 'update',
        payload: {
          'state': 'running',
          'motors': [
            {'name': 'neck.yaw', 'position': 1.2},
          ],
        },
      ),
    );

    expect(snapshot.result('agent.health')?.ok, isTrue);
    expect(snapshot.result('agent.robot')?.ok, isTrue);
    expect(snapshot.result('daemon.status')?.data, {
      'state': 'running',
      'running': true,
    });
  });

  test('robot topic ready false does not mark daemon as unreachable', () {
    final snapshot = mergeLiveSnapshot(
      null,
      const LiveEventEnvelope(
        raw: {},
        topic: LiveTopic.robot,
        type: 'update',
        payload: {'state': 'running', 'ready': false},
      ),
    );

    expect(snapshot.result('daemon.status')?.data, {
      'state': 'running',
      'running': true,
      'ready': false,
    });
  });

  test('error live envelope is scoped to live diagnostics', () {
    final snapshot = mergeLiveSnapshot(
      null,
      const LiveEventEnvelope(
        raw: {},
        topic: LiveTopic.system,
        type: 'error',
        payload: {'message': 'offline'},
      ),
    );

    expect(snapshot.result('agent.health'), isNull);
    expect(snapshot.result('agent.snapshot'), isNull);
    expect(snapshot.result('agent.live.system.error')?.ok, isFalse);
    expect(snapshot.result('agent.live.system.error')?.error, 'offline');
  });
}
