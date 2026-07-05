import 'dart:async';
import 'dart:convert';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../services/commands/reachy_command_client.dart';
import '../../services/commands/reachy_command_models.dart';
import '../../services/endpoints/agent_catalog.dart';
import '../../services/http/url_builder.dart';
import '../../services/webrtc/reachy_webrtc_runtime.dart';
import '../../services/websocket/app_websocket_transport.dart';
import 'media_models.dart';

class DaemonWebRtcSessionController {
  DaemonWebRtcSessionController({
    required this.runtime,
    required this.transport,
    required this.commandClient,
    required this.eventLog,
    required this.onStateChanged,
    this.connectTimeout = const Duration(seconds: 10),
    this.statsInterval = const Duration(seconds: 1),
    this.producerWaitTimeout = const Duration(seconds: 8),
    this.producerPollInterval = const Duration(milliseconds: 250),
    this.rendererRecoveryDelay = const Duration(seconds: 3),
    this.maxRendererRecoveryAttempts = 1,
  });

  final ReachyWebRtcRuntime runtime;
  final AppWebSocketTransport transport;
  final ReachyCommandClient commandClient;
  final EventLogController eventLog;
  final void Function(DaemonWebRtcSessionState state) onStateChanged;
  final Duration connectTimeout;
  final Duration statsInterval;
  final Duration producerWaitTimeout;
  final Duration producerPollInterval;
  final Duration rendererRecoveryDelay;
  final int maxRendererRecoveryAttempts;

  DaemonWebRtcSessionState _state = DaemonWebRtcSessionState.initial();
  AppWebSocketConnection? _socket;
  StreamSubscription<String>? _socketSubscription;
  WebRtcPeerConnection? _peer;
  WebRtcVideoSurfaceHandle? _surface;
  Timer? _statsTimer;
  Timer? _pttWatchdog;
  final List<WebRtcIceCandidate> _pendingIce = <WebRtcIceCandidate>[];
  bool _remoteReady = false;
  bool _disposed = false;
  int _generation = 0;
  String? _sessionId;
  bool? _audioUpstreamNegotiated;
  bool _remoteVideoTrackAttached = false;
  bool _videoFrameWarningEmitted = false;
  bool _rendererRecoveryInFlight = false;
  int _rendererRecoveryAttempts = 0;
  DateTime? _producerWaitStartedAt;
  DateTime? _videoWaitStartedAt;
  int? _lastVideoFpsFrames;
  DateTime? _lastVideoFpsSampleAt;
  Object? _remoteVideoStream;
  String? _remoteVideoTrackId;
  AppConfig? _activeConfig;
  MediaCopy? _lastCopy;
  bool _suspendedBluetoothForWebRtc = false;
  String? _suspendedBluetoothAddress;

  DaemonWebRtcSessionState get state => _state;

  Future<void> probe(MediaCopy copy) async {
    if (_disposed ||
        _state.capabilities.status == WebRtcRuntimeStatus.checking) {
      return;
    }
    _setState(
      _state.copyWith(
        capabilities: WebRtcRuntimeCapabilities.checking(
          copy.webRtcRuntimeChecking,
        ),
        detail: copy.webRtcRuntimeChecking,
      ),
    );
    final generation = _generation;
    final capabilities = await runtime.probe();
    if (!_isCurrent(generation)) return;
    _setState(
      _state.copyWith(
        capabilities: capabilities,
        detail: capabilities.detail.isEmpty
            ? (capabilities.available
                  ? copy.webRtcRuntimeAvailable
                  : copy.webRtcRuntimeUnavailable)
            : capabilities.detail,
      ),
    );
    if (capabilities.available) {
      eventLog.info(
        copy.webRtcRuntimeAvailable,
        tags: const ['media', 'webrtc'],
      );
    } else {
      eventLog.warn(
        '${copy.webRtcRuntimeUnavailable}: ${capabilities.detail}',
        tags: const ['media', 'webrtc'],
      );
    }
  }

  Future<void> start(AppConfig config, MediaCopy copy) async {
    if (_disposed || _state.running) return;
    if (!_state.capabilities.available) {
      await probe(copy);
    }
    if (_disposed || !_state.capabilities.available) {
      _setState(
        _state.copyWith(
          status: DaemonWebRtcSessionStatus.error,
          detail: _state.capabilities.detail.isEmpty
              ? copy.webRtcRuntimeUnavailable
              : _state.capabilities.detail,
        ),
      );
      return;
    }

    await stop(copy, emitEvent: false, restoreBluetooth: false);
    _activeConfig = config;
    _lastCopy = copy;
    _audioUpstreamNegotiated = null;
    _remoteVideoTrackAttached = false;
    _videoFrameWarningEmitted = false;
    _rendererRecoveryInFlight = false;
    _rendererRecoveryAttempts = 0;
    _producerWaitStartedAt = null;
    _videoWaitStartedAt = null;
    _lastVideoFpsFrames = null;
    _lastVideoFpsSampleAt = null;
    _remoteVideoStream = null;
    _remoteVideoTrackId = null;
    final generation = ++_generation;
    final signalUri = agentWebSocketUri(config, AgentEndpoints.wsDaemonWebrtc);
    _setState(
      _state.copyWith(
        status: DaemonWebRtcSessionStatus.connecting,
        detail: signalUri.toString(),
        signalUrl: signalUri.toString(),
        stats: '',
        videoFps: null,
        clearSurface: true,
      ),
    );
    eventLog.info(
      '${copy.startCameraLive}: $signalUri',
      tags: const ['media', 'webrtc'],
    );

    try {
      await _suspendBluetoothForWebRtcIfNeeded(config, copy);
      if (!_isCurrent(generation)) return;
      await _setCameraRuntime(config, true, copy);
      if (!_isCurrent(generation)) return;
      _surface = await runtime.createVideoSurface();
      if (!_isCurrent(generation)) {
        await _surface?.dispose();
        return;
      }
      _setState(_state.copyWith(surface: _surface));
      _socket = await transport.connect(signalUri).timeout(connectTimeout);
      if (!_isCurrent(generation)) {
        await _socket?.close(1000, 'closed');
        return;
      }
      _setState(
        _state.copyWith(
          status: DaemonWebRtcSessionStatus.signalling,
          detail: '${copy.signalUrl}: $signalUri',
        ),
      );
      _socketSubscription = _socket!.messages.listen(
        (text) => unawaited(_handleSocketMessage(text, copy, generation)),
        onError: (Object error) =>
            unawaited(_fail(copy, 'signal error: $error', generation)),
        onDone: () => unawaited(_handleSocketDone(copy, generation)),
        cancelOnError: false,
      );
    } catch (error) {
      await _fail(copy, error.toString(), generation);
    }
  }

