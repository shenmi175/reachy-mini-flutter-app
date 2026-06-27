import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../app/route_registry.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../services/endpoints/agent_catalog.dart';
import '../../services/http/url_builder.dart';
import '../../services/monitoring/live_models.dart';
import '../../services/monitoring/live_snapshot_adapter.dart';
import '../../services/monitoring/monitoring_snapshot.dart';
import '../../services/monitoring/telemetry_models.dart';
import '../../services/websocket/app_websocket_transport.dart';
import 'live_topic_selection.dart';

class LiveMonitoringState {
  const LiveMonitoringState({
    required this.connection,
    this.snapshot,
    this.history = const <TrendPoint>[],
    this.metrics,
    this.motors = const <MotorRow>[],
  });

  factory LiveMonitoringState.initial() {
    return LiveMonitoringState(connection: LiveConnectionState.idle());
  }

  final LiveConnectionState connection;
  final MonitoringSnapshot? snapshot;
  final List<TrendPoint> history;
  final SystemMetrics? metrics;
  final List<MotorRow> motors;

  bool get isLive => connection.status == LiveConnectionStatus.live;

  LiveMonitoringState copyWith({
    LiveConnectionState? connection,
    MonitoringSnapshot? snapshot,
    List<TrendPoint>? history,
    SystemMetrics? metrics,
    List<MotorRow>? motors,
  }) {
    return LiveMonitoringState(
      connection: connection ?? this.connection,
      snapshot: snapshot ?? this.snapshot,
      history: history ?? this.history,
      metrics: metrics ?? this.metrics,
      motors: motors ?? this.motors,
    );
  }
}

class LiveMonitoringController extends ChangeNotifier {
  LiveMonitoringController({
    required this.transport,
    this.eventLog,
    this.onSnapshot,
    this.onLiveModeChanged,
    this.reconnectDelay = const Duration(milliseconds: 1800),
    this.maxReconnectDelay = const Duration(seconds: 30),
    this.liveStaleTimeout = const Duration(seconds: 12),
    this.maxHistoryLength = 120,
  });

  final AppWebSocketTransport transport;
  final EventLogController? eventLog;
  final ValueChanged<MonitoringSnapshot>? onSnapshot;
  final ValueChanged<bool>? onLiveModeChanged;
  final Duration reconnectDelay;
  final Duration maxReconnectDelay;
  final Duration liveStaleTimeout;
  final int maxHistoryLength;

  AppConfig _config = AppConfig.defaults();
  AppWebSocketConnection? _connection;
  StreamSubscription<String>? _subscription;
  Timer? _reconnectTimer;
  Timer? _staleTimer;
  bool _connecting = false;
  bool _disposed = false;
  Set<LiveTopic> _topics = topicsForRoute(DesktopRouteId.overview);
  LiveMonitoringState _state = LiveMonitoringState.initial();

  LiveMonitoringState get state => _state;

  void start(AppConfig config, DesktopRouteId route) {
    if (_disposed) return;
    _config = config;
    _topics = topicsForRoute(route);
    _reconnectTimer?.cancel();
    _staleTimer?.cancel();
    unawaited(_connect());
  }

  void setActiveRoute(DesktopRouteId route) {
    if (_disposed) return;
    final nextTopics = topicsForRoute(route);
    if (setEquals(_topics, nextTopics)) return;
    _topics = nextTopics;
    _setState(
      _state.copyWith(
        connection: _state.connection.copyWith(topics: nextTopics),
      ),
    );
    if (_connection != null) {
      unawaited(_sendSubscription());
    }
  }

  Future<void> _connect() async {
    if (_disposed || _connecting) return;
    _connecting = true;
    _reconnectTimer?.cancel();
    await _subscription?.cancel();
    _subscription = null;

    if (_state.connection.status == LiveConnectionStatus.idle) {
      _setConnection(
        LiveConnectionState(
          status: LiveConnectionStatus.connecting,
          topics: _topics,
          reconnectAttempts: _state.connection.reconnectAttempts,
        ),
      );
    }

    final uri = agentWebSocketUri(
      _config,
      AgentEndpoints.wsLive,
      queryParameters: {'topics': encodeLiveTopics(_topics)},
    );

    try {
      final connection = await transport.connect(uri);
      if (_disposed) {
        await connection.close();
        return;
      }
      _connection = connection;
      _connecting = false;
      if (_state.connection.status == LiveConnectionStatus.connecting) {
        _setConnection(
          LiveConnectionState(
            status: LiveConnectionStatus.connecting,
            topics: _topics,
            connectedAt: DateTime.now(),
            reconnectAttempts: _state.connection.reconnectAttempts,
          ),
        );
      }
      eventLog?.info(
        'Live WebSocket connected; waiting for telemetry frame',
        tags: const ['live'],
      );
      await _sendSubscription();
      _subscription = connection.messages.listen(
        _handleMessage,
        onError: _handleStreamError,
        onDone: _handleStreamDone,
      );
    } catch (error) {
      if (_disposed) return;
      _connecting = false;
      _markFallback(error);
      _scheduleReconnect();
    }
  }

