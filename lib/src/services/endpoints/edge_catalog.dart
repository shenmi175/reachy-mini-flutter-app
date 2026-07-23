import 'endpoint_spec.dart';

abstract final class EdgeEndpoints {
  static const health = '/api/v1/health';
  static const status = '/api/v1/status';
  static const robots = '/api/v1/robots';
  static const robotDiscover = '/api/v1/robots/discover';
  static const robotSelection = '/api/v1/robots/selection';
  static const liveKitRoom = '/api/v1/livekit/rooms';
  static const liveKitToken = '/api/v1/livekit/token';
  static const mediaStatus = '/api/v1/media/status';
  static const mediaRuntime = '/api/v1/media/runtime';
  static const mediaLibraryStatus = '/api/v1/media/library/status';
  static const mediaLibraryFiles = '/api/v1/media/library/files?limit=100';
  static const mediaScreenshot = '/api/v1/media/screenshots';
  static const mediaRecordingsStart = '/api/v1/media/recordings/start';
  static const mediaRecordingsStop = '/api/v1/media/recordings/stop';
  static const mediaRecordingsStatus = '/api/v1/media/recordings/status';
  static const mediaBridgeStart = '/api/v1/media/bridge/start';
  static const mediaBridgeLeaseRenew = '/api/v1/media/bridge/lease/renew';
  static const mediaBridgeStop = '/api/v1/media/bridge/stop';
  static const mediaBridgeStatus = '/api/v1/media/bridge/status';
  static const mediaVoicePttStart = '/api/v1/media/voice/ptt/start';
  static const mediaVoicePttStop = '/api/v1/media/voice/ptt/stop';
  static const mediaDesktopListen = '/api/v1/media/audio/desktop-listen';
  static const mediaVoiceDiagnosticsStart =
      '/api/v1/media/voice/diagnostics/session/start';
  static const mediaVoiceDiagnosticsStop =
      '/api/v1/media/voice/diagnostics/session/stop';
  static const mediaVoiceEchoProbe =
      '/api/v1/media/voice/diagnostics/echo-probe';
  static const bluetoothStart = '/api/v1/media/bluetooth/start';
  static const bluetoothStop = '/api/v1/media/bluetooth/stop';
  static const daemonMediaAcquire = '/api/v1/media/daemon/acquire';
  static const daemonMediaRelease = '/api/v1/media/daemon/release';
  static const audioTestSound = '/api/v1/audio/test-sound';

  static String mediaLibraryArchive(String fileId) {
    return '/api/v1/media/library/files/${Uri.encodeComponent(fileId)}/archive';
  }

  static String mediaLibraryThumbnail(String fileId) {
    return '/api/v1/media/library/files/${Uri.encodeComponent(fileId)}/thumbnail';
  }

  static String mediaLibraryDelete(String fileId) {
    return '/api/v1/media/library/files/${Uri.encodeComponent(fileId)}';
  }

  static String mediaVoiceEchoProbeStatus(String operationId) {
    return '$mediaVoiceEchoProbe/${Uri.encodeComponent(operationId)}';
  }
}

EndpointSpec edgeEndpoint({
  required String id,
  required HttpVerb method,
  required String path,
  required String label,
  required EndpointRisk risk,
  PollKind poll = PollKind.manual,
  bool optional = false,
}) {
  return EndpointSpec(
    id: id,
    source: EndpointSource.edge,
    method: method,
    path: path,
    label: label,
    group: 'Edge',
    risk: risk,
    poll: poll,
    optional: optional,
  );
}
