import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'reachy_webrtc_runtime.dart';

class FlutterWebRtcRuntime implements ReachyWebRtcRuntime {
  const FlutterWebRtcRuntime();

  @override
  Future<WebRtcRuntimeCapabilities> probe() async {
    rtc.RTCVideoRenderer? renderer;
    rtc.RTCPeerConnection? peer;
    try {
      renderer = rtc.RTCVideoRenderer();
      await renderer.initialize();
      peer = await rtc.createPeerConnection(const {
        'iceServers': <Object>[],
        'bundlePolicy': 'max-bundle',
        'rtcpMuxPolicy': 'require',
      });
      await peer.addTransceiver(
        kind: rtc.RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: rtc.RTCRtpTransceiverInit(
          direction: rtc.TransceiverDirection.RecvOnly,
        ),
      );
      await peer.close();
      await peer.dispose();
      await renderer.dispose();
      return WebRtcRuntimeCapabilities.available(
        'flutter_webrtc runtime ready',
      );
    } catch (error) {
      try {
        await peer?.close();
        await peer?.dispose();
      } catch (_) {
        // Best-effort cleanup after a failed capability probe.
      }
      try {
        await renderer?.dispose();
      } catch (_) {
        // Best-effort cleanup after a failed capability probe.
      }
      return WebRtcRuntimeCapabilities.unavailable(error.toString());
    }
  }

  @override
  Future<WebRtcPeerConnection> createPeerConnection(
    WebRtcPeerCallbacks callbacks,
  ) async {
    final peer = await rtc.createPeerConnection(const {
      'iceServers': <Object>[],
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    });
    return _FlutterWebRtcPeerConnection(peer, callbacks);
  }

  @override
  Future<WebRtcVideoSurfaceHandle> createVideoSurface() async {
    final renderer = rtc.RTCVideoRenderer();
    await renderer.initialize();
    return _FlutterWebRtcVideoSurfaceHandle(renderer);
  }
}

class _FlutterWebRtcPeerConnection implements WebRtcPeerConnection {
  _FlutterWebRtcPeerConnection(this._peer, this._callbacks) {
    _peer.onIceCandidate = (candidate) {
      final value = candidate.candidate;
      if (value == null || value.isEmpty) return;
      _callbacks.onIceCandidate?.call(
        WebRtcIceCandidate(
          candidate: value,
          sdpMid: candidate.sdpMid,
          sdpMLineIndex: candidate.sdpMLineIndex,
        ),
      );
    };
    _peer.onTrack = (event) {
      final track = event.track;
      final kind = track.kind ?? '';
      if (kind == 'audio') {
        _remoteAudioTracks.add(track);
        track.enabled = !_remoteAudioMuted;
      }
      if (kind != 'video' && kind != 'audio') return;
      if (event.streams.isEmpty) return;
      _callbacks.onRemoteTrack?.call(
        WebRtcRemoteTrack(
          kind: kind,
          stream: event.streams.first,
          trackId: track.id ?? '',
        ),
      );
    };
    _peer.onIceConnectionState = (state) {
      final label = _enumTail(state.name);
      _callbacks.onDetail?.call('ice=$label');
      if (state == rtc.RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == rtc.RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _callbacks.onLive?.call();
      }
      if (state == rtc.RTCIceConnectionState.RTCIceConnectionStateFailed ||
          state ==
              rtc.RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        _callbacks.onError?.call('ice=$label');
      }
    };
    _peer.onConnectionState = (state) {
      final label = _enumTail(state.name);
      _callbacks.onDetail?.call('peer=$label');
      if (state == rtc.RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _callbacks.onLive?.call();
      }
      if (state == rtc.RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state ==
              rtc.RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _callbacks.onError?.call('peer=$label');
      }
    };
  }

  final rtc.RTCPeerConnection _peer;
  final WebRtcPeerCallbacks _callbacks;
  rtc.MediaStream? _localAudioStream;
  rtc.RTCRtpSender? _localAudioSender;
  rtc.RTCRtpTransceiver? _localAudioTransceiver;
  final List<rtc.MediaStreamTrack> _localAudioTracks = <rtc.MediaStreamTrack>[];
  final List<rtc.MediaStreamTrack> _remoteAudioTracks =
      <rtc.MediaStreamTrack>[];
  bool _remoteAudioMuted = false;

