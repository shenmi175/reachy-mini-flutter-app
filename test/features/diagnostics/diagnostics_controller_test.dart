import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/diagnostics/diagnostics_controller.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/agent_snapshot_view.dart';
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

  test('shows structured Edge issues and every media pipeline stage', () {
    final timestamp = DateTime(2026, 7, 20, 10);
    final snapshot = MonitoringSnapshot(
      timestamp: timestamp,
      results: {
        'edge.status': ApiResult<Object?>(
          ok: true,
          timestamp: timestamp,
          latencyMs: 3,
          data: {
            'issues': [
              {
                'severity': 'error',
                'code': 'edge_native_video_publish_failed',
                'component': 'edge',
                'stage': 'videoPublish',
                'summary': 'Video publishing timed out',
                'consecutiveFailures': 4,
                'blockingCapabilities': ['live_video'],
              },
            ],
            'media': {
              'pipeline': [
                {
                  'id': 'decodedVideo',
                  'state': 'ready',
                  'required': true,
                  'evidence': {'decodedFrames': 42},
                },
                {
                  'id': 'nativePublisher',
                  'state': 'failed',
                  'required': true,
                  'evidence': {'publishedFrames': 0},
                },
              ],
              'video': {
                'bridge': {'publisherPublishedFrames': 0},
              },
            },
            'host': {'runtimeProvider': 'windows_native'},
          },
        ),
      },
    );

    expect(
      diagnosticIssues(snapshot).single.code,
      'edge_native_video_publish_failed',
    );
    final pipeline = mediaPipelineRows(snapshot);
    expect(pipeline, hasLength(2));
    expect(pipeline.last.state, 'failed');
    expect(
      endpointChecklistRows(snapshot).map((row) => row.id),
      contains('media.nativePublisher'),
    );
    expect(
      diagnosticRawIds(snapshot),
      containsAll(<String>[
        'edge.status',
        'edge.media.bridge',
        'host.backend.controller',
      ]),
    );
    expect(
      compactJson(selectedRawResult(snapshot, 'edge.media.bridge')),
      contains('publisherPublishedFrames'),
    );
  });

  test('serializes normalized agent snapshots instead of Instance of text', () {
    final view = AgentSnapshotView(
      timestamp: DateTime(2026, 7, 20),
      agentOk: true,
      raw: const {'ok': true, 'source': 'agent'},
    );

    final text = compactJson(view);

    expect(text, contains('"source": "agent"'));
    expect(text, isNot(contains('Instance of')));
  });
}
