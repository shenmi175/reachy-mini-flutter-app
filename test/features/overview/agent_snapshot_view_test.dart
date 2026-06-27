import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/agent_snapshot_view.dart';

void main() {
  test('normalizes raw snapshot payload', () {
    final snapshot = normalizeAgentSnapshot({
      'timestamp': 1782453600000,
      'agent': {'ok': true, 'version': '0.2.0'},
      'robot': {
        'state': 'running',
        'ready': true,
        'running_moves': ['wave'],
      },
      'media': {'ready': true},
    });

    expect(snapshot.agentOk, isTrue);
    expect(snapshot.agentVersion, '0.2.0');
    expect(snapshot.robotState, 'running');
    expect(snapshot.robotReady, isTrue);
    expect(snapshot.runningMoves, ['wave']);
    expect(snapshot.media, {'ready': true});
  });

  test('unwraps payload, data, and snapshot envelopes', () {
    final snapshot = normalizeAgentSnapshot({
      'payload': {
        'data': {
          'snapshot': {
            'agent': {'healthy': false, 'message': 'down'},
          },
        },
      },
    });

    expect(snapshot.agentOk, isFalse);
    expect(snapshot.agentMessage, 'down');
  });

  test('maps normalized agent snapshot into monitoring endpoint results', () {
    final snapshot = agentSnapshotToMonitoringSnapshot(
      normalizeAgentSnapshot({
        'agent': {'ok': true},
        'robot': {'state': 'running', 'ready': true},
        'media': {'ready': true},
      }),
    );

    expect(snapshot.result('agent.health')?.ok, isTrue);
    expect(snapshot.result('daemon.status')?.ok, isTrue);
    expect(snapshot.result('daemon.running_moves')?.ok, isTrue);
    expect(snapshot.result('daemon.media')?.ok, isTrue);
  });
}