  @override
  Future<void> addRecvOnlyVideo() {
    return _peer.addTransceiver(
      kind: rtc.RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: rtc.RTCRtpTransceiverInit(
        direction: rtc.TransceiverDirection.RecvOnly,
      ),
    );
  }

  @override
  Future<void> prepareSendOnlyAudio() async {
    if (_localAudioSender != null) return;
    _localAudioTransceiver = await _peer.addTransceiver(
      kind: rtc.RTCRtpMediaType.RTCRtpMediaTypeAudio,
      init: rtc.RTCRtpTransceiverInit(
        direction: rtc.TransceiverDirection.SendRecv,
      ),
    );
    _localAudioSender = _localAudioTransceiver?.sender;
    _callbacks.onDetail?.call('audio=sender prepared');
  }

  @override
  Future<void> addLocalAudio(
    WebRtcAudioSettings settings, {
    required bool enabled,
  }) async {
    if (_localAudioStream != null) {
      await setLocalAudioEnabled(enabled);
      return;
    }
    final stream = await rtc.navigator.mediaDevices.getUserMedia(
      settings.toMediaConstraints(),
    );
    _localAudioStream = stream;
    final tracks = stream.getAudioTracks();
    _localAudioTracks
      ..clear()
      ..addAll(tracks);
    for (final track in tracks) {
      track.enabled = enabled;
    }
    if (tracks.isNotEmpty) {
      await prepareSendOnlyAudio();
      final sender = _localAudioSender;
      if (sender != null) {
        await sender.replaceTrack(tracks.first);
      } else {
        _localAudioSender = await _peer.addTrack(tracks.first, stream);
      }
    }
    _callbacks.onDetail?.call(
      'audio=local mic ${enabled ? 'enabled' : 'muted'} '
      'aec=${settings.echoCancellation} ns=${settings.noiseSuppression} '
      'agc=${settings.autoGainControl}',
    );
  }

  @override
  Future<void> setLocalAudioEnabled(bool enabled) async {
    for (final track in _localAudioTracks) {
      track.enabled = enabled;
    }
    _callbacks.onDetail?.call(
      'audio=local mic ${enabled ? 'enabled' : 'muted'}',
    );
  }

  @override
  Future<void> releaseLocalAudio() async {
    await _clearLocalAudioTrack();
    _callbacks.onDetail?.call('audio=local mic released');
  }

  @override
  Future<void> setRemoteAudioMuted(bool muted) async {
    _remoteAudioMuted = muted;
    for (final track in _remoteAudioTracks) {
      track.enabled = !muted;
    }
    _callbacks.onDetail?.call('audio=remote ${muted ? 'muted' : 'unmuted'}');
  }

  @override
  Future<void> addIceCandidate(WebRtcIceCandidate candidate) {
    return _peer.addCandidate(
      rtc.RTCIceCandidate(
        candidate.candidate,
        candidate.sdpMid,
        candidate.sdpMLineIndex,
      ),
    );
  }

  @override
  Future<String> createAndSetLocalAnswer() async {
    final answer = await _peer.createAnswer();
    await _peer.setLocalDescription(answer);
    return answer.sdp ?? '';
  }

  @override
  Future<void> setRemoteOffer(String sdp) {
    return _peer.setRemoteDescription(
      rtc.RTCSessionDescription(normalizeReachyDaemonOfferSdp(sdp), 'offer'),
    );
  }

