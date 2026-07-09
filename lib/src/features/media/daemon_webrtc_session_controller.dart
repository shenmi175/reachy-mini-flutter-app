import 'dart:async';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../services/commands/reachy_command_client.dart';
import '../../services/commands/reachy_command_models.dart';
import '../../services/endpoints/endpoint_catalog.dart';
import '../../services/http/reachy_http_client.dart';
import '../../services/http/url_builder.dart';
import '../../services/webrtc/reachy_webrtc_runtime.dart';
import '../../services/websocket/app_websocket_transport.dart';
import 'media_models.dart';

class DaemonWebRtcSessionController {
  static const Duration _minFrameUrlRefreshInterval = Duration(
    milliseconds: 1200,
  );

  DaemonWebRtcSessionController({
    required this.runtime,
    required this.transport,
    required this.commandClient,
    required this.eventLog,
    required this.onStateChanged,
    ReachyHttpClient? httpClient,
    this.connectTimeout = const Duration(seconds: 24),
    this.statsInterval = const Duration(seconds: 1),
    this.producerWaitTimeout = const Duration(seconds: 8),
    this.producerPollInterval = const Duration(milliseconds: 250),
    this.rendererRecoveryDelay = const Duration(seconds: 3),
    this.maxRendererRecoveryAttempts = 1,
  }) : httpClient = httpClient ?? ReachyHttpClient();

  final ReachyWebRtcRuntime runtime;
  final AppWebSocketTransport transport;
  final ReachyCommandClient commandClient;
  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  final void Function(DaemonWebRtcSessionState state) onStateChanged;
  final Duration connectTimeout;
  final Duration statsInterval;
  final Duration producerWaitTimeout;
  final Duration producerPollInterval;
  final Duration rendererRecoveryDelay;
  final int maxRendererRecoveryAttempts;

  DaemonWebRtcSessionState _state = DaemonWebRtcSessionState.initial();
  Timer? _frameTimer;
  bool _disposed = false;
  int _generation = 0;
  int _ignoredIdlePolls = 0;
  int _lastFrameUrlFrameCount = -1;
  DateTime? _lastFrameUrlRefreshAt;
  bool _frameStatusRefreshInFlight = false;
  AppConfig? _activeConfig;

  DaemonWebRtcSessionState get state => _state;

  Future<void> probe(MediaCopy copy) async {
    if (_disposed) return;
    _setState(
      _state.copyWith(
        capabilities: WebRtcRuntimeCapabilities.available(
          'Agent official local camera worker',
        ),
        detail: 'Agent official local camera worker',
      ),
    );
  }

  Future<void> start(AppConfig config, MediaCopy copy) async {
    if (_disposed || _state.running) return;
    await stop(copy, emitEvent: false, sendCommand: false);
    _activeConfig = config;
    _ignoredIdlePolls = 0;
    _frameStatusRefreshInFlight = false;
    _lastFrameUrlFrameCount = -1;
    _lastFrameUrlRefreshAt = null;
    final generation = ++_generation;
    _setState(
      _state.copyWith(
        status: DaemonWebRtcSessionStatus.connecting,
        detail: copy.webRtcConnecting,
        signalUrl: agentHttpUri(
          config,
          AgentEndpoints.mediaCameraFrame,
        ).toString(),
        stats: '',
        videoFps: null,
        frameUrl: '',
        frameFresh: false,
        lastFrameAgeMs: null,
        frameCount: 0,
        capabilities: WebRtcRuntimeCapabilities.available(
          'Agent official local camera worker',
        ),
        clearSurface: true,
      ),
    );
    eventLog.info(
      '${copy.startCameraLive}: Agent media worker',
      tags: const ['media', 'webrtc'],
    );

    final result = await commandClient
        .execute(config, buildCameraRuntimeCommand(active: true))
        .timeout(connectTimeout);
    if (!_isCurrent(generation)) return;
    if (!result.ok) {
      _setState(
        _state.copyWith(
          status: DaemonWebRtcSessionStatus.error,
          detail: result.error ?? result.message ?? copy.webRtcError,
          frameFresh: false,
        ),
      );
      return;
    }
    _applyWorkerStatus(
      config,
      result.data,
      generation,
      fallback: result.message,
    );
    _frameTimer?.cancel();
    _frameTimer = Timer.periodic(statsInterval, (_) {
      _scheduleAgentFrameStatusRefresh(config, generation);
    });
  }

