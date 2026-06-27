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
