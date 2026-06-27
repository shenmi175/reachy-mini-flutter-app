import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../services/monitoring/monitoring_snapshot.dart';
import '../../services/monitoring/snapshot_collector.dart';
import 'overview_summary.dart';

enum OverviewPollingStatus { idle, polling, ready, offline, error }

class OverviewState {
  const OverviewState({
    required this.status,
    required this.pollInFlight,
    required this.summaries,
    this.snapshot,
    this.lastUpdated,
    this.errorMessage,
  });

  factory OverviewState.initial() {
    return OverviewState(
      status: OverviewPollingStatus.idle,
      pollInFlight: false,
      summaries: summarizeOverview(null),
    );
  }

  final OverviewPollingStatus status;
  final bool pollInFlight;
  final MonitoringSnapshot? snapshot;
  final List<OverviewSummaryItem> summaries;
  final DateTime? lastUpdated;
  final String? errorMessage;

  OverviewState copyWith({
    OverviewPollingStatus? status,
    bool? pollInFlight,
    MonitoringSnapshot? snapshot,
    List<OverviewSummaryItem>? summaries,
    DateTime? lastUpdated,
    String? errorMessage,
    bool clearError = false,
  }) {
    return OverviewState(
      status: status ?? this.status,
      pollInFlight: pollInFlight ?? this.pollInFlight,
      snapshot: snapshot ?? this.snapshot,
      summaries: summaries ?? this.summaries,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    );
  }
}

class OverviewController extends ChangeNotifier {
  OverviewController({required this.collector, required this.eventLog});

  static const liveReconcileInterval = Duration(seconds: 30);

  final SnapshotCollector collector;
  final EventLogController eventLog;
  Timer? _timer;
  AppConfig _config = AppConfig.defaults();
  bool _periodic = false;
  bool _liveMode = false;
  bool _disposed = false;
  OverviewState _state = OverviewState.initial();
  String _failureSignature = '';

  OverviewState get state => _state;
  Duration get activePollInterval => _pollInterval;

  void start(AppConfig config, {bool periodic = true}) {
    _config = config;
    _periodic = periodic;
    _timer?.cancel();
    unawaited(refresh(manual: false));
    _restartTimer();
  }

  void stop() {
    _periodic = false;
    _timer?.cancel();
    _timer = null;
  }

  void setLiveMode(bool live) {
    if (_disposed || _liveMode == live) return;
    _liveMode = live;
    _restartTimer();
  }

  void applyLiveSnapshot(MonitoringSnapshot snapshot) {
    if (_disposed) return;
    final merged = _state.snapshot?.merge(snapshot) ?? snapshot;
    final failures = _failuresFor(merged);
    _setState(
      OverviewState(
        status: _statusFor(merged, failures),
        pollInFlight: _state.pollInFlight,
        snapshot: merged,
        summaries: summarizeOverview(merged),
        lastUpdated: merged.timestamp,
        errorMessage: failures.isEmpty ? null : failures.join(', '),
      ),
    );
  }

  Future<void> refresh({required bool manual}) async {
    if (_disposed) return;
    if (_state.pollInFlight) {
      if (manual) {
        eventLog.warn('已有轮询正在进行，已跳过本次刷新', tags: const ['overview']);
      }
      return;
    }

    _setState(
      _state.copyWith(
        status: OverviewPollingStatus.polling,
        pollInFlight: true,
        clearError: true,
      ),
    );

    try {
      final next = await collector.collect(_config, PollBucket.agent);
      if (_disposed) return;
      final failures = _failuresFor(next);
      final status = _statusFor(next, failures);
      final signature = failures.join('|');

      if (failures.isNotEmpty && (manual || signature != _failureSignature)) {
        eventLog.warn(
          'Agent snapshot 轮询完成，${failures.length} 个接口失败：${failures.join(', ')}',
          tags: failures,
        );
      } else if (failures.isEmpty && _failureSignature.isNotEmpty) {
        eventLog.info('Agent snapshot 轮询恢复：全部接口正常', tags: const ['overview']);
      } else if (manual) {
        eventLog.info('Agent snapshot 手动刷新完成', tags: const ['overview']);
      }
      _failureSignature = signature;

      _setState(
        OverviewState(
          status: status,
          pollInFlight: false,
          snapshot: next,
          summaries: summarizeOverview(next),
          lastUpdated: next.timestamp,
          errorMessage: failures.isEmpty ? null : failures.join(', '),
        ),
      );
    } catch (error) {
      if (_disposed) return;
      eventLog.error('Agent snapshot 轮询失败：$error', tags: const ['overview']);
      _setState(
        _state.copyWith(
          status: OverviewPollingStatus.offline,
          pollInFlight: false,
          errorMessage: error.toString(),
        ),
      );
    }
  }

  void _setState(OverviewState state) {
    _state = state;
    if (!_disposed) notifyListeners();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (!_periodic || _disposed) return;
    _timer = Timer.periodic(
      _pollInterval,
      (_) => unawaited(refresh(manual: false)),
    );
  }

  Duration get _pollInterval {
    if (_liveMode) return liveReconcileInterval;
    return Duration(milliseconds: _config.corePollIntervalMs);
  }

  List<String> _failuresFor(MonitoringSnapshot snapshot) {
    return snapshot.results.entries
        .where((entry) => entry.value.failed)
        .map((entry) => entry.key)
        .toList(growable: false)
      ..sort();
  }

  OverviewPollingStatus _statusFor(
    MonitoringSnapshot snapshot,
    List<String> failures,
  ) {
    if (snapshot.results.isEmpty) return OverviewPollingStatus.idle;
    if (failures.length == snapshot.results.length) {
      return OverviewPollingStatus.offline;
    }
    return failures.isEmpty
        ? OverviewPollingStatus.ready
        : OverviewPollingStatus.error;
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