  Future<void> stop(
    MediaCopy copy, {
    DaemonWebRtcSessionStatus nextStatus = DaemonWebRtcSessionStatus.idle,
    String detail = '',
    bool emitEvent = true,
    bool sendEndSession = true,
    bool sendCommand = true,
  }) async {
    if (_disposed) return;
    final config = _activeConfig;
    _generation += 1;
    _frameTimer?.cancel();
    _frameTimer = null;
    _activeConfig = null;
    _ignoredIdlePolls = 0;
    _frameStatusRefreshInFlight = false;
    _lastFrameUrlFrameCount = -1;
    _lastFrameUrlRefreshAt = null;
    if (sendCommand && config != null) {
      await commandClient.execute(
        config,
        buildCameraRuntimeCommand(active: false),
      );
    }
    _setState(
      _state.copyWith(
        status: nextStatus,
        detail: detail,
        stats: '',
        videoFps: null,
        frameUrl: '',
        frameFresh: false,
        lastFrameAgeMs: null,
        clearSurface: true,
      ),
    );
    if (emitEvent) {
      eventLog.info(copy.stopCameraLive, tags: const ['media', 'webrtc']);
    }
  }

  Future<void> setAudioMode(
    AppConfig config,
    WebRtcAudioMode mode,
    MediaCopy copy,
  ) async {
    if (_disposed) return;
    final nextAudio = _state.audio.copyWith(
      mode: mode,
      localMicEnabled: false,
      remoteAudioMuted: mode == WebRtcAudioMode.listenOnly ? false : true,
      detail: '',
    );
    _setState(_state.copyWith(audio: nextAudio));
    if (mode == WebRtcAudioMode.pushToTalk) {
      eventLog.warn(
        'PTT is unavailable while Agent owns the media session',
        tags: const ['media', 'webrtc', 'audio', 'ptt'],
      );
    }
  }

  Future<void> setPushToTalkActive(
    AppConfig config,
    bool active,
    MediaCopy copy,
  ) async {
    if (_disposed) return;
    if (active) {
      _setState(
        _state.copyWith(
          audio: _state.audio.copyWith(
            localMicEnabled: false,
            detail: 'PTT is disabled while Agent owns the media session',
          ),
        ),
      );
      eventLog.warn(
        'PTT blocked by Agent-owned media session',
        tags: const ['media', 'webrtc', 'audio', 'ptt'],
      );
      return;
    }
    await commandClient.execute(
      config,
      const ReachyCommandRequest(commandId: ReachyCommandId.mediaWebRtcPttStop),
    );
    _setState(
      _state.copyWith(
        audio: _state.audio.copyWith(localMicEnabled: false, detail: ''),
      ),
    );
  }

  Future<void> setRemoteAudioMuted(bool muted, MediaCopy copy) async {
    if (_disposed) return;
    _setState(
      _state.copyWith(audio: _state.audio.copyWith(remoteAudioMuted: muted)),
    );
  }

  Future<void> prepareBluetoothAudioPlayback(
    AppConfig config,
    MediaCopy copy,
  ) async {
    if (_disposed) return;
    await setPushToTalkActive(config, false, copy);
    _setState(
      _state.copyWith(
        audio: _state.audio.copyWith(
          mode: WebRtcAudioMode.listenOnly,
          localMicEnabled: false,
          remoteAudioMuted: false,
        ),
      ),
    );
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _frameTimer?.cancel();
    _frameTimer = null;
  }

  Future<void> _refreshAgentFrameStatus(
    AppConfig config,
    int generation,
  ) async {
    final result = await httpClient.requestEndpoint(
      config,
      endpointById('agent.media_stream_quality'),
      timeout: const Duration(seconds: 6),
    );
    if (!_isCurrent(generation)) return;
    if (!result.ok) {
      _frameTimer?.cancel();
      _frameTimer = null;
      _setState(
        _state.copyWith(
          status: DaemonWebRtcSessionStatus.error,
          detail: result.error ?? 'Agent media frame status unavailable',
          stats: '',
          videoFps: null,
          frameUrl: '',
          frameFresh: false,
          lastFrameAgeMs: null,
          clearSurface: true,
        ),
      );
      return;
    }
    final payload = _unwrapEnvelope(result.data);
    if (_shouldIgnoreTransientIdle(payload)) {
      _ignoredIdlePolls += 1;
      if (_ignoredIdlePolls < 8) return;
      _frameTimer?.cancel();
      _frameTimer = null;
      _setState(
        _state.copyWith(
          status: DaemonWebRtcSessionStatus.error,
          detail: 'Agent media worker stopped while live preview was active',
          stats: '',
          videoFps: null,
          frameUrl: '',
          frameFresh: false,
          lastFrameAgeMs: null,
          clearSurface: true,
        ),
      );
      return;
    }
    _ignoredIdlePolls = 0;
    _applyWorkerStatus(config, payload, generation);
  }