  @override
  Future<String> collectStats() async {
    final stats = await _peer.getStats();
    rtc.StatsReport? inbound;
    rtc.StatsReport? audioInbound;
    rtc.StatsReport? audioOutbound;
    rtc.StatsReport? codec;
    for (final report in stats) {
      if (report.type == 'inbound-rtp' &&
          (report.values['kind'] == 'video' ||
              report.values['mediaType'] == 'video')) {
        inbound = report;
      }
      if (report.type == 'inbound-rtp' &&
          (report.values['kind'] == 'audio' ||
              report.values['mediaType'] == 'audio')) {
        audioInbound = report;
      }
      if (report.type == 'outbound-rtp' &&
          (report.values['kind'] == 'audio' ||
              report.values['mediaType'] == 'audio')) {
        audioOutbound = report;
      }
      if (report.type == 'codec' &&
          report.values['mimeType'].toString().toLowerCase().startsWith(
            'video/',
          )) {
        codec = report;
      }
    }
    final values = inbound?.values ?? const <Object?, Object?>{};
    return [
      'bytes=${values['bytesReceived'] ?? 0}',
      'packets=${values['packetsReceived'] ?? 0}',
      'frames=${values['framesDecoded'] ?? values['framesReceived'] ?? 0}',
      if (audioInbound != null)
        'audio-in=${audioInbound.values['bytesReceived'] ?? 0}',
      if (audioOutbound != null)
        'audio-out=${audioOutbound.values['bytesSent'] ?? 0}',
      if (codec?.values['mimeType'] != null)
        'codec=${codec!.values['mimeType']}',
    ].join(' ');
  }

  @override
  Future<void> close() async {
    await _disposeLocalAudio();
    await _peer.close();
  }

  @override
  Future<void> dispose() async {
    await _disposeLocalAudio();
    await _peer.dispose();
  }

  Future<void> _disposeLocalAudio() async {
    await _clearLocalAudioTrack();
  }

  Future<void> _clearLocalAudioTrack() async {
    final stream = _localAudioStream;
    _localAudioStream = null;
    try {
      await _localAudioSender?.replaceTrack(null);
    } catch (_) {
      // Best-effort sender cleanup during mute/shutdown.
    }
    for (final track in _localAudioTracks) {
      try {
        await track.stop();
      } catch (_) {
        // Best-effort microphone release during WebRTC shutdown.
      }
    }
    _localAudioTracks.clear();
    try {
      await stream?.dispose();
    } catch (_) {
      // Ignore media stream disposal errors during shutdown.
    }
  }
}

class _FlutterWebRtcVideoSurfaceHandle implements WebRtcVideoSurfaceHandle {
  _FlutterWebRtcVideoSurfaceHandle(this._renderer);

  final rtc.RTCVideoRenderer _renderer;

  @override
  Widget buildView({required Widget placeholder}) {
    return rtc.RTCVideoView(_renderer, placeholderBuilder: (_) => placeholder);
  }

  @override
  Future<void> attachRemoteStream(Object stream, {String? trackId}) async {
    if (stream is! rtc.MediaStream) {
      throw ArgumentError(
        'Expected MediaStream, received ${stream.runtimeType}',
      );
    }
    await _renderer.setSrcObject(stream: stream, trackId: trackId);
  }

  @override
  Future<void> clear() async {
    _renderer.srcObject = null;
  }

  @override
  bool get hasVideo =>
      _renderer.renderVideo ||
      _renderer.videoWidth > 0 ||
      _renderer.videoHeight > 0;

  @override
  String get statsLabel =>
      'video=${_renderer.videoWidth}x${_renderer.videoHeight}';

  @override
  Future<void> dispose() async {
    try {
      _renderer.srcObject = null;
    } catch (_) {
      // Ignore renderer state during app shutdown.
    }
    await _renderer.dispose();
  }
}

String _enumTail(String value) {
  final index = value.lastIndexOf('.');
  return index >= 0 ? value.substring(index + 1) : value;
}

String normalizeReachyDaemonOfferSdp(String sdp) {
  final lines = sdp.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final normalized = [
    for (final line in lines)
      if (line.trimRight() != 'a=rtcp-mux-only') line.trimRight(),
  ].join('\r\n');
  // The Windows flutter_webrtc parser rejects daemon offers if generic string
  // parsing strips the terminal CRLF from the SDP payload.
  if (normalized.isEmpty || normalized.endsWith('\r\n')) return normalized;
  return '$normalized\r\n';
}
