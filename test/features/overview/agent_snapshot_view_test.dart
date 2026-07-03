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
      'bluetooth': {'available': true},
      'audio': {
        'routes': [
          {'id': 'reachy'},
        ],
      },
      'audioMixer': {
        'available': true,
        'sources': [
          {'kind': 'bluetooth'},
        ],
      },
    });

    expect(snapshot.agentOk, isTrue);
    expect(snapshot.agentVersion, '0.2.0');
    expect(snapshot.robotState, 'running');
    expect(snapshot.robotReady, isTrue);
    expect(snapshot.runningMoves, ['wave']);
    expect(snapshot.media, {'ready': true});
    expect(snapshot.bluetooth, {'available': true});
    expect(snapshot.audio, {
      'routes': [
        {'id': 'reachy'},
      ],
    });
    expect(snapshot.audioMixer, {
      'available': true,
      'sources': [
        {'kind': 'bluetooth'},
      ],
    });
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

  test('does not treat robot ready false as daemon unreachable', () {
    final snapshot = normalizeAgentSnapshot({
      'agent': {'ok': true},
      'robot': {
        'state': 'running',
        'ready': false,
        'version': '1.8.4',
        'hardware_id': 'cf3869c442348893',
      },
    });
    final monitoring = agentSnapshotToMonitoringSnapshot(snapshot);
    final daemonStatus = monitoring.result('daemon.status');

    expect(snapshot.daemonReachable, isTrue);
    expect(snapshot.robotReady, isFalse);
    expect(daemonStatus?.ok, isTrue);
    expect(daemonStatus?.data, containsPair('running', true));
    expect(daemonStatus?.data, containsPair('ready', false));
  });

  test('maps normalized agent snapshot into monitoring endpoint results', () {
    final snapshot = agentSnapshotToMonitoringSnapshot(
      normalizeAgentSnapshot({
        'agent': {'ok': true},
        'robot': {'state': 'running', 'ready': true},
        'media': {'ready': true},
        'bluetooth': {'available': true},
        'audio': {
          'routes': [
            {'id': 'reachy'},
          ],
        },
        'audioMixer': {'running': true},
        'diagnostics': {
          'daemon': {
            'output_volume': {
              'ok': true,
              'payload': {'volume': 60},
            },
            'microphone_volume': {
              'ok': true,
              'payload': {'volume': 100},
            },
          },
        },
      }),
    );

    expect(snapshot.result('agent.health')?.ok, isTrue);
    expect(snapshot.result('daemon.status')?.ok, isTrue);
    expect(snapshot.result('daemon.running_moves')?.ok, isTrue);
    expect(snapshot.result('daemon.media')?.ok, isTrue);
    expect(snapshot.result('agent.bluetooth_status')?.ok, isTrue);
    expect(snapshot.result('agent.audio_routes')?.ok, isTrue);
    expect(snapshot.result('daemon.audio_mixer')?.data, {'running': true});
    expect(snapshot.result('daemon.output_volume')?.data, {
      'ok': true,
      'payload': {'volume': 60},
    });
    expect(snapshot.result('daemon.microphone_volume')?.data, {
      'ok': true,
      'payload': {'volume': 100},
    });
  });
}
