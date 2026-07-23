import 'package:flutter/widgets.dart';

import 'reachy_livekit_runtime.dart';

class FakeLiveKitRuntime implements ReachyLiveKitRuntime {
  FakeLiveKitRuntime({
    this.available = true,
    this.visibleVideo = false,
    this.connectFails = false,
    this.unavailableReason = 'fake livekit unavailable',
  });

  final bool available;
  final bool visibleVideo;
  final bool connectFails;
  final String unavailableReason;
  LiveKitConnectionInfo? lastConnection;
  FakeLiveKitRoomHandle? lastHandle;

  @override
  Future<LiveKitRuntimeCapabilities> probe() async {
    return available
        ? LiveKitRuntimeCapabilities.available('fake livekit ready')
        : LiveKitRuntimeCapabilities.unavailable(unavailableReason);
  }

  @override
  Future<LiveKitRoomHandle> connect(
    LiveKitConnectionInfo connection, {
    required LiveKitRoomCallbacks callbacks,
    bool publishMicrophone = false,
  }) async {
    if (connectFails) {
      throw StateError('fake livekit connect failed');
    }
    lastConnection = connection;
    final handle = FakeLiveKitRoomHandle(
      visibleVideo: visibleVideo,
      microphoneEnabled: publishMicrophone,
    );
    lastHandle = handle;
    callbacks.onConnected?.call();
    if (visibleVideo) callbacks.onVideoChanged?.call();
    return handle;
  }
}

class FakeLiveKitRoomHandle implements LiveKitRoomHandle {
  FakeLiveKitRoomHandle({
    this.visibleVideo = false,
    this.microphoneEnabled = false,
    this.recordingActive = false,
    this.remoteParticipants = 1,
  });

  bool visibleVideo;
  @override
  bool microphoneEnabled;
  @override
  bool recordingActive;
  @override
  int remoteParticipants;
  bool disconnected = false;
  bool remoteAudioEnabled = false;
  final List<String> audioOperations = <String>[];

  @override
  Widget buildView({required Widget placeholder}) {
    return visibleVideo
        ? const ColoredBox(color: Color(0xff00ff00))
        : placeholder;
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    audioOperations.add('microphone:${enabled ? 'on' : 'off'}');
    microphoneEnabled = enabled;
  }

  @override
  Future<bool> waitForMicrophoneTrackReady({
    Duration timeout = const Duration(seconds: 5),
  }) async => true;

  @override
  Future<void> setRemoteAudioEnabled(bool enabled) async {
    audioOperations.add('remote:${enabled ? 'on' : 'off'}');
    remoteAudioEnabled = enabled;
  }

  @override
  Future<void> disconnect() async {
    disconnected = true;
    microphoneEnabled = false;
  }

  @override
  bool get hasVideo => visibleVideo;

  @override
  String get statsLabel {
    return 'participants=$remoteParticipants / video=${visibleVideo ? 'yes' : 'no'} / mic=${microphoneEnabled ? 'on' : 'off'}';
  }

  @override
  Future<void> dispose() async {}
}
