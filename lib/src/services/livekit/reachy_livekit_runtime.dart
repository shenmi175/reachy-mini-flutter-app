import 'package:flutter/widgets.dart';

enum LiveKitRuntimeStatus { unknown, checking, available, unavailable }

class LiveKitRuntimeCapabilities {
  const LiveKitRuntimeCapabilities({
    required this.status,
    required this.detail,
    this.checkedAt,
  });

  factory LiveKitRuntimeCapabilities.unknown() {
    return const LiveKitRuntimeCapabilities(
      status: LiveKitRuntimeStatus.unknown,
      detail: '',
    );
  }

  factory LiveKitRuntimeCapabilities.checking(String detail) {
    return LiveKitRuntimeCapabilities(
      status: LiveKitRuntimeStatus.checking,
      detail: detail,
      checkedAt: DateTime.now(),
    );
  }

  factory LiveKitRuntimeCapabilities.available(String detail) {
    return LiveKitRuntimeCapabilities(
      status: LiveKitRuntimeStatus.available,
      detail: detail,
      checkedAt: DateTime.now(),
    );
  }

  factory LiveKitRuntimeCapabilities.unavailable(String detail) {
    return LiveKitRuntimeCapabilities(
      status: LiveKitRuntimeStatus.unavailable,
      detail: detail,
      checkedAt: DateTime.now(),
    );
  }

  final LiveKitRuntimeStatus status;
  final String detail;
  final DateTime? checkedAt;

  bool get available => status == LiveKitRuntimeStatus.available;
}

class LiveKitConnectionInfo {
  const LiveKitConnectionInfo({
    required this.url,
    required this.token,
    required this.room,
    required this.identity,
  });

  final String url;
  final String token;
  final String room;
  final String identity;
}

class LiveKitRoomCallbacks {
  const LiveKitRoomCallbacks({
    this.onConnected,
    this.onDisconnected,
    this.onReconnecting,
    this.onReconnected,
    this.onVideoChanged,
    this.onRecordingChanged,
    this.onDetail,
    this.onError,
  });

  final void Function()? onConnected;
  final void Function(String detail)? onDisconnected;
  final void Function()? onReconnecting;
  final void Function()? onReconnected;
  final void Function()? onVideoChanged;
  final void Function(bool active)? onRecordingChanged;
  final void Function(String detail)? onDetail;
  final void Function(String error)? onError;
}

abstract interface class LiveKitRoomHandle {
  Widget buildView({required Widget placeholder});

  Future<void> setMicrophoneEnabled(bool enabled);

  /// Waits until LiveKit has published the local microphone track and the
  /// server-visible publication is muted.  Preparing capture is asynchronous
  /// on Windows, so setMicrophoneEnabled(false) alone is not a readiness
  /// barrier for the Edge voice gateway.
  Future<bool> waitForMicrophoneTrackReady({
    Duration timeout = const Duration(seconds: 5),
  });

  Future<void> setRemoteAudioEnabled(bool enabled);

  Future<void> disconnect();

  bool get hasVideo;

  bool get microphoneEnabled;

  bool get recordingActive;

  int get remoteParticipants;

  String get statsLabel;

  Future<void> dispose();
}

abstract interface class ReachyLiveKitRuntime {
  Future<LiveKitRuntimeCapabilities> probe();

  Future<LiveKitRoomHandle> connect(
    LiveKitConnectionInfo connection, {
    required LiveKitRoomCallbacks callbacks,
    bool publishMicrophone,
  });
}