  Future<void> _sendSubscription() async {
    final connection = _connection;
    if (connection == null || _disposed) return;
    final payload = jsonEncode({
      'subscribe': _orderedTopics().map((topic) => topic.value).toList(),
    });
    try {
      await connection.send(payload);
    } catch (error) {
      if (_disposed) return;
      _markFallback(error);
      _scheduleReconnect();
    }
  }

  void _handleMessage(String message) {
    if (_disposed) return;
    final envelope = parseLiveEventEnvelope(message);
    if (envelope == null) {
      eventLog?.warn('Ignored invalid live message', tags: const ['live']);
      return;
    }

    final snapshot = mergeLiveSnapshot(_state.snapshot, envelope);
    final trendPoint = snapshotToTrendPoint(snapshot);
    final history = _hasTrendSeries(trendPoint.metrics)
        ? _appendHistory(_state.history, trendPoint)
        : _state.history;
    final metrics = trendPoint.metrics ?? _state.metrics;
    final motors = _motorRowsForSnapshot(snapshot);
    final timestamp = envelope.timestamp ?? DateTime.now();
    final wasLive = _state.connection.status == LiveConnectionStatus.live;
    _scheduleStaleCheck();

    _setState(
      LiveMonitoringState(
        connection: _state.connection.copyWith(
          status: LiveConnectionStatus.live,
          topics: _topics,
          lastMessageAt: timestamp,
          clearError: true,
        ),
        snapshot: snapshot,
        history: history,
        metrics: metrics,
        motors: motors.isNotEmpty ? motors : _state.motors,
      ),
    );
    if (!wasLive) {
      onLiveModeChanged?.call(true);
    }
    onSnapshot?.call(snapshot);
  }

  void _handleStreamError(Object error, [StackTrace? stackTrace]) {
    if (_disposed) return;
    _markFallback(error);
    _scheduleReconnect();
  }

  void _handleStreamDone() {
    if (_disposed) return;
    _markFallback('live stream closed');
    _scheduleReconnect();
  }

  void _markFallback(Object error) {
    _staleTimer?.cancel();
    onLiveModeChanged?.call(false);
    final attempts = _state.connection.reconnectAttempts + 1;
    _setConnection(
      LiveConnectionState(
        status: LiveConnectionStatus.fallback,
        topics: _topics,
        errorDetail: error.toString(),
        reconnectAttempts: attempts,
        lastMessageAt: _state.connection.lastMessageAt,
      ),
    );
    eventLog?.warn('Live WebSocket fallback: $error', tags: const ['live']);
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(_nextReconnectDelay(), () => unawaited(_connect()));
  }

  void _scheduleStaleCheck() {
    _staleTimer?.cancel();
    _staleTimer = Timer(liveStaleTimeout, _handleStaleLive);
  }

  void _handleStaleLive() {
    if (_disposed || _state.connection.status != LiveConnectionStatus.live) {
      return;
    }
    final lastMessageAt = _state.connection.lastMessageAt;
    final stale =
        lastMessageAt == null ||
        DateTime.now().difference(lastMessageAt) >= liveStaleTimeout;
    if (!stale) {
      _scheduleStaleCheck();
      return;
    }
    unawaited(_connection?.close());
    _markFallback('live telemetry stale');
    _scheduleReconnect();
  }

  Duration _nextReconnectDelay() {
    final attempt = _state.connection.reconnectAttempts.clamp(1, 8);
    final milliseconds = reconnectDelay.inMilliseconds * attempt;
    final maxMilliseconds =
        maxReconnectDelay.inMilliseconds < reconnectDelay.inMilliseconds
        ? reconnectDelay.inMilliseconds
        : maxReconnectDelay.inMilliseconds;
    return Duration(
      milliseconds: milliseconds.clamp(
        reconnectDelay.inMilliseconds,
        maxMilliseconds,
      ),
    );
  }

  List<TrendPoint> _appendHistory(List<TrendPoint> current, TrendPoint point) {
    final next = [...current, point];
    if (next.length <= maxHistoryLength) return next;
    return next.sublist(next.length - maxHistoryLength);
  }

  bool _hasTrendSeries(SystemMetrics? metrics) {
    return metrics?.cpuPercent != null ||
        metrics?.memoryPercent != null ||
        metrics?.diskPercent != null;
  }

  List<MotorRow> _motorRowsForSnapshot(MonitoringSnapshot snapshot) {
    for (final data in [
      snapshot.result('agent.robot')?.data,
      snapshot.result('agent.motors')?.data,
      snapshot.result('agent.snapshot')?.data,
      snapshot.result('agent.live.robot')?.data,
    ]) {
      final rows = normalizeMotorRows(data);
      if (rows.isNotEmpty) return rows;
    }
    return const [];
  }

  List<LiveTopic> _orderedTopics() {
    return LiveTopic.values.where(_topics.contains).toList(growable: false);
  }

  void _setConnection(LiveConnectionState connection) {
    _setState(_state.copyWith(connection: connection));
  }

  void _setState(LiveMonitoringState state) {
    _state = state;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _staleTimer?.cancel();
    unawaited(_subscription?.cancel());
    unawaited(_connection?.close());
    onLiveModeChanged?.call(false);
    super.dispose();
  }
}
