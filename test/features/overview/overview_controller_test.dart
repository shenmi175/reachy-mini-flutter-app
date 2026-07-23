import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_controller.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/monitoring_snapshot.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/snapshot_collector.dart';

void main() {
  test(
    'start immediately refreshes snapshot without periodic polling when disabled',
    () async {
      final collector = _CountingCollector(_onlineSnapshot());
      final controller = OverviewController(
        collector: collector,
        eventLog: EventLogController(),
      );

      controller.start(defaultAppConfig, periodic: false);
      await _flushAsync();

      expect(collector.count, 1);
      expect(controller.state.status, OverviewPollingStatus.ready);
      controller.dispose();
    },
  );

  test('manual refresh is skipped while a poll is already in flight', () async {
    final completer = Completer<MonitoringSnapshot>();
    final collector = _PendingCollector(completer);
    final eventLog = EventLogController();
    final controller = OverviewController(
      collector: collector,
      eventLog: eventLog,
    );

    final first = controller.refresh(manual: false);
    await _flushAsync();
    await controller.refresh(manual: true);

    expect(collector.count, 1);
    expect(eventLog.entries.first.level, EventLogLevel.warn);

    completer.complete(_onlineSnapshot());
    await first;
    controller.dispose();
  });

  test('periodic polling repeats using config interval', () async {
    final collector = _CountingCollector(_onlineSnapshot());
    final controller = OverviewController(
      collector: collector,
      eventLog: EventLogController(),
    );

    controller.start(
      defaultAppConfig.copyWith(corePollIntervalMs: 500),
      periodic: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 1100));

    expect(collector.count, greaterThanOrEqualTo(2));
    controller.dispose();
  });

  test('live mode switches polling interval to reconcile cadence', () async {
    final collector = _CountingCollector(_onlineSnapshot());
    final controller = OverviewController(
      collector: collector,
      eventLog: EventLogController(),
    );

    controller.start(
      defaultAppConfig.copyWith(corePollIntervalMs: 700),
      periodic: false,
    );
    controller.setLiveMode(true);

    expect(
      controller.activePollInterval,
      OverviewController.liveReconcileInterval,
    );

    controller.setLiveMode(false);
    expect(controller.activePollInterval, const Duration(milliseconds: 700));
    controller.dispose();
  });

  test('dispose ignores late responses', () async {
    final completer = Completer<MonitoringSnapshot>();
    final collector = _PendingCollector(completer);
    final controller = OverviewController(
      collector: collector,
      eventLog: EventLogController(),
    );

    final future = controller.refresh(manual: false);
    await _flushAsync();
    controller.dispose();
    completer.complete(_onlineSnapshot());
    await future;

    expect(controller.state.status, OverviewPollingStatus.polling);
  });

  test('keeps last stable snapshot during transient failures', () async {
    final clock = _FakeClock(DateTime(2026, 6, 26, 10));
    final controller = OverviewController(
      collector: _QueueCollector([
        _onlineSnapshot(),
        _offlineSnapshot(),
        _offlineSnapshot(),
        _offlineSnapshot(),
        _offlineSnapshot(),
      ]),
      eventLog: EventLogController(),
      now: clock.now,
    );

    await controller.refresh(manual: false);
    expect(controller.state.status, OverviewPollingStatus.ready);
    expect(controller.state.snapshot?.result('daemon.status')?.ok, isTrue);

    await controller.refresh(manual: true);
    expect(controller.state.status, OverviewPollingStatus.recovering);
    expect(controller.state.hasStaleData, isTrue);
    expect(controller.state.snapshot?.result('daemon.status')?.ok, isTrue);

    await controller.refresh(manual: true);
    expect(controller.state.status, OverviewPollingStatus.recovering);

    await controller.refresh(manual: true);
    expect(controller.state.status, OverviewPollingStatus.recovering);
    expect(
      controller.state.recoveryMode,
      OverviewRecoveryMode.automaticReconnect,
    );
    expect(
      controller.state.confirmedFailedEndpointIds,
      contains('agent.health'),
    );

    clock.advance(
      OverviewController.agentRecoveryWindow + const Duration(seconds: 1),
    );
    await controller.refresh(manual: true);
    expect(controller.state.status, OverviewPollingStatus.offline);

    controller.dispose();
  });

  test(
    'first transient Agent failure renders recovering placeholders',
    () async {
      final controller = OverviewController(
        collector: _QueueCollector([_offlineSnapshot()]),
        eventLog: EventLogController(),
      );

      await controller.refresh(manual: true);

      expect(controller.state.status, OverviewPollingStatus.recovering);
      expect(controller.state.snapshot?.result('daemon.status'), isNotNull);
      expect(controller.state.summaries[0].value, 'Connecting');
      expect(controller.state.summaries[1].value, 'Confirming');
      expect(controller.state.confirmedFailedEndpointIds, isEmpty);

      controller.dispose();
    },
  );

  test(
    'snapshot failure with healthy Agent does not enter global recovery',
    () async {
      final timestamp = DateTime(2026, 6, 26, 10);
      final controller = OverviewController(
        collector: _QueueCollector([
          MonitoringSnapshot(
            timestamp: timestamp,
            results: {
              'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
              'agent.snapshot': _result(
                false,
                timestamp,
                null,
                error: 'request timed out after 5000ms',
              ),
            },
          ),
          MonitoringSnapshot(
            timestamp: timestamp,
            results: {
              'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
              'agent.snapshot': _result(
                false,
                timestamp,
                null,
                error: 'request timed out after 5000ms',
              ),
            },
          ),
          MonitoringSnapshot(
            timestamp: timestamp,
            results: {
              'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
              'agent.snapshot': _result(
                false,
                timestamp,
                null,
                error: 'request timed out after 5000ms',
              ),
            },
          ),
        ]),
        eventLog: EventLogController(),
      );

      await controller.refresh(manual: true);
      expect(controller.state.status, OverviewPollingStatus.error);
      expect(controller.state.snapshot?.result('agent.health')?.ok, isTrue);

      await controller.refresh(manual: true);
      await controller.refresh(manual: true);

      expect(controller.state.status, OverviewPollingStatus.error);
      expect(controller.state.snapshot?.result('agent.health')?.ok, isTrue);
      expect(controller.state.recoveryMode, OverviewRecoveryMode.none);
      expect(
        controller.state.confirmedFailedEndpointIds,
        contains('agent.snapshot'),
      );
      expect(
        controller.state.confirmedFailedEndpointIds,
        isNot(contains('agent.health')),
      );

      controller.dispose();
    },
  );

  test('requires two successful probes before clearing recovery', () async {
    final controller = OverviewController(
      collector: _QueueCollector([
        _onlineSnapshot(),
        _offlineSnapshot(),
        _onlineSnapshot(),
        _onlineSnapshot(),
      ]),
      eventLog: EventLogController(),
    );

    await controller.refresh(manual: false);
    await controller.refresh(manual: true);
    expect(controller.state.status, OverviewPollingStatus.recovering);

    await controller.refresh(manual: true);
    expect(controller.state.status, OverviewPollingStatus.recovering);

    await controller.refresh(manual: true);
    expect(controller.state.status, OverviewPollingStatus.ready);
    expect(controller.state.hasStaleData, isFalse);

    controller.dispose();
  });

  test(
    'service recovery window stays active until stable probes return',
    () async {
      final clock = _FakeClock(DateTime(2026, 6, 26, 10));
      final controller = OverviewController(
        collector: _QueueCollector([
          _onlineSnapshot(),
          _onlineSnapshot(),
          _onlineSnapshot(),
        ]),
        eventLog: EventLogController(),
        now: clock.now,
      );

      controller.beginServiceRecovery(OverviewRecoveryMode.daemonRestart);
      expect(controller.state.status, OverviewPollingStatus.recovering);

      await controller.refresh(manual: true);
      expect(controller.state.status, OverviewPollingStatus.recovering);

      await controller.refresh(manual: true);
      expect(controller.state.status, OverviewPollingStatus.recovering);
      expect(controller.state.recoveryMode, OverviewRecoveryMode.daemonRestart);

      clock.advance(OverviewController.serviceRecoveryMinVisibleWindow);
      await controller.refresh(manual: true);
      expect(controller.state.status, OverviewPollingStatus.ready);
      expect(controller.state.recoveryMode, OverviewRecoveryMode.none);

      controller.dispose();
    },
  );

  test(
    'daemon recovery window keeps last-good snapshot through failures',
    () async {
      final clock = _FakeClock(DateTime(2026, 6, 26, 10));
      final controller = OverviewController(
        collector: _QueueCollector([
          _onlineSnapshot(),
          _offlineSnapshot(),
          _offlineSnapshot(),
          _offlineSnapshot(),
          _onlineSnapshot(),
          _onlineSnapshot(),
        ]),
        eventLog: EventLogController(),
        now: clock.now,
      );

      await controller.refresh(manual: false);
      controller.beginServiceRecovery(OverviewRecoveryMode.daemonRestart);

      await controller.refresh(manual: true);
      await controller.refresh(manual: true);
      await controller.refresh(manual: true);

      expect(controller.state.status, OverviewPollingStatus.recovering);
      expect(controller.state.confirmedFailedEndpointIds, isEmpty);
      expect(controller.state.snapshot?.result('agent.health')?.ok, isTrue);
      expect(controller.state.snapshot?.result('daemon.status')?.ok, isTrue);
      expect(controller.state.staleEndpointIds, contains('daemon.status'));

      clock.advance(OverviewController.serviceRecoveryMinVisibleWindow);
      await controller.refresh(manual: true);
      expect(controller.state.status, OverviewPollingStatus.recovering);

      await controller.refresh(manual: true);
      expect(controller.state.status, OverviewPollingStatus.ready);
      expect(controller.state.recoveryMode, OverviewRecoveryMode.none);

      controller.dispose();
    },
  );

  test(
    'live snapshot does not clear automatic reconnect readiness state',
    () async {
      final clock = _FakeClock(DateTime(2026, 6, 26, 10));
      final controller = OverviewController(
        collector: _QueueCollector([
          _onlineSnapshot(),
          _offlineSnapshot(),
          _offlineSnapshot(),
          _offlineSnapshot(),
          _onlineSnapshot(),
          _onlineSnapshot(),
        ]),
        eventLog: EventLogController(),
        now: clock.now,
      );

      await controller.refresh(manual: false);
      await controller.refresh(manual: true);
      await controller.refresh(manual: true);
      await controller.refresh(manual: true);

      expect(controller.state.status, OverviewPollingStatus.recovering);
      expect(
        controller.state.recoveryMode,
        OverviewRecoveryMode.automaticReconnect,
      );

      controller.applyLiveSnapshot(_liveRecoverySnapshot());

      expect(controller.state.status, OverviewPollingStatus.recovering);
      expect(
        controller.state.recoveryMode,
        OverviewRecoveryMode.automaticReconnect,
      );
      expect(controller.state.successCounts['agent.health'], isNull);
      expect(controller.state.snapshot?.result('agent.health')?.ok, isTrue);

      clock.advance(OverviewController.serviceRecoveryMinVisibleWindow);
      await controller.refresh(manual: true);
      expect(controller.state.status, OverviewPollingStatus.recovering);

      await controller.refresh(manual: true);
      expect(controller.state.status, OverviewPollingStatus.ready);
      expect(controller.state.recoveryMode, OverviewRecoveryMode.none);

      controller.dispose();
    },
  );

  test('expired automatic reconnect cannot be recreated by polling', () async {
    final clock = _FakeClock(DateTime(2026, 6, 26, 10));
    final controller = OverviewController(
      collector: _QueueCollector([
        _offlineSnapshot(),
        _offlineSnapshot(),
        _offlineSnapshot(),
        _offlineSnapshot(),
        _offlineSnapshot(),
      ]),
      eventLog: EventLogController(),
      now: clock.now,
    );

    await controller.refresh(manual: true);
    await controller.refresh(manual: true);
    await controller.refresh(manual: true);
    expect(
      controller.state.recoveryMode,
      OverviewRecoveryMode.automaticReconnect,
    );

    clock.advance(OverviewController.agentRecoveryWindow);
    await controller.refresh(manual: true);
    expect(controller.state.recoveryMode, OverviewRecoveryMode.none);

    await controller.refresh(manual: true);
    expect(controller.state.recoveryMode, OverviewRecoveryMode.none);
    expect(controller.state.isRecovering, isFalse);
    controller.dispose();
  });
}

