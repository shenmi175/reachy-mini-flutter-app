import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../app/app_copy.dart';
import '../../app/route_registry.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/commands/reachy_command_client.dart';
import '../../services/endpoints/endpoint_catalog.dart';
import '../../services/http/reachy_http_client.dart';
import '../../services/webrtc/reachy_webrtc_runtime.dart';
import '../../services/websocket/app_websocket_transport.dart';
import 'daemon_webrtc_session_controller.dart';
import 'media_models.dart';

class MediaState {
  const MediaState({
    required this.tab,
    required this.refreshing,
    required this.webRtc,
    this.libraryStatus,
    this.libraryFiles,
    this.lastUpdated,
    this.errorMessage,
  });

  factory MediaState.initial() {
    return MediaState(
      tab: MediaTab.camera,
      refreshing: false,
      webRtc: DaemonWebRtcSessionState.initial(),
    );
  }

  final MediaTab tab;
  final bool refreshing;
  final DaemonWebRtcSessionState webRtc;
  final ApiResult<Object?>? libraryStatus;
  final ApiResult<Object?>? libraryFiles;
  final DateTime? lastUpdated;
  final String? errorMessage;

  MediaState copyWith({
    MediaTab? tab,
    bool? refreshing,
    DaemonWebRtcSessionState? webRtc,
    ApiResult<Object?>? libraryStatus,
    ApiResult<Object?>? libraryFiles,
    DateTime? lastUpdated,
    String? errorMessage,
    bool clearError = false,
  }) {
    return MediaState(
      tab: tab ?? this.tab,
      refreshing: refreshing ?? this.refreshing,
      webRtc: webRtc ?? this.webRtc,
      libraryStatus: libraryStatus ?? this.libraryStatus,
      libraryFiles: libraryFiles ?? this.libraryFiles,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    );
  }
}

class MediaController extends ChangeNotifier {
  MediaController({
    required this.httpClient,
    required ReachyCommandClient commandClient,
    required this.eventLog,
    required ReachyWebRtcRuntime webRtcRuntime,
    required AppWebSocketTransport webSocketTransport,
  }) {
    _webRtcSession = DaemonWebRtcSessionController(
      runtime: webRtcRuntime,
      transport: webSocketTransport,
      commandClient: commandClient,
      eventLog: eventLog,
      onStateChanged: (webRtc) {
        if (_disposed) return;
        _setState(_state.copyWith(webRtc: webRtc));
      },
    );
  }

  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  late final DaemonWebRtcSessionController _webRtcSession;
  bool _disposed = false;
  MediaState _state = MediaState.initial();

  MediaState get state => _state;

  void setTab(MediaTab tab, [MediaCopy? copy]) {
    if (_disposed || tab == _state.tab) return;
    _setState(_state.copyWith(tab: tab));
    if (tab == MediaTab.camera) {
      if (copy != null) unawaited(ensureWebRtcRuntimeChecked(copy));
    }
  }

  Future<void> refresh(AppConfig config) async {
    if (_disposed || _state.refreshing) return;
    _setState(_state.copyWith(refreshing: true, clearError: true));
    try {
      final statusSpec = endpointById('agent.media_library_status');
      final filesSpec = endpointById('agent.media_library_files');
      final results = await Future.wait([
        httpClient.requestEndpoint(
          config,
          statusSpec,
          timeout: const Duration(seconds: 5),
        ),
        httpClient.requestEndpoint(
          config,
          filesSpec,
          timeout: const Duration(seconds: 7),
        ),
      ]);
      if (_disposed) return;
      final failures = results.where((result) => !result.ok).toList();
      if (failures.isEmpty) {
        eventLog.info(
          'Media read-only refresh completed',
          tags: const ['media'],
          details: {
            'libraryStatusLatencyMs': results[0].latencyMs,
            'libraryFilesLatencyMs': results[1].latencyMs,
          },
        );
      } else {
        eventLog.warn(
          'Media refresh degraded: ${failures.map((result) => result.error ?? result.status ?? 'unknown').join(', ')}',
          tags: const ['media'],
          details: {
            'failures': [
              for (final result in failures)
                {
                  'status': result.status,
                  'error': result.error,
                  'latencyMs': result.latencyMs,
                },
            ],
          },
        );
      }
      _setState(
        _state.copyWith(
          refreshing: false,
          libraryStatus: results[0],
          libraryFiles: results[1],
          lastUpdated: DateTime.now(),
          errorMessage: failures.isEmpty
              ? null
              : failures
                    .map((result) => result.error ?? 'HTTP ${result.status}')
                    .join(', '),
        ),
      );
    } catch (error) {
      if (_disposed) return;
      eventLog.warn(
        'Media refresh failed: $error',
        tags: const ['media'],
        details: {'error': error.toString()},
      );
      _setState(
        _state.copyWith(refreshing: false, errorMessage: error.toString()),
      );
    }
  }

  Future<void> ensureWebRtcRuntimeChecked(MediaCopy copy) {
    return _webRtcSession.probe(copy);
  }

  Future<void> startDaemonWebRtc(AppConfig config, MediaCopy copy) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.start(config, copy);
  }

  Future<void> stopDaemonWebRtc(MediaCopy copy) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.stop(copy);
  }

  Future<void> setWebRtcAudioMode(
    AppConfig config,
    WebRtcAudioMode mode,
    MediaCopy copy,
  ) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.setAudioMode(config, mode, copy);
  }

  Future<void> setPushToTalkActive(
    AppConfig config,
    bool active,
    MediaCopy copy,
  ) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.setPushToTalkActive(config, active, copy);
  }

  Future<void> setRemoteAudioMuted(bool muted, MediaCopy copy) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.setRemoteAudioMuted(muted, copy);
  }

  Future<void> prepareBluetoothAudioPlayback(AppConfig config, MediaCopy copy) {
    if (_disposed) return Future<void>.value();
    if (_webRtcSession.state.running) {
      return _webRtcSession
          .stop(copy)
          .then(
            (_) => _webRtcSession.prepareBluetoothAudioPlayback(config, copy),
          );
    }
    return _webRtcSession.prepareBluetoothAudioPlayback(config, copy);
  }

  void handleRouteChanged(DesktopRouteId route, MediaCopy copy) {
    if (_disposed) return;
    if (route == DesktopRouteId.media && _state.tab == MediaTab.camera) {
      unawaited(ensureWebRtcRuntimeChecked(copy));
    }
  }

  void _setState(MediaState state) {
    _state = state;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_webRtcSession.dispose());
    super.dispose();
  }
}
