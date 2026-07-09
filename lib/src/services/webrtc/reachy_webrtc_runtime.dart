import 'package:flutter/widgets.dart';

enum WebRtcRuntimeStatus { unknown, checking, available, unavailable }

enum WebRtcAudioMode { listenOnly, pushToTalk, headsetConversation }

class WebRtcAudioSettings {
  const WebRtcAudioSettings({
    this.echoCancellation = true,
    this.noiseSuppression = true,
    this.autoGainControl = true,
  });

  final bool echoCancellation;
  final bool noiseSuppression;
  final bool autoGainControl;

  Map<String, Object?> toMediaConstraints() {
    return {
      'audio': {
        'echoCancellation': echoCancellation,
        'noiseSuppression': noiseSuppression,
        'autoGainControl': autoGainControl,
      },
      'video': false,
    };
  }
}

class WebRtcAudioState {
  const WebRtcAudioState({
    required this.mode,
    required this.localCaptureReady,
    required this.localMicEnabled,
    required this.remoteAudioActive,
    required this.remoteAudioMuted,
    required this.upstreamNegotiated,
    required this.echoCancellation,
    required this.noiseSuppression,
    required this.autoGainControl,
    required this.detail,
  });

  factory WebRtcAudioState.initial() {
    return const WebRtcAudioState(
      mode: WebRtcAudioMode.listenOnly,
      localCaptureReady: false,
      localMicEnabled: false,
      remoteAudioActive: false,
      remoteAudioMuted: false,
      upstreamNegotiated: null,
      echoCancellation: true,
      noiseSuppression: true,
      autoGainControl: true,
      detail: '',
    );
  }

  final WebRtcAudioMode mode;
  final bool localCaptureReady;
  final bool localMicEnabled;
  final bool remoteAudioActive;
  final bool remoteAudioMuted;
  final bool? upstreamNegotiated;
  final bool echoCancellation;
  final bool noiseSuppression;
  final bool autoGainControl;
  final String detail;

  WebRtcAudioState copyWith({
    WebRtcAudioMode? mode,
    bool? localCaptureReady,
    bool? localMicEnabled,
    bool? remoteAudioActive,
    bool? remoteAudioMuted,
    Object? upstreamNegotiated = _unchanged,
    bool? echoCancellation,
    bool? noiseSuppression,
    bool? autoGainControl,
    String? detail,
  }) {
    return WebRtcAudioState(
      mode: mode ?? this.mode,
      localCaptureReady: localCaptureReady ?? this.localCaptureReady,
      localMicEnabled: localMicEnabled ?? this.localMicEnabled,
      remoteAudioActive: remoteAudioActive ?? this.remoteAudioActive,
      remoteAudioMuted: remoteAudioMuted ?? this.remoteAudioMuted,
      upstreamNegotiated: upstreamNegotiated == _unchanged
          ? this.upstreamNegotiated
          : upstreamNegotiated as bool?,
      echoCancellation: echoCancellation ?? this.echoCancellation,
      noiseSuppression: noiseSuppression ?? this.noiseSuppression,
      autoGainControl: autoGainControl ?? this.autoGainControl,
      detail: detail ?? this.detail,
    );
  }
}

const Object _unchanged = Object();

class WebRtcRuntimeCapabilities {
  const WebRtcRuntimeCapabilities({
    required this.status,
    required this.peerConnection,
    required this.videoRenderer,
    required this.detail,
    this.checkedAt,
  });

  factory WebRtcRuntimeCapabilities.unknown() {
    return const WebRtcRuntimeCapabilities(
      status: WebRtcRuntimeStatus.unknown,
      peerConnection: false,
      videoRenderer: false,
      detail: '',
    );
  }

  factory WebRtcRuntimeCapabilities.checking(String detail) {
    return WebRtcRuntimeCapabilities(
      status: WebRtcRuntimeStatus.checking,
      peerConnection: false,
      videoRenderer: false,
      detail: detail,
      checkedAt: DateTime.now(),
    );
  }

  factory WebRtcRuntimeCapabilities.available(String detail) {
    return WebRtcRuntimeCapabilities(
      status: WebRtcRuntimeStatus.available,
      peerConnection: true,
      videoRenderer: true,
      detail: detail,
      checkedAt: DateTime.now(),
    );
  }

  factory WebRtcRuntimeCapabilities.unavailable(String detail) {
    return WebRtcRuntimeCapabilities(
      status: WebRtcRuntimeStatus.unavailable,
      peerConnection: false,
      videoRenderer: false,
      detail: detail,
      checkedAt: DateTime.now(),
    );
  }

  final WebRtcRuntimeStatus status;
  final bool peerConnection;
  final bool videoRenderer;
  final String detail;
  final DateTime? checkedAt;

  bool get available =>
      status == WebRtcRuntimeStatus.available &&
      peerConnection &&
      videoRenderer;
}

class WebRtcIceCandidate {
  const WebRtcIceCandidate({
    required this.candidate,
    required this.sdpMid,
    required this.sdpMLineIndex,
  });

  final String candidate;
  final String? sdpMid;
  final int? sdpMLineIndex;

  Map<String, Object?> toJson() {
    return {
      'candidate': candidate,
      'sdpMid': sdpMid ?? '',
      'sdpMLineIndex': sdpMLineIndex ?? 0,
    };
  }
}

class WebRtcRemoteTrack {
  const WebRtcRemoteTrack({
    required this.kind,
    required this.stream,
    required this.trackId,
  });

  final String kind;
  final Object stream;
  final String trackId;
}

class WebRtcPeerCallbacks {
  const WebRtcPeerCallbacks({
    this.onIceCandidate,
    this.onRemoteTrack,
    this.onLive,
    this.onDetail,
    this.onError,
  });

  final void Function(WebRtcIceCandidate candidate)? onIceCandidate;
  final void Function(WebRtcRemoteTrack track)? onRemoteTrack;
  final void Function()? onLive;
  final void Function(String detail)? onDetail;
  final void Function(String error)? onError;
}

abstract interface class WebRtcPeerConnection {
  Future<void> addRecvOnlyVideo();

  Future<void> prepareSendOnlyAudio();

  Future<void> addLocalAudio(
    WebRtcAudioSettings settings, {
    required bool enabled,
  });

  Future<void> setLocalAudioEnabled(bool enabled);

  Future<void> releaseLocalAudio();

  Future<void> setRemoteAudioMuted(bool muted);

  Future<void> setRemoteOffer(String sdp);

  Future<String> createAndSetLocalAnswer();

  Future<void> addIceCandidate(WebRtcIceCandidate candidate);

  Future<String> collectStats();

  Future<void> close();

  Future<void> dispose();
}

abstract interface class WebRtcVideoSurfaceHandle {
  Widget buildView({required Widget placeholder});

  Future<void> attachRemoteStream(Object stream, {String? trackId});

  Future<bool> recoverRenderer();

  Future<void> clear();

  bool get hasVideo;

  bool get rendererVisibleFrame;

  int get rendererGeneration;

  int get decodedFrames;

  String get statsLabel;

  Future<void> dispose();
}

abstract interface class ReachyWebRtcRuntime {
  Future<WebRtcRuntimeCapabilities> probe();

  Future<WebRtcVideoSurfaceHandle> createVideoSurface();

  Future<WebRtcPeerConnection> createPeerConnection(
    WebRtcPeerCallbacks callbacks,
  );
}
