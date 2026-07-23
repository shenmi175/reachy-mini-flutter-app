import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../services/metrics/metrics_models.dart';
import '../../services/metrics/metrics_repository.dart';

class TrendsState {
  const TrendsState({
    required this.view,
    required this.range,
    this.payloads = const <MetricsView, MetricsPayload>{},
    this.loading = false,
    this.error,
    this.errorCode,
    this.updatedAt,
    this.stale = false,
    this.lastSuccessfulAt,
    this.consecutiveFailures = 0,
  });

  factory TrendsState.initial() {
    return const TrendsState(
      view: MetricsView.overview,
      range: MetricsRange.live,
    );
  }

  final MetricsView view;
  final MetricsRange range;
  final Map<MetricsView, MetricsPayload> payloads;
  final bool loading;
  final String? error;
  final String? errorCode;
  final DateTime? updatedAt;
  final bool stale;
  final DateTime? lastSuccessfulAt;
  final int consecutiveFailures;

  MetricsPayload? get activePayload => payloads[view];

  TrendsState copyWith({
    MetricsView? view,
    MetricsRange? range,
    Map<MetricsView, MetricsPayload>? payloads,
    bool? loading,
    String? error,
    String? errorCode,
    bool clearError = false,
    DateTime? updatedAt,
    bool? stale,
    DateTime? lastSuccessfulAt,
    int? consecutiveFailures,
  }) {
    return TrendsState(
      view: view ?? this.view,
      range: range ?? this.range,
      payloads: payloads ?? this.payloads,
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
      errorCode: clearError ? null : errorCode ?? this.errorCode,
      updatedAt: updatedAt ?? this.updatedAt,
      stale: stale ?? this.stale,
      lastSuccessfulAt: lastSuccessfulAt ?? this.lastSuccessfulAt,
      consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
    );
  }
}

class TrendsController extends ChangeNotifier {
  TrendsController({
    required this.repository,
    this.eventLog,
    this.pollInterval = const Duration(seconds: 5),
    this.degradedPollInterval = const Duration(seconds: 2),
  });

  final MetricsRepository repository;
  final EventLogController? eventLog;
  final Duration pollInterval;
  final Duration degradedPollInterval;

  AppConfig _config = AppConfig.defaults();
  Timer? _timer;
  bool _disposed = false;
  bool _inFlight = false;
  bool _refreshPending = false;
  bool _running = false;
  TrendsState _state = TrendsState.initial();

  TrendsState get state => _state;

  void start(AppConfig config) {
    _config = config;
    _running = true;
    _timer?.cancel();
    unawaited(refresh());
  }

  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
  }

  void setView(MetricsView view) {
    if (_state.view == view) return;
    _setState(
      _state.copyWith(
        view: view,
        loading: _state.payloads[view] == null,
        clearError: true,
        stale: false,
        consecutiveFailures: 0,
      ),
    );
    unawaited(refresh());
  }

  void setRange(MetricsRange range) {
    if (_state.range == range) return;
    _setState(
      TrendsState(
        view: _state.view,
        range: range,
        payloads: const <MetricsView, MetricsPayload>{},
        loading: true,
      ),
    );
    unawaited(refresh());
  }

  Future<void> refresh() async {
    if (_disposed) return;
    if (_inFlight) {
      _refreshPending = true;
      return;
    }
    _timer?.cancel();
    _inFlight = true;
    final showInitialLoading =
        _state.activePayload == null && _state.error == null;
    _setState(
      _state.copyWith(
        loading: showInitialLoading,
        clearError: showInitialLoading,
      ),
    );
    final view = _state.view;
    final range = _state.range;
    try {
      final payload = await repository.fetchRecent(
        _config,
        view: view,
        range: range,
      );
      if (_disposed) return;
      final currentPayload = _state.payloads[view];
      final responseIsActive = _state.view == view && _state.range == range;
      final preserveLastGood =
          currentPayload != null && currentPayload.hasData && !payload.hasData;
      final failed = payload.error != null;
      final successfulAt = payload.hasData && !failed
          ? DateTime.now()
          : _state.lastSuccessfulAt;
      final nextPayloads = Map<MetricsView, MetricsPayload>.from(
        _state.payloads,
      );
      if (!preserveLastGood) {
        nextPayloads[view] = payload;
      }
      _setState(
        _state.copyWith(
          payloads: nextPayloads,
          loading: responseIsActive ? false : _state.loading,
          error: responseIsActive ? payload.error : null,
          errorCode: responseIsActive ? payload.errorCode : null,
          clearError: responseIsActive && !failed,
          updatedAt: DateTime.now(),
          stale: responseIsActive && failed && preserveLastGood,
          lastSuccessfulAt: successfulAt,
          consecutiveFailures: responseIsActive
              ? failed
                    ? _state.consecutiveFailures + 1
                    : 0
              : _state.consecutiveFailures,
        ),
      );
      if (payload.error != null) {
        eventLog?.warn(
          'Netdata metrics degraded: ${payload.error}',
          tags: const ['metrics'],
        );
      }
    } catch (error) {
      if (_disposed) return;
      _setState(
        _state.copyWith(
          loading: false,
          error: error.toString(),
          errorCode: 'metrics_request_exception',
          stale: _state.activePayload?.hasData == true,
          consecutiveFailures: _state.consecutiveFailures + 1,
        ),
      );
      eventLog?.warn(
        'Netdata metrics request failed: $error',
        tags: const ['metrics'],
      );
    } finally {
      _inFlight = false;
      if (_refreshPending && !_disposed) {
        _refreshPending = false;
        unawaited(refresh());
      } else {
        _scheduleNextRefresh();
      }
    }
  }

  void _scheduleNextRefresh() {
    if (_disposed || !_running) return;
    final payload = _state.activePayload;
    final degraded =
        _state.stale ||
        _state.error != null ||
        (payload != null && !payload.hasData);
    _timer?.cancel();
    _timer = Timer(
      degraded ? degradedPollInterval : pollInterval,
      () => unawaited(refresh()),
    );
  }

  void _setState(TrendsState state) {
    _state = state;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