class _FakeClock {
  _FakeClock(this.value);

  DateTime value;

  DateTime now() => value;

  void advance(Duration duration) {
    value = value.add(duration);
  }
}

class _CountingCollector implements SnapshotCollector {
  _CountingCollector(this.snapshot);

  final MonitoringSnapshot snapshot;
  int count = 0;

  @override
  Future<MonitoringSnapshot> collect(
    AppConfig config,
    PollBucket bucket,
  ) async {
    count += 1;
    return snapshot;
  }
}

class _PendingCollector implements SnapshotCollector {
  _PendingCollector(this.completer);

  final Completer<MonitoringSnapshot> completer;
  int count = 0;

  @override
  Future<MonitoringSnapshot> collect(AppConfig config, PollBucket bucket) {
    count += 1;
    return completer.future;
  }
}

class _QueueCollector implements SnapshotCollector {
  _QueueCollector(this.snapshots);

  final List<MonitoringSnapshot> snapshots;
  int index = 0;

  @override
  Future<MonitoringSnapshot> collect(
    AppConfig config,
    PollBucket bucket,
  ) async {
    if (bucket != PollBucket.agent) {
      return MonitoringSnapshot(
        timestamp: DateTime(2026, 6, 26, 10),
        results: const {},
      );
    }
    final safeIndex = index < snapshots.length ? index : snapshots.length - 1;
    final current = snapshots[safeIndex];
    index += 1;
    return current;
  }
}

MonitoringSnapshot _onlineSnapshot() {
  final timestamp = DateTime(2026, 6, 26, 10);
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {
      'agent.health': _result(true, timestamp, {'version': '0.1.0'}),
      'agent.snapshot': _result(true, timestamp, {
        'agent': {'ok': true},
      }),
      'daemon.status': _result(true, timestamp, {'running': true}),
    },
  );
}

MonitoringSnapshot _offlineSnapshot() {
  final timestamp = DateTime(2026, 6, 26, 10);
  final result = _result(false, timestamp, null, error: 'offline');
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {'agent.health': result, 'agent.snapshot': result},
  );
}

MonitoringSnapshot _liveRecoverySnapshot() {
  final timestamp = DateTime(2026, 6, 26, 10);
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {
      'agent.health': _result(true, timestamp, {'version': 'live'}),
      'agent.snapshot': _result(true, timestamp, {
        'agent': {'ok': true},
      }),
      'daemon.status': _result(true, timestamp, {'running': true}),
      'agent.live.robot': _result(true, timestamp, {
        'pose': {'yaw': 0.1},
      }),
    },
  );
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

Future<void> _flushAsync() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}