  Future<void> stop(
    MediaCopy copy, {
    DaemonWebRtcSessionStatus nextStatus = DaemonWebRtcSessionStatus.idle,
    String detail = '',
    bool emitEvent = true,
    bool sendEndSession = true,
    bool restoreBluetooth = true,
  }) async {
    if (_disposed) return;
    final cleanupConfig = _activeConfig;
    if (cleanupConfig != null) {
      await _setPttGate(cleanupConfig, false, copy, throwOnError: false);
      await _clearIncomingAudio(cleanupConfig, copy, throwOnError: false);
    }
    _generation += 1;
    final sessionId = _sessionId;
    final socket = _socket;
    final subscription = _socketSubscription;
    final peer = _peer;
    final surface = _surface;
    _socket = null;
    _socketSubscription = null;
    _peer = null;
    _surface = null;
    _sessionId = null;
    _activeConfig = null;
    _audioUpstreamNegotiated = null;
    _remoteVideoTrackAttached = false;
    _videoFrameWarningEmitted = false;
    _rendererRecoveryInFlight = false;
    _rendererRecoveryAttempts = 0;
    _producerWaitStartedAt = null;
    _videoWaitStartedAt = null;
    _lastVideoFpsFrames = null;
    _lastVideoFpsSampleAt = null;
    _remoteVideoStream = null;
    _remoteVideoTrackId = null;
    _remoteReady = false;
    _pendingIce.clear();
    _statsTimer?.cancel();
    _statsTimer = null;
    _pttWatchdog?.cancel();
    _pttWatchdog = null;

    if (sendEndSession && sessionId != null && socket != null) {
      try {
        await socket.send(
          jsonEncode({'type': 'endSession', 'sessionId': sessionId}),
        );
      } catch (_) {
        // Closing the socket below is the authoritative local stop.
      }
    }
    await subscription?.cancel();
    try {
      await socket?.close(1000, 'closed');
    } catch (_) {
      // Ignore close errors from already-closed sockets.
    }
    try {
      await peer?.close();
      await peer?.dispose();
    } catch (_) {
      // Ignore peer cleanup errors during lifecycle stop.
    }
    try {
      await surface?.clear();
      await surface?.dispose();
    } catch (_) {
      // Ignore renderer cleanup errors during lifecycle stop.
    }
    if (cleanupConfig != null) {
      await _setCameraRuntime(cleanupConfig, false, copy, throwOnError: false);
    }
    _setState(
      _state.copyWith(
        status: nextStatus,
        detail: detail,
        stats: '',
        videoFps: null,
        audio: _state.audio.copyWith(
          localCaptureReady: false,
          localMicEnabled: false,
          remoteAudioActive: false,
          upstreamNegotiated: null,
        ),
        clearSurface: true,
      ),
    );
    if (emitEvent) {
      eventLog.info(copy.stopCameraLive, tags: const ['media', 'webrtc']);
    }
    if (restoreBluetooth && cleanupConfig != null) {
      await _restoreBluetoothAfterWebRtc(cleanupConfig, copy);
    }
  }

  Future<void> setAudioMode(
    AppConfig? config,
    WebRtcAudioMode mode,
    MediaCopy copy,
  ) async {
    if (_disposed) return;
    _activeConfig = config ?? _activeConfig;
    _lastCopy = copy;
    final remoteMuted = mode == WebRtcAudioMode.pushToTalk;
    var audio = _state.audio.copyWith(
      mode: mode,
      remoteAudioMuted: remoteMuted,
      localMicEnabled: false,
    );
    _setState(_state.copyWith(audio: audio));
    final enabled = mode == WebRtcAudioMode.headsetConversation;
    try {
      final peer = _peer;
      if (peer != null) {
        await peer.setRemoteAudioMuted(remoteMuted);
      }
      switch (mode) {
        case WebRtcAudioMode.listenOnly:
          _pttWatchdog?.cancel();
          _pttWatchdog = null;
          await peer?.setLocalAudioEnabled(false);
          await _setPttGate(_activeConfig, false, copy);
          await _clearIncomingAudio(_activeConfig, copy, throwOnError: false);
          audio = _state.audio.copyWith(
            localCaptureReady: peer != null && _state.audio.localCaptureReady,
            localMicEnabled: false,
          );
        case WebRtcAudioMode.pushToTalk:
          _pttWatchdog?.cancel();
          _pttWatchdog = null;
          if (peer != null) {
            await _addLocalAudioIfNeeded(peer, copy, enabled: false);
            await peer.setLocalAudioEnabled(false);
          }
          await _setPttGate(_activeConfig, false, copy);
          await _clearIncomingAudio(_activeConfig, copy, throwOnError: false);
          audio = _state.audio.copyWith(
            localCaptureReady: peer != null,
            localMicEnabled: false,
          );
        case WebRtcAudioMode.headsetConversation:
          if (_audioUpstreamNegotiated == false) {
            throw StateError('WebRTC answer did not negotiate upstream audio');
          }
          if (peer != null) {
            await _addLocalAudioIfNeeded(peer, copy, enabled: true);
            await _acquireVoiceAudioFocus(_activeConfig, copy);
            await _setPttGate(_activeConfig, true, copy);
            await peer.setLocalAudioEnabled(true);
            _schedulePttWatchdog(copy);
          }
          audio = _state.audio.copyWith(
            localCaptureReady: peer != null,
            localMicEnabled: peer != null && enabled,
          );
      }
      if (peer != null || mode == WebRtcAudioMode.listenOnly) {
        _setState(_state.copyWith(audio: audio));
      }
    } catch (error) {
      try {
        await _peer?.setLocalAudioEnabled(false);
        await _setPttGate(_activeConfig, false, copy, throwOnError: false);
      } catch (_) {
        // Keeping the local mic muted is more important than surfacing cleanup errors.
      }
      eventLog.warn(
        '${copy.webRtcAudioError}: $error',
        tags: const ['media', 'webrtc', 'audio'],
      );
      _setState(
        _state.copyWith(audio: audio.copyWith(detail: error.toString())),
      );
    }
  }

