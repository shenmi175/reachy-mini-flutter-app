import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/diagnostics/diagnostics_controller.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';

void main() {
  test('filters visible events by level and query', () {
    final log = EventLogController()
      ..info('configuration loaded', tags: const ['config'])
      ..warn('agent degraded', tags: const ['agent'])
      ..error('command failed', tags: const ['command']);
    final controller = DiagnosticsController(eventLog: log)
      ..setEventFilter(EventLogFilter.warn)
      ..setEventQuery('agent');

    final visible = controller.visibleEvents(log.entries);

    expect(visible, hasLength(1));
    expect(visible.single.message, 'agent degraded');
  });

  test('endpoint checklist rows reflect snapshot result state', () {
    final timestamp = DateTime(2026, 6, 27, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'agent.health': ApiResult<Object?>(
          ok: true,
          status: 200,
          latencyMs: 7,
          timestamp: timestamp,
        ),
        'daemon.status': ApiResult<Object?>(
          ok: false,
          status: 503,
          latencyMs: 10,
          timestamp: timestamp,
          error: 'daemon offline',
        ),
      },
    );

    final rows = endpointChecklistRows(snapshot);
    final agent = rows.firstWhere((row) => row.id == 'agent.health');
    final daemon = rows.firstWhere((row) => row.id == 'daemon.status');

    expect(agent.ok, isTrue);
    expect(agent.latencyMs, 7);
    expect(daemon.ok, isFalse);
    expect(daemon.detail, 'daemon offline');
  });

  test('selected raw result returns current endpoint payload', () {
    final timestamp = DateTime(2026, 6, 27, 10);
    final result = ApiResult<Object?>(
      ok: true,
      latencyMs: 5,
      timestamp: timestamp,
      data: {'ok': true},
    );
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {'agent.snapshot': result},
    );

    expect(selectedRawResult(snapshot, 'agent.snapshot'), same(result));
    expect(compactJson(result), contains('"ok": true'));
  });
}
