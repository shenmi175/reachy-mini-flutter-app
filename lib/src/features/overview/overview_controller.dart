import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/monitoring/agent_snapshot_view.dart';
import '../../services/monitoring/monitoring_snapshot.dart';
import '../../services/monitoring/snapshot_collector.dart';
import 'overview_summary.dart';

enum OverviewPollingStatus { idle, polling, ready, recovering, offline, error }

enum OverviewRecoveryMode {
  none,
  automaticReconnect,
  daemonRestart,
  agentRestart,
}

class OverviewState {
  const OverviewState({
    required this.status,
    required this.pollInFlight,
    required this.summaries,
    this.snapshot,
    this.latestProbeSnapshot,
    this.lastUpdated,
    this.latestProbeAt,
    this.errorMessage,
    this.staleEndpointIds = const <String>{},
    this.recoveringEndpointIds = const <String>{},
    this.confirmedFailedEndpointIds = const <String>{},
    this.failureCounts = const <String, int>{},
    this.successCounts = const <String, int>{},
    this.recoveryMode = OverviewRecoveryMode.none,
    this.recoveryDeadline,
    this.recoveryMinVisibleUntil,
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
  final MonitoringSnapshot? latestProbeSnapshot;
  final List<OverviewSummaryItem> summaries;
  final DateTime? lastUpdated;
  final DateTime? latestProbeAt;
  final String? errorMessage;
  final Set<String> staleEndpointIds;
  final Set<String> recoveringEndpointIds;
  final Set<String> confirmedFailedEndpointIds;
  final Map<String, int> failureCounts;
  final Map<String, int> successCounts;
  final OverviewRecoveryMode recoveryMode;
  final DateTime? recoveryDeadline;
  final DateTime? recoveryMinVisibleUntil;

  bool get isRecovering =>
      status == OverviewPollingStatus.recovering ||
      recoveryMode != OverviewRecoveryMode.none ||
      recoveringEndpointIds.isNotEmpty;

  bool get hasStaleData => staleEndpointIds.isNotEmpty;

  String? get recoveryLabel {
    final serviceLabel = switch (recoveryMode) {
      OverviewRecoveryMode.automaticReconnect => 'reconnecting',
      OverviewRecoveryMode.daemonRestart => 'daemon restarting',
      OverviewRecoveryMode.agentRestart => 'waiting for Agent reconnect',
      OverviewRecoveryMode.none => null,
    };
    if (serviceLabel != null) return serviceLabel;
    if (recoveringEndpointIds.isEmpty) return null;
    final endpoints = recoveringEndpointIds.toList(growable: false)..sort();
    return 'recovering: ${endpoints.join(', ')}';
  }

  OverviewState copyWith({
    OverviewPollingStatus? status,
    bool? pollInFlight,
    MonitoringSnapshot? snapshot,
    MonitoringSnapshot? latestProbeSnapshot,
    List<OverviewSummaryItem>? summaries,
    DateTime? lastUpdated,
    DateTime? latestProbeAt,
    String? errorMessage,
    Set<String>? staleEndpointIds,
    Set<String>? recoveringEndpointIds,
    Set<String>? confirmedFailedEndpointIds,
    Map<String, int>? failureCounts,
    Map<String, int>? successCounts,
    OverviewRecoveryMode? recoveryMode,
    DateTime? recoveryDeadline,
    DateTime? recoveryMinVisibleUntil,
    bool clearError = false,
    bool clearRecoveryDeadline = false,
    bool clearRecoveryMinVisibleUntil = false,
  }) {
    return OverviewState(
      status: status ?? this.status,
      pollInFlight: pollInFlight ?? this.pollInFlight,
      snapshot: snapshot ?? this.snapshot,
      latestProbeSnapshot: latestProbeSnapshot ?? this.latestProbeSnapshot,
      summaries: summaries ?? this.summaries,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      latestProbeAt: latestProbeAt ?? this.latestProbeAt,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      staleEndpointIds: staleEndpointIds ?? this.staleEndpointIds,
      recoveringEndpointIds:
          recoveringEndpointIds ?? this.recoveringEndpointIds,
      confirmedFailedEndpointIds:
          confirmedFailedEndpointIds ?? this.confirmedFailedEndpointIds,
      failureCounts: failureCounts ?? this.failureCounts,
      successCounts: successCounts ?? this.successCounts,
      recoveryMode: recoveryMode ?? this.recoveryMode,
      recoveryDeadline: clearRecoveryDeadline
          ? null
          : recoveryDeadline ?? this.recoveryDeadline,
      recoveryMinVisibleUntil: clearRecoveryMinVisibleUntil
          ? null
          : recoveryMinVisibleUntil ?? this.recoveryMinVisibleUntil,
    );
  }
}

class OverviewController extends ChangeNotifier {
  OverviewController({
    required this.collector,
    required this.eventLog,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const liveReconcileInterval = Duration(seconds: 30);
  static const failureConfirmThreshold = 3;
  static const successRecoveryThreshold = 2;
  static const serviceRecoveryMinVisibleWindow = Duration(seconds: 6);
  static const daemonRecoveryWindow = Duration(seconds: 210);
  static const agentRecoveryWindow = Duration(seconds: 60);

  final SnapshotCollector collector;
  final EventLogController eventLog;
  final DateTime Function() _now;
  Timer? _timer;
  AppConfig _config = AppConfig.defaults();
  bool _periodic = false;
  bool _liveMode = false;
  bool _disposed = false;
  OverviewState _state = OverviewState.initial();
  String _failureSignature = '';
  String _recoveringSignature = '';
  bool _automaticReconnectLocked = false;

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

  void beginServiceRecovery(OverviewRecoveryMode mode) {
    if (_disposed || mode == OverviewRecoveryMode.none) return;
    if (mode != OverviewRecoveryMode.automaticReconnect) {
      _automaticReconnectLocked = false;
    }
    final now = _now();
    final deadline = now.add(
      mode == OverviewRecoveryMode.daemonRestart
          ? daemonRecoveryWindow
          : agentRecoveryWindow,
    );
    final minVisibleUntil = now.add(serviceRecoveryMinVisibleWindow);
    final affected = _affectedEndpointsFor(mode, _state.snapshot);
    _setState(
      _state.copyWith(
        status: OverviewPollingStatus.recovering,
        staleEndpointIds: {..._state.staleEndpointIds, ...affected},
        recoveringEndpointIds: {..._state.recoveringEndpointIds, ...affected},
        recoveryMode: mode,
        recoveryDeadline: _laterDate(_state.recoveryDeadline, deadline),
        recoveryMinVisibleUntil: _laterDate(
          _state.recoveryMinVisibleUntil,
          minVisibleUntil,
        ),
        errorMessage: _recoveryMessage(mode),
      ),
    );
    eventLog.info(
      'Service recovery window started: ${mode.name}',
      source: 'flutter',
      category: 'runtime',
      state: 'recovering',
      tags: ['overview', mode.name],
    );
  }

  void clearServiceRecovery() {
    if (_disposed || _state.recoveryMode == OverviewRecoveryMode.none) return;
    _setState(
      _state.copyWith(
        recoveryMode: OverviewRecoveryMode.none,
        clearRecoveryDeadline: true,
        clearRecoveryMinVisibleUntil: true,
        clearError: _state.recoveringEndpointIds.isEmpty,
      ),
    );
  }

  void lockAutomaticReconnect() {
    if (_disposed) return;
    _automaticReconnectLocked = true;
    if (_state.recoveryMode == OverviewRecoveryMode.automaticReconnect) {
      _setState(
        _state.copyWith(
          recoveryMode: OverviewRecoveryMode.none,
          clearRecoveryDeadline: true,
          clearRecoveryMinVisibleUntil: true,
        ),
      );
    }
  }

  void resetAutomaticReconnectLock() {
    _automaticReconnectLocked = false;
  }

  void applyLiveSnapshot(MonitoringSnapshot snapshot) {
    if (_disposed) return;
    final current = _state.snapshot;
    if (current == null) {
      _setState(
        _state.copyWith(
          latestProbeSnapshot: snapshot,
          latestProbeAt: snapshot.timestamp,
        ),
      );
      return;
    }

    final displayResults = <String, ApiResult<Object?>>{...current.results};
    for (final entry in snapshot.results.entries) {
      if (_isLiveDisplayTelemetry(entry.key, entry.value)) {
        displayResults[entry.key] = entry.value;
      }
    }
    final displaySnapshot = MonitoringSnapshot(
      timestamp: current.timestamp,
      results: displayResults,
    );
    _setState(
      _state.copyWith(
        snapshot: displaySnapshot,
        latestProbeSnapshot: snapshot,
        latestProbeAt: snapshot.timestamp,
        summaries: summarizeOverview(
          displaySnapshot,
          staleEndpointIds: _state.staleEndpointIds,
          recoveringEndpointIds: _state.recoveringEndpointIds,
        ),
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
        status: _state.isRecovering
            ? OverviewPollingStatus.recovering
            : OverviewPollingStatus.polling,
        pollInFlight: true,
        clearError: !_state.isRecovering,
      ),
    );

    try {
      var next = await collector.collect(_config, PollBucket.agent);
      if (manual) {
        final inventory = await collector.collect(
          _config,
          PollBucket.inventory,
        );
        next = next.merge(inventory);
      }
      if (_disposed) return;
      _applyProbeSnapshot(next, manual: manual, fromLive: false);
    } catch (error) {
      if (_disposed) return;
      final result = failedSnapshotResult(error.toString());
      _applyProbeSnapshot(
        MonitoringSnapshot(
          timestamp: _now(),
          results: {'agent.health': result, 'agent.snapshot': result},
        ),
        manual: manual,
        fromLive: false,
      );
    }
  }

  void _applyProbeSnapshot(
    MonitoringSnapshot probe, {
    required bool manual,
    required bool fromLive,
  }) {
    final next = _stabilize(probe);
    final recoveringSignature = next.recoveringEndpointIds.join('|');
    final failureSignature = next.confirmedFailedEndpointIds.join('|');

    if (next.recoveringEndpointIds.isNotEmpty &&
        recoveringSignature != _recoveringSignature) {
      eventLog.warn(
        'Agent snapshot recovering: ${next.recoveringEndpointIds.join(', ')}',
        source: 'flutter',
        category: 'runtime',
        state: 'recovering',
        tags: ['overview', 'recovering'],
      );
    }
    if (next.confirmedFailedEndpointIds.isNotEmpty &&
        (manual || failureSignature != _failureSignature)) {
      eventLog.warn(
        'Agent snapshot confirmed failures: ${next.confirmedFailedEndpointIds.join(', ')}',
        source: 'flutter',
        category: 'runtime',
        state: 'degraded',
        tags: ['overview', 'confirmed-failure'],
      );
    } else if (next.confirmedFailedEndpointIds.isEmpty &&
        _failureSignature.isNotEmpty) {
      eventLog.info(
        'Agent snapshot recovered: confirmed failures cleared',
        source: 'flutter',
        category: 'runtime',
        state: 'recovered',
        tags: const ['overview'],
      );
    } else if (manual && next.recoveringEndpointIds.isEmpty) {
      eventLog.info('Agent snapshot 手动刷新完成', tags: const ['overview']);
    }

    _recoveringSignature = recoveringSignature;
    _failureSignature = failureSignature;
    _setState(next);
  }

  OverviewState _stabilize(MonitoringSnapshot probe) {
    final previous = _state.snapshot;
    final previousResults =
        previous?.results ?? const <String, ApiResult<Object?>>{};
    final displayResults = <String, ApiResult<Object?>>{...previousResults};
    final failureCounts = <String, int>{..._state.failureCounts};
    final successCounts = <String, int>{..._state.successCounts};
    final stale = <String>{};
    final recovering = <String>{};
    final confirmed = <String>{};
    final ids = <String>{...previousResults.keys, ...probe.results.keys};
    final recoveryExpired = _recoveryExpired();
    final recoveryWindowActive =
        _state.recoveryMode != OverviewRecoveryMode.none && !recoveryExpired;

    if (_probeHasAgentTransportFailure(probe) ||
        _state.recoveryMode == OverviewRecoveryMode.agentRestart) {
      ids.addAll(_agentTransportRecoveryEndpointIds);
      ids.addAll(previousResults.keys);
    }
    if (_probeHasDaemonUnavailable(probe) ||
        _state.recoveryMode == OverviewRecoveryMode.daemonRestart) {
      ids.addAll(_daemonRecoveryEndpointIds);
      ids.addAll(previousResults.keys.where(_isDaemonRelatedEndpoint));
    }

    for (final endpointId in ids) {
      final raw = probe.results[endpointId];
      final missingFailure =
          raw == null && _missingMeansTransientFailure(endpointId, probe);
      if (raw == null && !missingFailure) {
        if (_isRecoveryPlaceholder(previousResults[endpointId])) {
          displayResults.remove(endpointId);
          failureCounts.remove(endpointId);
          successCounts.remove(endpointId);
        }
        continue;
      }

      if (raw != null && !_isUnhealthy(endpointId, raw)) {
        final wasRecovering =
            _state.recoveringEndpointIds.contains(endpointId) ||
            _state.staleEndpointIds.contains(endpointId) ||
            _state.confirmedFailedEndpointIds.contains(endpointId) ||
            _isRecoveryTarget(_state.recoveryMode, endpointId);
        failureCounts.remove(endpointId);
        if (wasRecovering) {
          final nextSuccess = (successCounts[endpointId] ?? 0) + 1;
          successCounts[endpointId] = nextSuccess;
          if (nextSuccess < successRecoveryThreshold) {
            final previousResult = previousResults[endpointId];
            displayResults[endpointId] = previousResult ?? raw;
            recovering.add(endpointId);
            if (previousResult != null) stale.add(endpointId);
            continue;
          }
        } else {
          successCounts.remove(endpointId);
        }
        displayResults[endpointId] = raw;
        continue;
      }

      successCounts.remove(endpointId);
      final nextFailure = (failureCounts[endpointId] ?? 0) + 1;
      failureCounts[endpointId] = nextFailure;
      final previousResult = previousResults[endpointId];
      if (recoveryWindowActive &&
          _isRecoveryTarget(_state.recoveryMode, endpointId)) {
        recovering.add(endpointId);
        if (previousResult != null) {
          displayResults[endpointId] = previousResult;
          stale.add(endpointId);
        } else if (raw != null) {
          displayResults[endpointId] = raw;
        } else {
          displayResults[endpointId] = failedSnapshotResult(
            'probing during recovery',
            timestamp: probe.timestamp,
          );
        }
        continue;
      }
      if (nextFailure >= failureConfirmThreshold) {
        if (raw != null) {
          displayResults[endpointId] = raw;
        } else {
          displayResults[endpointId] = failedSnapshotResult(
            'missing during recovery',
            timestamp: probe.timestamp,
          );
        }
        confirmed.add(endpointId);
        continue;
      }

      recovering.add(endpointId);
      if (previousResult != null) {
        displayResults[endpointId] = previousResult;
        stale.add(endpointId);
      } else if (raw != null) {
        displayResults[endpointId] = raw;
      } else {
        displayResults[endpointId] = failedSnapshotResult(
          'probing during recovery',
          timestamp: probe.timestamp,
        );
      }
    }

    var recoveryMode = _state.recoveryMode;
    DateTime? recoveryDeadline = _state.recoveryDeadline;
    DateTime? recoveryMinVisibleUntil = _state.recoveryMinVisibleUntil;
    if (!recoveryExpired &&
        recoveryMode == OverviewRecoveryMode.none &&
        !_automaticReconnectLocked &&
        confirmed.any(_isCriticalEndpoint)) {
      final now = _now();
      recoveryMode = OverviewRecoveryMode.automaticReconnect;
      recoveryDeadline = now.add(agentRecoveryWindow);
      recoveryMinVisibleUntil = now.add(serviceRecoveryMinVisibleWindow);
      final affected = _affectedEndpointsFor(
        recoveryMode,
        MonitoringSnapshot(timestamp: probe.timestamp, results: displayResults),
      );
      for (final endpointId in affected) {
        recovering.add(endpointId);
        final previousResult = previousResults[endpointId];
        if (previousResult != null) {
          displayResults[endpointId] = previousResult;
          stale.add(endpointId);
        } else if (displayResults.containsKey(endpointId)) {
          stale.add(endpointId);
        }
      }
    }

    if (recoveryExpired) {
      if (_state.recoveryMode == OverviewRecoveryMode.automaticReconnect) {
        _automaticReconnectLocked = true;
      }
      recoveryMode = OverviewRecoveryMode.none;
      recoveryDeadline = null;
      recoveryMinVisibleUntil = null;
    } else if (recoveryMode != OverviewRecoveryMode.none &&
        _serviceRecoveryStable(
          recoveryMode,
          recovering,
          confirmed,
          successCounts,
        )) {
      final stableMode = recoveryMode;
      recoveryMode = OverviewRecoveryMode.none;
      recoveryDeadline = null;
      recoveryMinVisibleUntil = null;
      recovering.removeWhere((endpointId) {
        return _isRecoveryTarget(stableMode, endpointId);
      });
      displayResults.removeWhere((_, result) => _isRecoveryPlaceholder(result));
    } else if (recoveryMode != OverviewRecoveryMode.none) {
      final affected = _affectedEndpointsFor(
        recoveryMode,
        MonitoringSnapshot(timestamp: probe.timestamp, results: displayResults),
      );
      recovering.addAll(affected);
      stale.addAll(affected.where(displayResults.containsKey));
    }

    final displaySnapshot = displayResults.isEmpty
        ? null
        : MonitoringSnapshot(
            timestamp: probe.timestamp,
            results: displayResults,
          );
    final status = _statusFor(
      displaySnapshot,
      recovering,
      confirmed,
      recoveryMode,
    );
    final errorMessage = _messageFor(
      status,
      recovering,
      confirmed,
      recoveryMode,
      recoveryExpired: recoveryExpired,
    );

    return OverviewState(
      status: status,
      pollInFlight: false,
      snapshot: displaySnapshot,
      latestProbeSnapshot: probe,
      summaries: summarizeOverview(
        displaySnapshot,
        staleEndpointIds: stale,
        recoveringEndpointIds: recovering,
      ),
      lastUpdated: displaySnapshot?.timestamp ?? _state.lastUpdated,
      latestProbeAt: probe.timestamp,
      errorMessage: errorMessage,
      staleEndpointIds: Set.unmodifiable(stale),
      recoveringEndpointIds: Set.unmodifiable(recovering),
      confirmedFailedEndpointIds: Set.unmodifiable(confirmed),
      failureCounts: Map.unmodifiable(failureCounts),
      successCounts: Map.unmodifiable(successCounts),
      recoveryMode: recoveryMode,
      recoveryDeadline: recoveryDeadline,
      recoveryMinVisibleUntil: recoveryMinVisibleUntil,
    );
  }

  bool _probeHasAgentTransportFailure(MonitoringSnapshot probe) {
    final agent = probe.result('agent.health');
    return agent != null && agent.failed;
  }

  bool _probeHasDaemonUnavailable(MonitoringSnapshot probe) {
    final daemon = probe.result('daemon.status');
    if (daemon != null) return _isUnhealthy('daemon.status', daemon);
    final agentSnapshot = probe.result('agent.snapshot');
    if (agentSnapshot == null || agentSnapshot.failed) return false;
    return _isUnhealthy('agent.snapshot', agentSnapshot);
  }

  bool _missingMeansTransientFailure(
    String endpointId,
    MonitoringSnapshot probe,
  ) {
    if (_state.recoveryMode == OverviewRecoveryMode.automaticReconnect ||
        _state.recoveryMode == OverviewRecoveryMode.agentRestart) {
      return _isAgentOrDaemonEndpoint(endpointId);
    }
    if (_probeHasAgentTransportFailure(probe)) {
      return _isAgentOrDaemonEndpoint(endpointId);
    }
    if (_state.recoveryMode == OverviewRecoveryMode.daemonRestart) {
      return _isDaemonRelatedEndpoint(endpointId);
    }
    if (_probeHasDaemonUnavailable(probe)) {
      return _isDaemonRelatedEndpoint(endpointId);
    }
    return false;
  }

  bool _isUnhealthy(String endpointId, ApiResult<Object?> result) {
    if (result.failed) return true;
    if (endpointId == 'agent.snapshot') {
      final data = result.data;
      if (data is AgentSnapshotView) {
        return data.daemonReachable == false;
      }
      return _readBool(_record(data), const [
            'daemonReachable',
            'daemon_reachable',
          ]) ==
          false;
    }
    if (endpointId == 'daemon.status') {
      final record = _record(result.data);
      final reachable = _readBool(record, const [
        'daemonReachable',
        'daemon_reachable',
        'running',
        'ready',
        'is_running',
      ]);
      return reachable == false;
    }
    return false;
  }

  OverviewPollingStatus _statusFor(
    MonitoringSnapshot? displaySnapshot,
    Set<String> recovering,
    Set<String> confirmed,
    OverviewRecoveryMode recoveryMode,
  ) {
    if (recoveryMode != OverviewRecoveryMode.none ||
        recovering.any(_isCriticalEndpoint)) {
      return OverviewPollingStatus.recovering;
    }
    if (displaySnapshot == null || displaySnapshot.results.isEmpty) {
      return confirmed.isEmpty
          ? OverviewPollingStatus.idle
          : OverviewPollingStatus.offline;
    }
    if (confirmed.any(_isCriticalEndpoint)) {
      return OverviewPollingStatus.offline;
    }
    final failed = displaySnapshot.results.entries
        .where((entry) => entry.value.failed)
        .map((entry) => entry.key)
        .toSet();
    if (failed.any(_isCriticalEndpoint)) return OverviewPollingStatus.offline;
    final optionalFailures = displaySnapshot.results.entries
        .where((entry) => entry.value.failed)
        .toList(growable: false);
    if (optionalFailures.isNotEmpty ||
        recovering.isNotEmpty ||
        confirmed.isNotEmpty) {
      return OverviewPollingStatus.error;
    }
    return OverviewPollingStatus.ready;
  }

  String? _messageFor(
    OverviewPollingStatus status,
    Set<String> recovering,
    Set<String> confirmed,
    OverviewRecoveryMode recoveryMode, {
    required bool recoveryExpired,
  }) {
    if (recoveryExpired) return 'service recovery timed out';
    if (recoveryMode != OverviewRecoveryMode.none) {
      return _recoveryMessage(recoveryMode);
    }
    if (recovering.isNotEmpty) {
      return 'recovering: ${recovering.join(', ')}';
    }
    if (confirmed.isNotEmpty) {
      return 'confirmed failure: ${confirmed.join(', ')}';
    }
    if (status == OverviewPollingStatus.error) {
      return 'degraded';
    }
    return null;
  }

  bool _serviceRecoveryStable(
    OverviewRecoveryMode mode,
    Set<String> recovering,
    Set<String> confirmed,
    Map<String, int> successCounts,
  ) {
    if (mode == OverviewRecoveryMode.none) return true;
    if (!_recoveryMinVisibleElapsed()) return false;
    if (confirmed.any(_isCriticalEndpoint)) return false;
    if (mode == OverviewRecoveryMode.automaticReconnect) {
      return (successCounts['agent.health'] ?? 0) >= successRecoveryThreshold &&
          !recovering.contains('agent.health') &&
          (successCounts['daemon.status'] ?? 0) >= successRecoveryThreshold &&
          !recovering.contains('daemon.status');
    }
    if (mode == OverviewRecoveryMode.agentRestart) {
      return (successCounts['agent.health'] ?? 0) >= successRecoveryThreshold &&
          !recovering.contains('agent.health');
    }
    return (successCounts['daemon.status'] ?? 0) >= successRecoveryThreshold &&
        !recovering.contains('daemon.status') &&
        (successCounts['agent.health'] ?? 0) >= successRecoveryThreshold;
  }

  bool _recoveryExpired() {
    final deadline = _state.recoveryDeadline;
    return deadline != null && !_now().isBefore(deadline);
  }

  bool _recoveryMinVisibleElapsed() {
    final until = _state.recoveryMinVisibleUntil;
    return until == null || !_now().isBefore(until);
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

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

Set<String> _affectedEndpointsFor(
  OverviewRecoveryMode mode,
  MonitoringSnapshot? snapshot,
) {
  final ids = snapshot?.results.keys.toSet() ?? <String>{};
  return switch (mode) {
    OverviewRecoveryMode.none => const <String>{},
    OverviewRecoveryMode.automaticReconnect =>
      ids.where(_isAgentOrDaemonEndpoint).toSet(),
    OverviewRecoveryMode.agentRestart =>
      ids.where(_isAgentOrDaemonEndpoint).toSet(),
    OverviewRecoveryMode.daemonRestart =>
      ids
          .where(
            (id) =>
                id == 'agent.health' ||
                id == 'agent.snapshot' ||
                _isDaemonRelatedEndpoint(id),
          )
          .toSet(),
  };
}

DateTime _laterDate(DateTime? current, DateTime next) {
  if (current == null || next.isAfter(current)) return next;
  return current;
}

const _agentTransportRecoveryEndpointIds = <String>{
  'agent.health',
  'agent.snapshot',
  'daemon.status',
  'daemon.media',
  'daemon.audio_mixer',
  'daemon.running_moves',
};

const _daemonRecoveryEndpointIds = <String>{
  'daemon.status',
  'daemon.media',
  'daemon.audio_mixer',
  'daemon.running_moves',
};

String _recoveryMessage(OverviewRecoveryMode mode) {
  return switch (mode) {
    OverviewRecoveryMode.daemonRestart => 'daemon restart in progress',
    OverviewRecoveryMode.automaticReconnect => 'reconnecting',
    OverviewRecoveryMode.agentRestart => 'waiting for Agent reconnect',
    OverviewRecoveryMode.none => 'recovering',
  };
}

bool _isAgentOrDaemonEndpoint(String endpointId) {
  return endpointId.startsWith('agent.') ||
      _isDaemonRelatedEndpoint(endpointId);
}

bool _isRecoveryTarget(OverviewRecoveryMode mode, String endpointId) {
  return switch (mode) {
    OverviewRecoveryMode.none => false,
    OverviewRecoveryMode.automaticReconnect => _isAgentOrDaemonEndpoint(
      endpointId,
    ),
    OverviewRecoveryMode.agentRestart => _isAgentOrDaemonEndpoint(endpointId),
    OverviewRecoveryMode.daemonRestart =>
      endpointId == 'agent.health' ||
          endpointId == 'agent.snapshot' ||
          _isDaemonRelatedEndpoint(endpointId),
  };
}

bool _isDaemonRelatedEndpoint(String endpointId) {
  return endpointId.startsWith('daemon.') ||
      endpointId == 'agent.robot' ||
      endpointId == 'agent.moves';
}

bool _isCriticalEndpoint(String endpointId) {
  if (_isOptionalEndpoint(endpointId)) return false;
  return endpointId == 'agent.health' || endpointId == 'daemon.status';
}

bool _isOptionalEndpoint(String endpointId) {
  return endpointId.startsWith('agent.live.') ||
      endpointId == 'agent.snapshot' ||
      endpointId == 'daemon.audio_mixer';
}

bool _isRecoveryPlaceholder(ApiResult<Object?>? result) {
  return result?.error == 'probing during recovery';
}

bool _isLiveDisplayTelemetry(String endpointId, ApiResult<Object?> result) {
  if (result.failed) return false;
  if (_isCriticalEndpoint(endpointId)) return false;
  return endpointId.startsWith('agent.live.') ||
      endpointId == 'agent.robot' ||
      endpointId == 'agent.moves' ||
      endpointId == 'agent.apps' ||
      endpointId == 'daemon.media' ||
      endpointId == 'daemon.camera' ||
      endpointId == 'daemon.running_moves';
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

bool? _readBool(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is bool) return value;
    if (value is num) return value > 0;
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if (const [
        'true',
        'yes',
        'ok',
        'running',
        'ready',
        'connected',
      ].contains(normalized)) {
        return true;
      }
      if (const [
        'false',
        'no',
        'error',
        'offline',
        'stopped',
        'unreachable',
      ].contains(normalized)) {
        return false;
      }
    }
  }
  return null;
}
