import 'package:flutter/widgets.dart';

import 'reachy_webrtc_runtime.dart';

class FakeWebRtcRuntime implements ReachyWebRtcRuntime {
  FakeWebRtcRuntime({
    WebRtcRuntimeCapabilities? capabilities,
    this.probeDelay = Duration.zero,
    this.answerSdp = 'fake-answer',
    this.visibleFrameOnAttach = true,
    this.visibleFrameAfterRecovery = true,
  }) : capabilities =
           capabilities ?? WebRtcRuntimeCapabilities.available('fake ready');

  WebRtcRuntimeCapabilities capabilities;
  Duration probeDelay;
  String answerSdp;
  bool visibleFrameOnAttach;
  bool visibleFrameAfterRecovery;
  final peers = <FakeWebRtcPeerConnection>[];
  final surfaces = <FakeWebRtcVideoSurfaceHandle>[];
  int probeCount = 0;

  @override
  Future<WebRtcRuntimeCapabilities> probe() async {
    probeCount += 1;
    if (probeDelay > Duration.zero) {
      await Future<void>.delayed(probeDelay);
    }
    return capabilities;
  }

  @override
  Future<WebRtcPeerConnection> createPeerConnection(
    WebRtcPeerCallbacks callbacks,
  ) async {
    final peer = FakeWebRtcPeerConnection(callbacks, answerSdp);
    peers.add(peer);
    return peer;
  }

  @override
  Future<WebRtcVideoSurfaceHandle> createVideoSurface() async {
    final surface = FakeWebRtcVideoSurfaceHandle(
      visibleFrameOnAttach: visibleFrameOnAttach,
      visibleFrameAfterRecovery: visibleFrameAfterRecovery,
    );
    surfaces.add(surface);
    return surface;
  }
}

class FakeWebRtcPeerConnection implements WebRtcPeerConnection {
  FakeWebRtcPeerConnection(this.callbacks, this.answerSdp);

  final WebRtcPeerCallbacks callbacks;
  final String answerSdp;
  final iceCandidates = <WebRtcIceCandidate>[];
  String? remoteOffer;
  bool recvOnlyVideoAdded = false;
  bool sendOnlyAudioPrepared = false;
  bool localAudioAdded = false;
  bool localAudioEnabled = false;
  bool remoteAudioMuted = false;
  bool closed = false;
  bool disposed = false;
  String stats = 'fake-stats';

  void emitIce(WebRtcIceCandidate candidate) {
    callbacks.onIceCandidate?.call(candidate);
  }

  void emitRemoteVideoTrack([Object stream = 'fake-stream']) {
    callbacks.onRemoteTrack?.call(
      WebRtcRemoteTrack(kind: 'video', stream: stream, trackId: 'video-0'),
    );
  }

  void emitRemoteAudioTrack([Object stream = 'fake-audio-stream']) {
    callbacks.onRemoteTrack?.call(
      WebRtcRemoteTrack(kind: 'audio', stream: stream, trackId: 'audio-0'),
    );
  }

  void emitLive() {
    callbacks.onLive?.call();
  }

  void emitError(String message) {
    callbacks.onError?.call(message);
  }

  @override
  Future<void> addRecvOnlyVideo() async {
    recvOnlyVideoAdded = true;
  }

  @override
  Future<void> prepareSendOnlyAudio() async {
    sendOnlyAudioPrepared = true;
  }

  @override
  Future<void> addLocalAudio(
    WebRtcAudioSettings settings, {
    required bool enabled,
  }) async {
    localAudioAdded = true;
    localAudioEnabled = enabled;
  }

  @override
  Future<void> setLocalAudioEnabled(bool enabled) async {
    localAudioEnabled = enabled;
  }

  @override
  Future<void> releaseLocalAudio() async {
    localAudioEnabled = false;
    localAudioAdded = false;
  }

  @override
  Future<void> setRemoteAudioMuted(bool muted) async {
    remoteAudioMuted = muted;
  }

  @override
  Future<void> addIceCandidate(WebRtcIceCandidate candidate) async {
    iceCandidates.add(candidate);
  }

  @override
  Future<String> createAndSetLocalAnswer() async {
    return answerSdp;
  }

  @override
  Future<void> setRemoteOffer(String sdp) async {
    remoteOffer = sdp;
  }

  @override
  Future<String> collectStats() async {
    return stats;
  }

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class FakeWebRtcVideoSurfaceHandle implements WebRtcVideoSurfaceHandle {
  FakeWebRtcVideoSurfaceHandle({
    this.visibleFrameOnAttach = true,
    this.visibleFrameAfterRecovery = true,
  });

  final bool visibleFrameOnAttach;
  final bool visibleFrameAfterRecovery;
  Object? stream;
  String? trackId;
  bool cleared = false;
  bool disposed = false;
  bool visibleFrame = false;
  int frameCount = 0;
  int recoverCount = 0;
  int _rendererGeneration = 0;

  @override
  Widget buildView({required Widget placeholder}) {
    return placeholder;
  }

  @override
  Future<void> attachRemoteStream(Object stream, {String? trackId}) async {
    this.stream = stream;
    this.trackId = trackId;
    cleared = false;
    visibleFrame = visibleFrameOnAttach;
    frameCount = visibleFrame ? 1 : 0;
  }

  @override
  Future<bool> recoverRenderer() async {
    if (stream == null) return false;
    recoverCount += 1;
    _rendererGeneration += 1;
    visibleFrame = visibleFrameAfterRecovery;
    frameCount = visibleFrame ? 1 : 0;
    return true;
  }

  @override
  Future<void> clear() async {
    stream = null;
    trackId = null;
    cleared = true;
    visibleFrame = false;
    frameCount = 0;
  }

  @override
  bool get hasVideo => rendererVisibleFrame;

  @override
  bool get rendererVisibleFrame => stream != null && visibleFrame;

  @override
  int get rendererGeneration => _rendererGeneration;

  @override
  int get decodedFrames => frameCount;

  @override
  String get statsLabel => hasVideo
      ? 'fake-video=1 visible=true rendererGeneration=$_rendererGeneration'
      : 'fake-video=0 visible=false rendererGeneration=$_rendererGeneration';

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}
