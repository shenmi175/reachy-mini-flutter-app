import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_summary.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';

void main() {
  test('summarizes empty snapshot as waiting state', () {
    final summaries = summarizeOverview(null);

    expect(summaries.map((summary) => summary.value), contains('Waiting'));
    expect(summaries, hasLength(3));
    expect(summaries.map((summary) => summary.id), [
      'summary.control_link',
      'summary.media',
      'summary.safety',
    ]);
  });

  test('summarizes online control link, media, and safety states', () {
    final timestamp = DateTime(2026, 6, 26, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
        'daemon.status': _result(true, timestamp, {'running': true}),
        'daemon.media': _result(true, timestamp, {'ready': true}),
        'daemon.running_moves': _result(true, timestamp, const []),
      },
    );

    final summaries = summarizeOverview(snapshot);

    expect(summaries[0].value, 'Ready');
    expect(summaries[1].value, 'Ready');
    expect(summaries[2].value, 'No active move');
  });

  test('summarizes failed agent as offline', () {
    final timestamp = DateTime(2026, 6, 26, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': _result(false, timestamp, null, error: 'offline'),
        'agent.snapshot': _result(false, timestamp, null, error: 'offline'),
      },
    );

    final summaries = summarizeOverview(snapshot);

    expect(summaries.first.value, 'Offline');
    expect(summaries.first.tone, OverviewSummaryTone.bad);
  });

  test('shows recovering agent as connecting before offline', () {
    final timestamp = DateTime(2026, 6, 26, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': _result(false, timestamp, null, error: 'offline'),
        'agent.snapshot': _result(false, timestamp, null, error: 'offline'),
      },
    );

    final agent = summarizeOverview(
      snapshot,
      recoveringEndpointIds: {'agent.health'},
      staleEndpointIds: {'agent.health'},
    ).first;

    expect(agent.value, 'Connecting');
    expect(agent.detail, 'attempting to reconnect');
    expect(agent.tone, OverviewSummaryTone.info);
    expect(agent.recovering, isTrue);
    expect(agent.stale, isTrue);
  });

  test('shows recovering daemon in the merged control link card', () {
    final timestamp = DateTime(2026, 6, 26, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
        'daemon.status': _result(true, timestamp, {'running': true}),
      },
    );

    final controlLink = summarizeOverview(
      snapshot,
      recoveringEndpointIds: {'daemon.status'},
      staleEndpointIds: {'daemon.status'},
    ).first;

    expect(controlLink.value, 'Connecting');
    expect(controlLink.detail, 'last stable: running: true');
    expect(controlLink.tone, OverviewSummaryTone.info);
    expect(controlLink.recovering, isTrue);
  });

  test('summarizes released media as unavailable recovery state', () {
    final timestamp = DateTime(2026, 6, 26, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
        'daemon.status': _result(true, timestamp, {
          'state': 'running',
          'media_released': true,
        }),
        'daemon.media': _result(true, timestamp, {
          'available': false,
          'released': true,
        }),
        'daemon.audio_mixer': _result(true, timestamp, {
          'activeSources': 0,
          'audiblePathReady': false,
        }),
        'daemon.running_moves': _result(true, timestamp, const []),
      },
    );

    final media = summarizeOverview(snapshot)[1];

    expect(media.value, 'Released');
    expect(media.detail, contains('released: true'));
    expect(media.detail, contains('available: false'));
    expect(media.detail, contains('audiblePathReady: false'));
    expect(media.tone, OverviewSummaryTone.warn);
  });

  test('marks stale active source count after media is released', () {
    final staleTimestamp = DateTime(2026, 6, 26, 10);
    final releasedTimestamp = staleTimestamp.add(const Duration(seconds: 3));
    final snapshot = MonitoringSnapshot(
      timestamp: releasedTimestamp,
      results: {
        'agent.health': _result(true, releasedTimestamp, {'version': '0.1.0'}),
        'daemon.status': _result(true, releasedTimestamp, {
          'state': 'running',
          'media_released': true,
        }),
        'daemon.media': _result(true, releasedTimestamp, {
          'available': false,
          'released': true,
        }),
        'daemon.audio_mixer': _result(true, staleTimestamp, {
          'activeSources': 1,
          'audiblePathReady': false,
        }),
        'daemon.running_moves': _result(true, releasedTimestamp, const []),
      },
    );

    final media = summarizeOverview(snapshot)[1];

    expect(media.value, 'Released');
    expect(media.detail, contains('activeSources: stale'));
    expect(media.detail, isNot(contains('activeSources: 1')));
  });

  test('keeps fresh non-zero active source count visible after release', () {
    final timestamp = DateTime(2026, 6, 26, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
        'daemon.status': _result(true, timestamp, {
          'state': 'running',
          'media_released': true,
        }),
        'daemon.media': _result(true, timestamp, {
          'available': false,
          'released': true,
        }),
        'daemon.audio_mixer': _result(true, timestamp, {
          'activeSources': 1,
          'audiblePathReady': false,
        }),
        'daemon.running_moves': _result(true, timestamp, const []),
      },
    );

    final media = summarizeOverview(snapshot)[1];

    expect(media.value, 'Released');
    expect(media.detail, contains('activeSources: 1'));
  });
}

ApiResult<Object?> _result(
  bool ok,
  DateTime timestamp,
  Object? data, {
  String? error,
}) {
  return ApiResult<Object?>(
    ok: ok,
    status: ok ? 200 : null,
    data: data,
    error: error,
    latencyMs: 1,
    timestamp: timestamp,
  );
}