  Future<void> setPushToTalkActive(
    AppConfig? config,
    bool active,
    MediaCopy copy,
  ) async {
    if (_disposed || _state.audio.mode != WebRtcAudioMode.pushToTalk) return;
    _activeConfig = config ?? _activeConfig;
    _lastCopy = copy;
    try {
      final peer = _peer;
      if (peer == null) {
        throw StateError('WebRTC peer is not ready');
      }
      if (!_state.audio.localCaptureReady) {
        await _addLocalAudioIfNeeded(peer, copy, enabled: false);
      }
      if (active) {
        if (_audioUpstreamNegotiated == false) {
          throw StateError('WebRTC answer did not negotiate upstream audio');
        }
        await _acquireVoiceAudioFocus(_activeConfig, copy);
        await _setPttGate(_activeConfig, true, copy);
        await peer.setLocalAudioEnabled(true);
        _schedulePttWatchdog(copy);
      } else {
        _pttWatchdog?.cancel();
        _pttWatchdog = null;
        await peer.setLocalAudioEnabled(false);
        await _setPttGate(_activeConfig, false, copy);
        await _clearIncomingAudio(_activeConfig, copy, throwOnError: false);
      }
      _setState(
        _state.copyWith(
          audio: _state.audio.copyWith(
            localCaptureReady: true,
            localMicEnabled: active,
          ),
        ),
      );
    } catch (error) {
      _pttWatchdog?.cancel();
      _pttWatchdog = null;
      try {
        await _peer?.setLocalAudioEnabled(false);
        await _setPttGate(_activeConfig, false, copy, throwOnError: false);
      } catch (_) {
        // Best-effort mute after a PTT command failure.
      }
      eventLog.warn(
        '${copy.webRtcAudioError}: $error',
        tags: const ['media', 'webrtc', 'audio'],
      );
      _setState(
        _state.copyWith(audio: _state.audio.copyWith(detail: error.toString())),
      );
    }
  }

  Future<void> setRemoteAudioMuted(bool muted, MediaCopy copy) async {
    if (_disposed) return;
    if (_state.audio.mode == WebRtcAudioMode.pushToTalk && !muted) {
      _setState(
        _state.copyWith(
          audio: _state.audio.copyWith(
            remoteAudioMuted: true,
            detail: 'Remote audio stays muted in push-to-talk mode',
          ),
        ),
      );
      return;
    }
    try {
      await _peer?.setRemoteAudioMuted(muted);
      _setState(
        _state.copyWith(audio: _state.audio.copyWith(remoteAudioMuted: muted)),
      );
    } catch (error) {
      eventLog.warn(
        '${copy.webRtcAudioError}: $error',
        tags: const ['media', 'webrtc', 'audio'],
      );
      _setState(
        _state.copyWith(audio: _state.audio.copyWith(detail: error.toString())),
      );
    }
  }

