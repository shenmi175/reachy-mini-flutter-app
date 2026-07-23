import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import 'reachy_livekit_runtime.dart';

class FlutterLiveKitRuntime implements ReachyLiveKitRuntime {
  const FlutterLiveKitRuntime();

  @override
  Future<LiveKitRuntimeCapabilities> probe() async {
    return LiveKitRuntimeCapabilities.available('livekit_client runtime ready');
  }

  @override
  Future<LiveKitRoomHandle> connect(
    LiveKitConnectionInfo connection, {
    required LiveKitRoomCallbacks callbacks,
    bool publishMicrophone = false,
  }) async {
    final room = lk.Room(
      roomOptions: const lk.RoomOptions(
        adaptiveStream: true,
        defaultAudioCaptureOptions: lk.AudioCaptureOptions(
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
          highPassFilter: true,
          voiceIsolation: true,
          typingNoiseDetection: true,
          stopAudioCaptureOnMute: false,
        ),
      ),
    );
    final handle = _FlutterLiveKitRoomHandle(room, callbacks);
    await handle.connect(connection, publishMicrophone: publishMicrophone);
    return handle;
  }
}

class _FlutterLiveKitRoomHandle implements LiveKitRoomHandle {
  _FlutterLiveKitRoomHandle(this._room, this._callbacks);

  final lk.Room _room;
  final LiveKitRoomCallbacks _callbacks;
  lk.EventsListener<lk.RoomEvent>? _listener;
  lk.VideoTrack? _videoTrack;
  bool _microphoneEnabled = false;
  bool _remoteAudioEnabled = false;
  bool _recordingActive = false;
  bool _disposed = false;

  static const _voiceGatewayIdentity = 'edge-voice-gateway';
  static const _robotAudioTrackName = 'reachy_robot_audio';

  Future<void> connect(
    LiveKitConnectionInfo connection, {
    required bool publishMicrophone,
  }) async {
    _listener = _room.createListener()
      ..on<lk.RoomConnectedEvent>((_) {
        _callbacks.onConnected?.call();
        _updateVideoTrack();
      })
      ..on<lk.RoomDisconnectedEvent>((event) {
        _callbacks.onDisconnected?.call(event.reason?.toString() ?? '');
      })
      ..on<lk.RoomReconnectingEvent>((_) {
        _callbacks.onReconnecting?.call();
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        _callbacks.onReconnected?.call();
        _updateVideoTrack();
      })
      ..on<lk.ParticipantConnectedEvent>((_) {
        _updateVideoTrack();
        unawaited(_enforceRemoteAudioPolicy());
      })
      ..on<lk.ParticipantDisconnectedEvent>((_) {
        _updateVideoTrack();
      })
      ..on<lk.TrackSubscribedEvent>((_) {
        _updateVideoTrack();
        unawaited(_enforceRemoteAudioPolicy());
      })
      ..on<lk.TrackUnsubscribedEvent>((_) {
        _updateVideoTrack();
        unawaited(_enforceRemoteAudioPolicy());
      })
      ..on<lk.TrackMutedEvent>((_) {
        _updateVideoTrack();
      })
      ..on<lk.TrackUnmutedEvent>((_) {
        _updateVideoTrack();
      })
      ..on<lk.RoomRecordingStatusChanged>((event) {
        _recordingActive = event.activeRecording;
        _callbacks.onRecordingChanged?.call(event.activeRecording);
      });
    _room.addListener(_updateVideoTrack);
    await _room.connect(
      connection.url,
      connection.token,
      connectOptions: const lk.ConnectOptions(autoSubscribe: true),
    );
    if (publishMicrophone) {
      await setMicrophoneEnabled(true);
    }
    _updateVideoTrack();
    await _enforceRemoteAudioPolicy();
  }

  @override
  Widget buildView({required Widget placeholder}) {
    final track = _videoTrack;
    if (track == null || track.muted) return placeholder;
    return lk.VideoTrackRenderer(
      track,
      fit: lk.VideoViewFit.cover,
      renderMode: lk.VideoRenderMode.auto,
    );
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    final participant = _room.localParticipant;
    if (participant == null) {
      throw StateError('LiveKit local participant is not connected');
    }
    await participant.setMicrophoneEnabled(enabled);
    _microphoneEnabled = enabled;
  }

  @override
  Future<bool> waitForMicrophoneTrackReady({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final deadline = DateTime.now().add(timeout);
    do {
      final publication = _room.localParticipant?.getTrackPublicationBySource(
        lk.TrackSource.microphone,
      );
      if (publication != null &&
          publication.sid.isNotEmpty &&
          publication.muted) {
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    } while (DateTime.now().isBefore(deadline) && !_disposed);
    return false;
  }

  @override
  Future<void> setRemoteAudioEnabled(bool enabled) async {
    _remoteAudioEnabled = enabled;
    for (final participant in _room.remoteParticipants.values) {
      for (final publication in participant.audioTrackPublications) {
        if (!_isRobotAudioPublication(participant, publication)) {
          await publication.disable();
        } else if (_remoteAudioEnabled) {
          await publication.enable();
        } else {
          await publication.disable();
        }
      }
    }
  }

  Future<void> _enforceRemoteAudioPolicy() async {
    if (_disposed) return;
    for (final participant in _room.remoteParticipants.values) {
      for (final publication in participant.audioTrackPublications) {
        if (!_isRobotAudioPublication(participant, publication)) {
          await publication.disable();
        } else if (_remoteAudioEnabled) {
          await publication.enable();
        } else {
          await publication.disable();
        }
      }
    }
  }

  bool _isRobotAudioPublication(
    lk.RemoteParticipant participant,
    lk.RemoteTrackPublication<lk.RemoteAudioTrack> publication,
  ) {
    return participant.identity == _voiceGatewayIdentity &&
        publication.name == _robotAudioTrackName &&
        publication.source == lk.TrackSource.microphone;
  }

  @override
  Future<void> disconnect() async {
    if (_disposed) return;
    try {
      if (_microphoneEnabled) {
        await setMicrophoneEnabled(false);
      }
    } catch (_) {
      _microphoneEnabled = false;
    }
    await _room.disconnect();
  }

  @override
  bool get hasVideo => _videoTrack != null && _videoTrack?.muted == false;

  @override
  bool get microphoneEnabled => _microphoneEnabled;

  @override
  bool get recordingActive => _recordingActive;

  @override
  int get remoteParticipants => _room.remoteParticipants.length;

  @override
  String get statsLabel {
    return [
      'participants=$remoteParticipants',
      'video=${hasVideo ? 'yes' : 'no'}',
      'mic=${_microphoneEnabled ? 'on' : 'off'}',
      if (_room.serverVersion != null) 'server=${_room.serverVersion}',
    ].join(' / ');
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _room.removeListener(_updateVideoTrack);
    _listener?.dispose();
    await disconnect();
    _disposed = true;
    await _room.dispose();
  }

  void _updateVideoTrack() {
    final next = _selectRemoteVideoTrack();
    if (!identical(next, _videoTrack)) {
      _videoTrack = next;
      _callbacks.onVideoChanged?.call();
    } else {
      _callbacks.onDetail?.call(statsLabel);
    }
  }

  lk.VideoTrack? _selectRemoteVideoTrack() {
    for (final participant in _room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (track != null && !track.muted) return track;
      }
    }
    return null;
  }
}