  void _scheduleAgentFrameStatusRefresh(AppConfig config, int generation) {
    if (_frameStatusRefreshInFlight || !_isCurrent(generation)) return;
    _frameStatusRefreshInFlight = true;
    unawaited(
      _refreshAgentFrameStatus(config, generation).whenComplete(() {
        if (_isCurrent(generation)) {
          _frameStatusRefreshInFlight = false;
        }
      }),
    );
  }

  void _applyWorkerStatus(
    AppConfig config,
    Object? payload,
    int generation, {
    String? fallback,
  }) {
    if (!_isCurrent(generation)) return;
    final record = _record(_unwrapEnvelope(payload));
    final frameFresh =
        _bool(record, const ['frameFresh']) ??
        (_bool(record, const ['metricsComplete']) ?? false);
    final frameCount = _int(record, const ['frameCount', 'frames']) ?? 0;
    final lastFrameAgeMs = _int(record, const ['lastFrameAgeMs']);
    final fps = _int(record, const ['fps', 'framesPerSecond']);
    final detail =
        _string(record, const ['detail', 'staleReason', 'lastError']) ??
        fallback ??
        (frameFresh ? 'Agent frame visible' : 'Waiting for Agent frame');
    final now = DateTime.now();
    final frameUrlRefreshDue =
        _lastFrameUrlRefreshAt == null ||
        now.difference(_lastFrameUrlRefreshAt!) >= _minFrameUrlRefreshInterval;
    final shouldRefreshFrameUrl =
        frameFresh &&
        (_state.frameUrl.isEmpty ||
            (frameUrlRefreshDue &&
                (frameCount != _state.frameCount ||
                    frameCount != _lastFrameUrlFrameCount)));
    final frameUrl = shouldRefreshFrameUrl
        ? agentHttpUri(
            config,
            '${AgentEndpoints.mediaCameraFrame}?ts=${now.millisecondsSinceEpoch}',
          ).toString()
        : _state.frameUrl;
    if (shouldRefreshFrameUrl) {
      _lastFrameUrlFrameCount = frameCount;
      _lastFrameUrlRefreshAt = now;
    }
    _setState(
      _state.copyWith(
        status: frameFresh
            ? DaemonWebRtcSessionStatus.live
            : DaemonWebRtcSessionStatus.session,
        detail: detail,
        stats: [
          if (lastFrameAgeMs != null) 'age ${lastFrameAgeMs}ms',
          if (frameCount > 0) 'frames $frameCount',
        ].join(' / '),
        videoFps: fps,
        frameUrl: frameUrl,
        frameFresh: frameFresh,
        lastFrameAgeMs: lastFrameAgeMs,
        frameCount: frameCount,
      ),
    );
  }

  bool _isCurrent(int generation) {
    return !_disposed && generation == _generation;
  }

  void _setState(DaemonWebRtcSessionState state) {
    _state = state;
    onStateChanged(state);
  }

  bool _shouldIgnoreTransientIdle(Object? payload) {
    final record = _record(_unwrapEnvelope(payload));
    if (record == null || !_state.running) return false;
    final workerIdle = _bool(record, const ['workerIdle']);
    final workerRunning = _bool(record, const ['workerRunning']);
    final available = _bool(record, const ['available']);
    final frameFresh = _bool(record, const ['frameFresh', 'metricsComplete']);
    final staleReason = _string(record, const ['staleReason']);
    final detail = _string(record, const ['detail'])?.toLowerCase();
    final idleDetail =
        (detail?.contains('idle') ?? false) ||
        (detail?.contains('not started') ?? false);
    return (workerIdle == true || workerRunning == false) &&
        available == false &&
        frameFresh != true &&
        (staleReason == 'media_session_idle' || idleDetail);
  }
}

Object? _unwrapEnvelope(Object? value) {
  final record = _record(value);
  if (record == null) return value;
  return record['data'] ?? value;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

String? _string(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num || value is bool) return value.toString();
  }
  return null;
}

int? _int(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value.trim());
  }
  return null;
}

bool? _bool(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is bool) return value;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      if (normalized == 'true') return true;
      if (normalized == 'false') return false;
    }
  }
  return null;
}
