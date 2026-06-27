import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_summary.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';

void main() {
  test('summarizes empty snapshot as waiting state', () {
    final summaries = summarizeOverview(null);

    expect(summaries.map((summary) => summary.value), contains('Waiting'));
    expect(summaries, hasLength(4));
  });

  test('summarizes online agent, daemon, media, and safety states', () {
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

    expect(summaries[0].value, 'Connected');
    expect(summaries[1].value, 'Running');
    expect(summaries[2].value, 'Ready');
    expect(summaries[3].value, 'No active move');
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