  Future<void> prepareBluetoothAudioPlayback(
    AppConfig config,
    MediaCopy copy,
  ) async {
    if (_disposed) return;
    _activeConfig = config;
    _lastCopy = copy;
    _pttWatchdog?.cancel();
    _pttWatchdog = null;
    final peer = _peer;
    try {
      if (peer != null) {
        await peer.setLocalAudioEnabled(false);
        await peer.setRemoteAudioMuted(true);
      }
      await _setPttGate(config, false, copy, throwOnError: false);
      await _clearIncomingAudio(config, copy, throwOnError: false);
      eventLog.info(
        'Bluetooth audio focus acquired; WebRTC voice and remote audio muted',
        tags: const ['media', 'audio', 'bluetooth', 'focus'],
        details: {
          'webRtcRunning': _state.running,
          'hadPeer': peer != null,
          'audioMode': _state.audio.mode.name,
        },
      );
      _setState(
        _state.copyWith(
          audio: _state.audio.copyWith(
            localMicEnabled: false,
            remoteAudioMuted: true,
            detail: copy.muteRemoteAudio,
          ),
        ),
      );
    } catch (error) {
      eventLog.error(
        '${copy.webRtcAudioError}: failed to acquire Bluetooth audio focus: $error',
        tags: const ['media', 'audio', 'bluetooth', 'focus'],
      );
      _setState(
        _state.copyWith(audio: _state.audio.copyWith(detail: error.toString())),
      );
      rethrow;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    final cleanupConfig = _activeConfig;
    final cleanupCopy = _lastCopy;
    if (cleanupConfig != null && cleanupCopy != null) {
      await _setPttGate(cleanupConfig, false, cleanupCopy, throwOnError: false);
      await _clearIncomingAudio(
        cleanupConfig,
        cleanupCopy,
        throwOnError: false,
      );
      await _restoreBluetoothAfterWebRtc(cleanupConfig, cleanupCopy);
    }
    _disposed = true;
    _generation += 1;
    _statsTimer?.cancel();
    _statsTimer = null;
    _pttWatchdog?.cancel();
    _pttWatchdog = null;
    final socket = _socket;
    final subscription = _socketSubscription;
    final peer = _peer;
    final surface = _surface;
    _socket = null;
    _socketSubscription = null;
    _peer = null;
    _surface = null;
    _activeConfig = null;
    _audioUpstreamNegotiated = null;
    _remoteVideoTrackAttached = false;
    _videoFrameWarningEmitted = false;
    _rendererRecoveryInFlight = false;
    _rendererRecoveryAttempts = 0;
    _producerWaitStartedAt = null;
    _videoWaitStartedAt = null;
    _remoteVideoStream = null;
    _remoteVideoTrackId = null;
    try {
      if (_sessionId != null && socket != null) {
        await socket.send(
          jsonEncode({'type': 'endSession', 'sessionId': _sessionId}),
        );
      }
    } catch (_) {
      // Best-effort shutdown during dispose.
    }
    _sessionId = null;
    await subscription?.cancel();
    try {
      await socket?.close(1000, 'disposed');
    } catch (_) {}
    try {
      await peer?.close();
      await peer?.dispose();
    } catch (_) {}
    try {
      await surface?.clear();
      await surface?.dispose();
    } catch (_) {}
  }

  Future<void> _createPeer(MediaCopy copy, int generation) async {
    final oldPeer = _peer;
    _peer = null;
    _remoteReady = false;
    _audioUpstreamNegotiated = null;
    _pendingIce.clear();
    if (oldPeer != null) {
      await oldPeer.close();
      await oldPeer.dispose();
    }
    final peer = await runtime.createPeerConnection(
      WebRtcPeerCallbacks(
        onIceCandidate: (candidate) => _sendIceCandidate(candidate),
        onRemoteTrack: (track) =>
            unawaited(_attachRemoteTrack(track, copy, generation)),
        onLive: () {
          if (!_isCurrent(generation)) return;
          _videoWaitStartedAt ??= DateTime.now();
          _setState(
            _state.copyWith(
              status: _state.status == DaemonWebRtcSessionStatus.live
                  ? DaemonWebRtcSessionStatus.live
                  : DaemonWebRtcSessionStatus.session,
              detail: _state.status == DaemonWebRtcSessionStatus.live
                  ? copy.webRtcLive
                  : 'WebRTC connected; waiting for video frames',
            ),
          );
          _startStats(generation, copy);
        },
        onDetail: (detail) {
          if (!_isCurrent(generation)) return;
          _setState(_state.copyWith(detail: detail));
        },
        onError: (message) => unawaited(_fail(copy, message, generation)),
      ),
    );
    await peer.addRecvOnlyVideo();
    await peer.prepareSendOnlyAudio();
    await peer.setRemoteAudioMuted(_state.audio.remoteAudioMuted);
    final headsetMode =
        _state.audio.mode == WebRtcAudioMode.headsetConversation;
    final negotiationEnabled =
        headsetMode || _state.audio.mode == WebRtcAudioMode.pushToTalk;
    await _addLocalAudioIfNeeded(
      peer,
      copy,
      enabled: negotiationEnabled,
      stateMicEnabled: headsetMode,
    );
    if (headsetMode) {
      await _acquireVoiceAudioFocus(_activeConfig, copy);
      await _setPttGate(_activeConfig, true, copy);
    }
    if (!_isCurrent(generation)) {
      await peer.close();
      await peer.dispose();
      return;
    }
    _peer = peer;
  }

  Future<void> _addLocalAudioIfNeeded(
    WebRtcPeerConnection peer,
    MediaCopy copy, {
    required bool enabled,
    bool? stateMicEnabled,
  }) async {
    final settings = WebRtcAudioSettings(
      echoCancellation: _state.audio.echoCancellation,
      noiseSuppression: _state.audio.noiseSuppression,
      autoGainControl: _state.audio.autoGainControl,
    );
    try {
      await peer.addLocalAudio(settings, enabled: enabled);
      await peer.setRemoteAudioMuted(_state.audio.remoteAudioMuted);
      _setState(
        _state.copyWith(
          audio: _state.audio.copyWith(
            localCaptureReady: true,
            localMicEnabled: stateMicEnabled ?? enabled,
            detail: copy.webRtcAudioReady,
          ),
        ),
      );
    } catch (error) {
      eventLog.warn(
        '${copy.webRtcAudioError}: $error',
        tags: const ['media', 'webrtc', 'audio'],
      );
      _setState(
        _state.copyWith(
          audio: _state.audio.copyWith(
            localCaptureReady: false,
            localMicEnabled: false,
            detail: error.toString(),
          ),
        ),
      );
      rethrow;
    }
  }

  Future<void> _handleSocketMessage(
    String text,
    MediaCopy copy,
    int generation,
  ) async {
    if (!_isCurrent(generation)) return;
    try {
      final message = DaemonWebRtcSignalMessage.parse(text);
      switch (message.type) {
        case 'welcome':
          await _send({
            'type': 'setPeerStatus',
            'roles': ['listener'],
            'meta': {'name': 'reachy-mini-flutter'},
          });
          await _send({'type': 'list'});
        case 'list':
          final peerId = readDaemonProducerId(
            message.producers.isEmpty ? null : message.producers.first,
          );
          if (peerId.isEmpty) {
            final startedAt = _producerWaitStartedAt ?? DateTime.now();
            _producerWaitStartedAt = startedAt;
            final waited = DateTime.now().difference(startedAt);
            if (waited >= producerWaitTimeout) {
              await _fail(copy, copy.webRtcNoProducer, generation);
              return;
            }
            _setState(
              _state.copyWith(
                status: DaemonWebRtcSessionStatus.signalling,
                detail:
                    '${copy.webRtcSignalling}; waiting for daemon video producer',
              ),
            );
            await Future<void>.delayed(producerPollInterval);
            if (_isCurrent(generation)) {
              await _send({'type': 'list'});
            }
            return;
          }
          _producerWaitStartedAt = null;
          await _createPeer(copy, generation);
          await _send({'type': 'startSession', 'peerId': peerId});
          _setState(
            _state.copyWith(
              status: DaemonWebRtcSessionStatus.session,
              detail: copy.webRtcSession,
            ),
          );
        case 'sessionStarted':
          _sessionId = message.sessionId ?? _sessionId;
          _setState(
            _state.copyWith(
              status: DaemonWebRtcSessionStatus.session,
              detail: copy.webRtcSession,
            ),
          );
        case 'startSession':
          _sessionId = message.sessionId ?? _sessionId;
          final offer = message.offer;
          if (offer != null) await _handleOffer(offer, copy, generation);
        case 'peer':
          _sessionId = message.sessionId ?? _sessionId;
          if (message.sdpType == 'offer' && message.sdpText != null) {
            await _handleOffer(message.sdpText!, copy, generation);
          }
          final ice = _iceFrom(message.ice);
          if (ice != null) await _applyRemoteIce(ice);
        case 'error':
          await _fail(copy, message.details ?? copy.webRtcError, generation);
      }
    } catch (error) {
      await _fail(copy, error.toString(), generation);
    }
  }

  Future<void> _handleOffer(String sdp, MediaCopy copy, int generation) async {
    if (_peer == null) await _createPeer(copy, generation);
    final peer = _peer;
    if (peer == null || !_isCurrent(generation)) return;
    _setState(
      _state.copyWith(
        status: DaemonWebRtcSessionStatus.session,
        detail: 'offer received',
      ),
    );
    await peer.setRemoteOffer(sdp);
    _remoteReady = true;
    final queued = List<WebRtcIceCandidate>.from(_pendingIce);
    _pendingIce.clear();
    for (final candidate in queued) {
      await _applyRemoteIce(candidate);
    }
    final answer = await peer.createAndSetLocalAnswer();
    final answerAudioDirection = sdpMediaDirection(answer, 'audio');
    _audioUpstreamNegotiated = answerAudioDirection == null
        ? null
        : answerAudioDirection == 'sendrecv' ||
              answerAudioDirection == 'sendonly';
    eventLog.info(
      'WebRTC answer created',
      tags: const ['media', 'webrtc', 'sdp'],
      details: {
        'sessionId': _sessionId,
        'answerAudioDirection': answerAudioDirection ?? 'unknown',
        'audioUpstreamNegotiated': _audioUpstreamNegotiated,
        'answerMediaDirections': sdpMediaDirections(answer),
      },
    );
    _setState(
      _state.copyWith(
        audio: _state.audio.copyWith(
          upstreamNegotiated: _audioUpstreamNegotiated,
        ),
      ),
    );
    await _send({
      'type': 'peer',
      'sessionId': _sessionId,
      'sdp': {'type': 'answer', 'sdp': answer},
    });
    if (_audioUpstreamNegotiated == false) {
      eventLog.error(
        'WebRTC answer has no upstream audio sender; PTT will be blocked',
        tags: const ['media', 'webrtc', 'audio', 'sdp'],
        details: {
          'sessionId': _sessionId,
          'answerAudioDirection': answerAudioDirection,
        },
      );
      _setState(
        _state.copyWith(
          audio: _state.audio.copyWith(
            localMicEnabled: false,
            detail: 'WebRTC answer did not negotiate upstream audio',
            upstreamNegotiated: false,
          ),
        ),
      );
    } else if (_state.audio.mode != WebRtcAudioMode.headsetConversation) {
      await peer.setLocalAudioEnabled(false);
      _setState(
        _state.copyWith(
          audio: _state.audio.copyWith(
            localMicEnabled: false,
            upstreamNegotiated: _audioUpstreamNegotiated,
          ),
        ),
      );
    }
    _setState(_state.copyWith(detail: 'answer sent'));
  }

  Future<void> _applyRemoteIce(WebRtcIceCandidate candidate) async {
    final peer = _peer;
    if (peer == null || !_remoteReady) {
      _pendingIce.add(candidate);
      return;
    }
    await peer.addIceCandidate(candidate);
  }

  Future<void> _attachRemoteTrack(
    WebRtcRemoteTrack track,
    MediaCopy copy,
    int generation,
  ) async {
    if (!_isCurrent(generation)) return;
    if (track.kind == 'audio') {
      _setState(
        _state.copyWith(audio: _state.audio.copyWith(remoteAudioActive: true)),
      );
      return;
    }
    if (track.kind != 'video') return;
    _remoteVideoTrackAttached = true;
    _videoWaitStartedAt ??= DateTime.now();
    _remoteVideoStream = track.stream;
    _remoteVideoTrackId = track.trackId;
    await _surface?.attachRemoteStream(track.stream, trackId: track.trackId);
    if (!_isCurrent(generation)) return;
    final hasVideo = _surface?.rendererVisibleFrame == true;
    _setState(
      _state.copyWith(
        status: hasVideo
            ? DaemonWebRtcSessionStatus.live
            : DaemonWebRtcSessionStatus.session,
        detail: hasVideo
            ? copy.webRtcLive
            : 'WebRTC video track attached; waiting for decoded frames',
        stats: _surface?.statsLabel ?? '',
      ),
    );
    _startStats(generation, copy);
  }

  Future<void> _handleSocketDone(MediaCopy copy, int generation) async {
    if (!_isCurrent(generation)) return;
    if (_state.status == DaemonWebRtcSessionStatus.live &&
        _surface?.rendererVisibleFrame == true) {
      _setState(
        _state.copyWith(
          status: DaemonWebRtcSessionStatus.closed,
          detail: copy.webRtcClosed,
        ),
      );
      return;
    }
    await _fail(copy, copy.webRtcClosed, generation, sendEndSession: false);
  }

  Future<void> _fail(
    MediaCopy copy,
    String message,
    int generation, {
    bool sendEndSession = true,
  }) async {
    if (!_isCurrent(generation)) return;
    eventLog.error(
      '${copy.webRtcError}: $message',
      tags: const ['media', 'webrtc'],
    );
    await stop(
      copy,
      nextStatus: DaemonWebRtcSessionStatus.error,
      detail: message,
      emitEvent: false,
      sendEndSession: sendEndSession,
    );
  }

  void _sendIceCandidate(WebRtcIceCandidate candidate) {
    final sessionId = _sessionId;
    if (sessionId == null) return;
    unawaited(
      _send({
        'type': 'peer',
        'sessionId': sessionId,
        'ice': candidate.toJson(),
      }),
    );
  }

  WebRtcIceCandidate? _iceFrom(Map<String, Object?>? record) {
    if (record == null) return null;
    final candidate = record['candidate']?.toString() ?? '';
    if (candidate.isEmpty) return null;
    return WebRtcIceCandidate(
      candidate: candidate,
      sdpMid: record['sdpMid']?.toString(),
      sdpMLineIndex: _intValue(record['sdpMLineIndex']),
    );
  }

  Future<void> _send(Map<String, Object?> payload) async {
    final socket = _socket;
    if (socket == null) return;
    await socket.send(jsonEncode(payload));
  }

  Future<ReachyCommandResult?> _setCameraRuntime(
    AppConfig? config,
    bool active,
    MediaCopy copy, {
    bool throwOnError = true,
  }) async {
    if (config == null) return null;
    final result = await commandClient.execute(
      config,
      buildCameraRuntimeCommand(active: active),
    );
    if (result.ok) {
      eventLog.info(
        active
            ? 'Daemon camera runtime enabled'
            : 'Daemon camera runtime disabled',
        tags: const ['media', 'webrtc', 'camera'],
        details: {
          'commandId': result.commandId,
          'latencyMs': result.latencyMs,
          'runtime': result.data,
        },
      );
      return result;
    }
    final message =
        result.error ?? result.message ?? 'camera runtime command failed';
    eventLog.warn(
      '${copy.webRtcError}: $message',
      tags: const ['media', 'webrtc', 'camera'],
      details: {
        'commandId': result.commandId,
        'status': result.status,
        'latencyMs': result.latencyMs,
        'raw': result.raw,
      },
    );
    if (throwOnError) {
      throw StateError(message);
    }
    return result;
  }

  Future<ReachyCommandResult?> _setPttGate(
    AppConfig? config,
    bool active,
    MediaCopy copy, {
    bool throwOnError = true,
  }) async {
    if (config == null) return null;
    final result = await commandClient.execute(
      config,
      buildWebRtcPttCommand(active: active),
    );
    if (result.ok) {
      eventLog.info(
        active ? 'WebRTC PTT gate opened' : 'WebRTC PTT gate closed',
        tags: const ['media', 'webrtc', 'audio', 'ptt'],
        details: {
          'commandId': result.commandId,
          'latencyMs': result.latencyMs,
          'mixer': _mixerSummary(result.data),
        },
      );
      return result;
    }
    final message = result.error ?? result.message ?? 'PTT gate command failed';
    eventLog.warn(
      '${copy.webRtcAudioError}: $message',
      tags: const ['media', 'webrtc', 'audio'],
      details: {
        'commandId': result.commandId,
        'status': result.status,
        'latencyMs': result.latencyMs,
        'raw': result.raw,
      },
    );
    if (throwOnError) {
      throw StateError(message);
    }
    return result;
  }

  Future<ReachyCommandResult?> _acquireVoiceAudioFocus(
    AppConfig? config,
    MediaCopy copy,
  ) async {
    if (config == null) return null;
    return _suspendBluetoothForWebRtcIfNeeded(config, copy);
  }

  Future<ReachyCommandResult?> _suspendBluetoothForWebRtcIfNeeded(
    AppConfig config,
    MediaCopy copy,
  ) async {
    if (_suspendedBluetoothForWebRtc) return null;
    final status = await _readMixerStatus();
    final bluetooth = _bluetoothSource(status?.data);
    final mixer = _mixerRecord(status?.data);
    final bluetoothRunning =
        _boolValue(bluetooth?['running']) ||
        _boolValue(bluetooth?['active']) ||
        _boolValue(bluetooth?['waitingForAudio']) ||
        _boolValue(mixer?['bluetoothWaitingForAudio']) ||
        _boolValue(mixer?['bluetoothRecovering']) ||
        _boolValue(mixer?['bluetoothReconnectPending']);
    final address =
        _bluetoothAddressFromSource(bluetooth) ??
        _stringValue(mixer?['bluetoothTargetAddress']);
    if (!bluetoothRunning) {
      eventLog.info(
        'WebRTC audio focus acquired; no Bluetooth audio source was running',
        tags: const ['media', 'webrtc', 'audio', 'bluetooth', 'focus'],
        details: {
          'bluetoothRunning': false,
          'bluetooth': _sourceSummary(bluetooth),
          'mixer': _mixerSummary(status?.data),
        },
      );
      return status;
    }
    final result = await commandClient.execute(
      config,
      buildBluetoothAudioSourceCommand(BluetoothAudioSourceAction.stop),
    );
    if (!result.ok) {
      final message =
          result.error ?? result.message ?? 'Bluetooth audio stop failed';
      eventLog.error(
        '${copy.webRtcAudioError}: failed to suspend Bluetooth audio source: $message',
        tags: const ['media', 'webrtc', 'audio', 'bluetooth', 'focus'],
        details: {
          'commandId': result.commandId,
          'status': result.status,
          'latencyMs': result.latencyMs,
          'bluetooth': _sourceSummary(bluetooth),
          'mixer': _mixerSummary(status?.data),
          'raw': result.raw,
        },
      );
      throw StateError(message);
    }
    _suspendedBluetoothForWebRtc = true;
    _suspendedBluetoothAddress = address;
    eventLog.info(
      'WebRTC audio focus acquired; Bluetooth audio source suspended',
      tags: const ['media', 'webrtc', 'audio', 'bluetooth', 'focus'],
      details: {
        'bluetoothRunning': true,
        'restoreAddress': address,
        'bluetooth': _sourceSummary(bluetooth),
        'mixer': _mixerSummary(status?.data),
        'stopResult': result.data,
      },
    );
    return result;
  }

  Future<ReachyCommandResult?> _restoreBluetoothAfterWebRtc(
    AppConfig config,
    MediaCopy copy, {
    bool throwOnError = false,
  }) async {
    if (!_suspendedBluetoothForWebRtc) return null;
    final address = _suspendedBluetoothAddress;
    _suspendedBluetoothForWebRtc = false;
    _suspendedBluetoothAddress = null;
    final result = await commandClient.execute(
      config,
      buildBluetoothAudioSourceCommand(
        BluetoothAudioSourceAction.start,
        address: address,
      ),
    );
    if (result.ok) {
      eventLog.info(
        'Bluetooth audio source restored after WebRTC stop',
        tags: const ['media', 'webrtc', 'audio', 'bluetooth', 'focus'],
        details: {
          'restoreAddress': address,
          'commandId': result.commandId,
          'latencyMs': result.latencyMs,
          'mixer': _mixerSummary(result.data),
        },
      );
      return result;
    }
    final message =
        result.error ?? result.message ?? 'Bluetooth audio restore failed';
    eventLog.warn(
      '${copy.webRtcAudioError}: failed to restore Bluetooth audio source: $message',
      tags: const ['media', 'webrtc', 'audio', 'bluetooth', 'focus'],
      details: {
        'restoreAddress': address,
        'commandId': result.commandId,
        'status': result.status,
        'latencyMs': result.latencyMs,
        'raw': result.raw,
      },
    );
    if (throwOnError) throw StateError(message);
    return result;
  }

  Future<void> _clearIncomingAudio(
    AppConfig? config,
    MediaCopy copy, {
    bool throwOnError = true,
  }) async {
    if (config == null) return;
    final result = await commandClient.execute(
      config,
      buildClearIncomingAudioCommand(),
    );
    if (result.ok) return;
    final message =
        result.error ?? result.message ?? 'clear incoming audio command failed';
    eventLog.warn(
      '${copy.webRtcAudioError}: $message',
      tags: const ['media', 'webrtc', 'audio'],
      details: {
        'commandId': result.commandId,
        'status': result.status,
        'latencyMs': result.latencyMs,
        'raw': result.raw,
      },
    );
    if (throwOnError) {
      throw StateError(message);
    }
  }

  void _startStats(int generation, MediaCopy copy) {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(statsInterval, (_) {
      final peer = _peer;
      if (!_isCurrent(generation) || peer == null) return;
      unawaited(() async {
        final stats = await peer.collectStats();
        if (!_isCurrent(generation)) return;
        final surfaceStats = _surface?.statsLabel ?? '';
        final statFrames = _extractVideoFrames(stats);
        final rtpBytes = _extractVideoBytes(stats);
        final inboundVideoBytes = rtpBytes ?? 0;
        final decodedFrames = statFrames ?? _surface?.decodedFrames ?? 0;
        final hasVisibleVideo = _surface?.rendererVisibleFrame == true;
        final videoFps = hasVisibleVideo
            ? _sampleVideoFps(decodedFrames, DateTime.now())
            : _clearVideoFpsSample();
        final waitingForVideo =
            _remoteVideoTrackAttached ||
            _state.status == DaemonWebRtcSessionStatus.session;
        var nextStatus = _state.status;
        var nextDetail = _state.detail;
        if (hasVisibleVideo) {
          nextStatus = DaemonWebRtcSessionStatus.live;
          nextDetail = copy.webRtcLive;
          _videoFrameWarningEmitted = false;
        } else if (waitingForVideo) {
          _videoWaitStartedAt ??= DateTime.now();
          nextStatus = DaemonWebRtcSessionStatus.session;
          nextDetail = inboundVideoBytes == 0
              ? 'WebRTC connected; waiting for inbound video RTP'
              : decodedFrames > 0
              ? 'WebRTC decoded video frames; waiting for renderer'
              : _remoteVideoTrackAttached
              ? 'WebRTC video track attached; waiting for decoded frames'
              : 'WebRTC connected; waiting for video track';
          final waited = DateTime.now().difference(_videoWaitStartedAt!);
          if (inboundVideoBytes > 0 &&
              decodedFrames > 0 &&
              waited >= rendererRecoveryDelay &&
              _rendererRecoveryAttempts < maxRendererRecoveryAttempts &&
              !_rendererRecoveryInFlight) {
            unawaited(
              _recoverRendererForDecodedVideo(
                generation,
                copy,
                stats: stats,
                surfaceStats: surfaceStats,
                rtpBytes: inboundVideoBytes,
                decodedFrames: decodedFrames,
                waited: waited,
              ),
            );
          }
          if (waited >= const Duration(seconds: 8) &&
              !_videoFrameWarningEmitted) {
            _videoFrameWarningEmitted = true;
            eventLog.warn(
              inboundVideoBytes == 0
                  ? 'WebRTC connected but no inbound video RTP'
                  : decodedFrames > 0
                  ? 'WebRTC decoded frames but renderer has no visible frame'
                  : 'WebRTC connected but no decoded video frames',
              tags: const ['media', 'webrtc', 'video'],
              details: {
                'sessionId': _sessionId,
                'status': nextStatus.name,
                'ice': _remoteReady ? 'connected' : 'waiting',
                'stats': stats,
                'surface': surfaceStats,
                'rtpBytes': inboundVideoBytes,
                'decodedFrames': decodedFrames,
                'rendererVisibleFrame': hasVisibleVideo,
                'rendererGeneration': _surface?.rendererGeneration,
                'rendererRecoveryAttempts': _rendererRecoveryAttempts,
                'remoteVideoTrackAttached': _remoteVideoTrackAttached,
                'errorCode': inboundVideoBytes == 0
                    ? 'webrtc_no_inbound_video_rtp'
                    : decodedFrames > 0
                    ? 'webrtc_no_renderer_visible_frame'
                    : 'webrtc_no_decoded_video_frames',
                'waitedMs': waited.inMilliseconds,
              },
            );
          }
        }
        _setState(
          _state.copyWith(
            status: nextStatus,
            detail: nextDetail,
            videoFps: videoFps,
            stats: [
              stats,
              surfaceStats,
            ].where((item) => item.trim().isNotEmpty).join('\n'),
          ),
        );
      }());
    });
  }

  int? _sampleVideoFps(int decodedFrames, DateTime now) {
    final previousFrames = _lastVideoFpsFrames;
    final previousAt = _lastVideoFpsSampleAt;
    _lastVideoFpsFrames = decodedFrames;
    _lastVideoFpsSampleAt = now;
    if (previousFrames == null || previousAt == null) return null;
    final elapsedMs = now.difference(previousAt).inMilliseconds;
    final frameDelta = decodedFrames - previousFrames;
    if (elapsedMs <= 0 || frameDelta < 0) return null;
    return (frameDelta * 1000 / elapsedMs).round();
  }

  int? _clearVideoFpsSample() {
    _lastVideoFpsFrames = null;
    _lastVideoFpsSampleAt = null;
    return null;
  }

  Future<void> _recoverRendererForDecodedVideo(
    int generation,
    MediaCopy copy, {
    required String stats,
    required String surfaceStats,
    required int rtpBytes,
    required int decodedFrames,
    required Duration waited,
  }) async {
    final surface = _surface;
    if (!_isCurrent(generation) ||
        surface == null ||
        _remoteVideoStream == null ||
        _rendererRecoveryInFlight ||
        _rendererRecoveryAttempts >= maxRendererRecoveryAttempts) {
      return;
    }
    _rendererRecoveryInFlight = true;
    _rendererRecoveryAttempts += 1;
    final attempt = _rendererRecoveryAttempts;
    final beforeGeneration = surface.rendererGeneration;
    try {
      final recovered = await surface.recoverRenderer();
      if (!_isCurrent(generation)) return;
      eventLog.warn(
        recovered
            ? 'WebRTC decoded frames reached Flutter; renderer rebound'
            : 'WebRTC renderer recovery skipped because no remote stream is bound',
        tags: const ['media', 'webrtc', 'video'],
        details: {
          'sessionId': _sessionId,
          'attempt': attempt,
          'beforeRendererGeneration': beforeGeneration,
          'afterRendererGeneration': surface.rendererGeneration,
          'rtpBytes': rtpBytes,
          'decodedFrames': decodedFrames,
          'waitedMs': waited.inMilliseconds,
          'stats': stats,
          'surface': surfaceStats,
          'trackId': _remoteVideoTrackId,
        },
      );
      _setState(
        _state.copyWith(
          surface: surface,
          detail: recovered
              ? 'WebRTC renderer rebound; waiting for visible frame'
              : _state.detail,
          stats: [
            stats,
            surface.statsLabel,
          ].where((item) => item.trim().isNotEmpty).join('\n'),
        ),
      );
    } catch (error) {
      if (!_isCurrent(generation)) return;
      eventLog.error(
        'WebRTC renderer recovery failed: $error',
        tags: const ['media', 'webrtc', 'video'],
        details: {
          'sessionId': _sessionId,
          'attempt': attempt,
          'rtpBytes': rtpBytes,
          'decodedFrames': decodedFrames,
          'waitedMs': waited.inMilliseconds,
          'stats': stats,
          'surface': surfaceStats,
          'trackId': _remoteVideoTrackId,
        },
      );
    } finally {
      _rendererRecoveryInFlight = false;
    }
  }

  void _schedulePttWatchdog(MediaCopy copy) {
    _pttWatchdog?.cancel();
    final generation = _generation;
    _pttWatchdog = Timer(const Duration(seconds: 2), () {
      if (!_isCurrent(generation) || !_state.audio.localMicEnabled) return;
      unawaited(() async {
        final peer = _peer;
        if (peer == null || !_isCurrent(generation)) return;
        final stats = await peer.collectStats();
        if (!_isCurrent(generation) || !_state.audio.localMicEnabled) return;
        final audioOut = _extractAudioOutBytes(stats);
        final status = await _readMixerStatus();
        if (!_isCurrent(generation) || !_state.audio.localMicEnabled) return;
        final webrtcSources = _webrtcSourceCount(status?.data);
        final details = {
          'stats': stats,
          'audioOutBytes': audioOut,
          'webrtcSources': webrtcSources,
          'mixer': _mixerSummary(status?.data),
        };
        if (audioOut == null || webrtcSources == 0) {
          eventLog.error(
            'WebRTC PTT audio is not reaching daemon mixer',
            tags: const ['media', 'webrtc', 'audio', 'ptt'],
            details: details,
          );
          _setState(
            _state.copyWith(
              audio: _state.audio.copyWith(
                detail: 'PTT audio not reaching daemon mixer',
              ),
            ),
          );
          return;
        }
        if (audioOut <= 0) {
          eventLog.warn(
            'WebRTC PTT audio sender exists but has sent no bytes yet',
            tags: const ['media', 'webrtc', 'audio', 'ptt'],
            details: details,
          );
          return;
        }
        eventLog.info(
          'WebRTC PTT audio path active',
          tags: const ['media', 'webrtc', 'audio', 'ptt'],
          details: details,
        );
      }());
    });
  }

  Future<ReachyCommandResult?> _readMixerStatus() async {
    final config = _activeConfig;
    if (config == null) return null;
    try {
      return await commandClient.execute(
        config,
        buildBluetoothAudioSourceCommand(BluetoothAudioSourceAction.status),
      );
    } catch (error) {
      eventLog.warn(
        'Failed to read daemon mixer status: $error',
        tags: const ['media', 'audio', 'diagnostics'],
      );
      return null;
    }
  }

  void _setState(DaemonWebRtcSessionState state) {
    if (_disposed) return;
    _state = state;
    onStateChanged(state);
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;
}

int? _extractAudioOutBytes(String stats) {
  final match = RegExp(r'audio-out=([0-9]+)').firstMatch(stats);
  if (match == null) return null;
  return int.tryParse(match.group(1) ?? '');
}

int? _extractVideoFrames(String stats) {
  final match = RegExp(r'frames=([0-9]+)').firstMatch(stats);
  if (match == null) return null;
  return int.tryParse(match.group(1) ?? '');
}

int? _extractVideoBytes(String stats) {
  final match = RegExp(r'bytes=([0-9]+)').firstMatch(stats);
  if (match == null) return null;
  return int.tryParse(match.group(1) ?? '');
}

int _webrtcSourceCount(Object? value) {
  final mixer = _mixerRecord(value);
  final webrtc = mixer?['webrtc'];
  if (webrtc is List) return webrtc.length;
  final sources = mixer?['sources'];
  if (sources is! List) return 0;
  return sources.where((source) {
    final record = _record(source);
    return record?['kind'] == 'webrtc';
  }).length;
}

Map<String, Object?>? _bluetoothSource(Object? value) {
  final mixer = _mixerRecord(value);
  final bluetooth = _record(mixer?['bluetooth']);
  if (bluetooth != null) return bluetooth;
  final sources = mixer?['sources'];
  if (sources is! List) return null;
  for (final source in sources) {
    final record = _record(source);
    if (record?['kind'] == 'bluetooth') return record;
  }
  return null;
}

Map<String, Object?> _mixerSummary(Object? value) {
  final mixer = _mixerRecord(value);
  if (mixer == null) return const <String, Object?>{};
  return {
    'running': mixer['running'],
    'latencyMs': mixer['latencyMs'],
    'queueLevel': mixer['queueLevel'],
    'droppedBuffers': mixer['droppedBuffers'],
    'activeSources': mixer['activeSources'],
    'overloaded': mixer['overloaded'],
    'ptt': mixer['ptt'],
    'bluetooth': _sourceSummary(mixer['bluetooth']),
    'webrtcSources': _webrtcSourceCount(mixer),
    'lastError': mixer['lastError'],
  };
}

Map<String, String> sdpMediaDirections(String sdp) {
  final sections = _sdpMediaSections(sdp);
  return {
    for (final entry in sections.entries)
      entry.key: _mediaDirection(entry.value) ?? 'sendrecv',
  };
}

String? sdpMediaDirection(String sdp, String kind) {
  final section = _sdpMediaSections(sdp)[kind];
  if (section == null) return null;
  return _mediaDirection(section) ?? 'sendrecv';
}

Map<String, List<String>> _sdpMediaSections(String sdp) {
  final sections = <String, List<String>>{};
  String? currentKind;
  for (final rawLine
      in sdp.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('m=')) {
      final parts = line.substring(2).split(RegExp(r'\s+'));
      currentKind = parts.isEmpty ? null : parts.first;
      if (currentKind != null && currentKind.isNotEmpty) {
        sections.putIfAbsent(currentKind, () => <String>[]).add(line);
      }
      continue;
    }
    if (currentKind != null) {
      sections[currentKind]!.add(line);
    }
  }
  return sections;
}

String? _mediaDirection(List<String> lines) {
  for (final line in lines) {
    if (line == 'a=sendrecv') return 'sendrecv';
    if (line == 'a=sendonly') return 'sendonly';
    if (line == 'a=recvonly') return 'recvonly';
    if (line == 'a=inactive') return 'inactive';
  }
  return null;
}

Map<String, Object?>? _mixerRecord(Object? value) {
  final root = _record(value);
  final data = _record(root?['data']) ?? root;
  return _record(data?['audioMixer']) ?? _record(data?['audio_mixer']) ?? data;
}

Map<String, Object?>? _sourceSummary(Object? value) {
  final source = _record(value);
  if (source == null) return null;
  return {
    'id': source['id'],
    'kind': source['kind'],
    'running': source['running'],
    'active': source['active'],
    'latencyMs': source['latencyMs'],
    'queueLevel': source['queueLevel'],
    'droppedBuffers': source['droppedBuffers'],
    'ducked': source['ducked'],
    'dropReason': source['dropReason'],
  };
}

String? _bluetoothAddressFromSource(Map<String, Object?>? source) {
  if (source == null) return null;
  final metadata = _record(source['metadata']);
  return _stringValue(metadata?['address']) ??
      _stringValue(source['address']) ??
      _addressFromBluealsaDevice(_stringValue(metadata?['device'])) ??
      _addressFromBluealsaDevice(_stringValue(source['device'])) ??
      _addressFromBluealsaDevice(_stringValue(source['source']));
}

String? _addressFromBluealsaDevice(String? value) {
  if (value == null) return null;
  final match = RegExp(r'DEV=([0-9A-Fa-f:]{17})').firstMatch(value);
  return match?.group(1)?.toUpperCase();
}

String? _stringValue(Object? value) {
  final text = value?.toString().trim();
  if (text == null || text.isEmpty || text == '--') return null;
  return text;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

bool _boolValue(Object? value) {
  if (value is bool) return value;
  if (value is num) return value > 0;
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    return const {
      'true',
      'yes',
      'ok',
      'ready',
      'running',
      'active',
      'on',
    }.contains(normalized);
  }
  return false;
}

int? _intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}
