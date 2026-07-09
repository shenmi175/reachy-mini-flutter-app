import 'dart:convert';

import '../../core/result/api_result.dart';
import '../../services/monitoring/monitoring_snapshot.dart';
import '../../services/webrtc/reachy_webrtc_runtime.dart';

enum MediaTab { camera, library, audio, bluetooth }

enum DaemonWebRtcSessionStatus {
  idle,
  connecting,
  signalling,
  session,
  live,
  closed,
  error,
  deferred;

  bool get running {
    return switch (this) {
      DaemonWebRtcSessionStatus.connecting ||
      DaemonWebRtcSessionStatus.signalling ||
      DaemonWebRtcSessionStatus.session ||
      DaemonWebRtcSessionStatus.live => true,
      _ => false,
    };
  }
}

typedef DaemonWebRtcStatus = DaemonWebRtcSessionStatus;

const Object _unchanged = Object();

class DaemonWebRtcSessionState {
  const DaemonWebRtcSessionState({
    required this.status,
    required this.detail,
    required this.signalUrl,
    required this.stats,
    required this.videoFps,
    required this.capabilities,
    required this.audio,
    this.frameUrl = '',
    this.frameFresh = false,
    this.lastFrameAgeMs,
    this.frameCount = 0,
    this.surface,
  });

  factory DaemonWebRtcSessionState.initial() {
    return DaemonWebRtcSessionState(
      status: DaemonWebRtcSessionStatus.idle,
      detail: '',
      signalUrl: '',
      stats: '',
      videoFps: null,
      capabilities: WebRtcRuntimeCapabilities.unknown(),
      audio: WebRtcAudioState.initial(),
    );
  }

  final DaemonWebRtcSessionStatus status;
  final String detail;
  final String signalUrl;
  final String stats;
  final int? videoFps;
  final WebRtcRuntimeCapabilities capabilities;
  final WebRtcAudioState audio;
  final String frameUrl;
  final bool frameFresh;
  final int? lastFrameAgeMs;
  final int frameCount;
  final WebRtcVideoSurfaceHandle? surface;

  bool get running => status.running;

  DaemonWebRtcSessionState copyWith({
    DaemonWebRtcSessionStatus? status,
    String? detail,
    String? signalUrl,
    String? stats,
    Object? videoFps = _unchanged,
    WebRtcRuntimeCapabilities? capabilities,
    WebRtcAudioState? audio,
    String? frameUrl,
    bool? frameFresh,
    Object? lastFrameAgeMs = _unchanged,
    int? frameCount,
    WebRtcVideoSurfaceHandle? surface,
    bool clearSurface = false,
  }) {
    return DaemonWebRtcSessionState(
      status: status ?? this.status,
      detail: detail ?? this.detail,
      signalUrl: signalUrl ?? this.signalUrl,
      stats: stats ?? this.stats,
      videoFps: videoFps == _unchanged ? this.videoFps : videoFps as int?,
      capabilities: capabilities ?? this.capabilities,
      audio: audio ?? this.audio,
      frameUrl: frameUrl ?? this.frameUrl,
      frameFresh: frameFresh ?? this.frameFresh,
      lastFrameAgeMs: lastFrameAgeMs == _unchanged
          ? this.lastFrameAgeMs
          : lastFrameAgeMs as int?,
      frameCount: frameCount ?? this.frameCount,
      surface: clearSurface ? null : surface ?? this.surface,
    );
  }
}

class AudioMixerSummary {
  const AudioMixerSummary({
    required this.available,
    required this.running,
    required this.bluetoothRunning,
    required this.bluetoothWaitingForAudio,
    required this.bluetoothRecovering,
    required this.audiblePathReady,
    required this.bluetoothFailed,
    required this.bluetoothPcmActive,
    required this.machineInputReady,
    required this.workerDependenciesReady,
    required this.workerBlockedReason,
    required this.bluetoothSource,
    required this.speakerSink,
    required this.ducking,
    required this.latencyMs,
    required this.queueLevel,
    required this.droppedBuffers,
    required this.bufferGapCount,
    required this.lastBufferGapMs,
    required this.maxBufferGapMs,
    required this.queueUnderrunCount,
    required this.queueOverrunCount,
    required this.recoveryCount,
    required this.lastRecoveryReason,
    required this.lastBufferAgeMs,
    required this.stutterRisk,
    required this.stutterLevel,
    required this.stutterReasons,
    required this.activeSources,
    required this.overloaded,
    required this.pttActive,
    required this.detail,
    required this.errors,
    required this.raw,
  });

  final bool available;
  final bool running;
  final bool bluetoothRunning;
  final bool bluetoothWaitingForAudio;
  final bool bluetoothRecovering;
  final bool audiblePathReady;
  final bool bluetoothFailed;
  final bool bluetoothPcmActive;
  final bool machineInputReady;
  final bool workerDependenciesReady;
  final String workerBlockedReason;
  final String bluetoothSource;
  final String speakerSink;
  final bool ducking;
  final int latencyMs;
  final int queueLevel;
  final int droppedBuffers;
  final int bufferGapCount;
  final int lastBufferGapMs;
  final int maxBufferGapMs;
  final int queueUnderrunCount;
  final int queueOverrunCount;
  final int recoveryCount;
  final String lastRecoveryReason;
  final int? lastBufferAgeMs;
  final bool stutterRisk;
  final String stutterLevel;
  final List<String> stutterReasons;
  final int activeSources;
  final bool overloaded;
  final bool pttActive;
  final String detail;
  final List<String> errors;
  final Object? raw;
}

class DaemonWebRtcSignalMessage {
  const DaemonWebRtcSignalMessage(this.payload);

  factory DaemonWebRtcSignalMessage.parse(String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const FormatException('WebRTC signal payload is not an object');
    }
    return DaemonWebRtcSignalMessage(Map<String, Object?>.from(decoded));
  }

  final Map<String, Object?> payload;

  String get type => payload['type']?.toString() ?? '';

  List<Object?> get producers {
    final value = payload['producers'];
    return value is List ? List<Object?>.from(value) : const [];
  }

  String? get sessionId => _string(payload['sessionId']);

  String? get offer => _sdpString(payload['offer']);

  Map<String, Object?>? get sdp => _record(payload['sdp']);

  Map<String, Object?>? get ice => _record(payload['ice']);

  String? get details => _string(payload['details']);

  String? get sdpType => _string(sdp?['type']);

  String? get sdpText => _sdpString(sdp?['sdp']);
}

String readDaemonProducerId(Object? value) {
  final producer = _record(value);
  if (producer == null) return '';
  return _string(producer['id']) ??
      _string(producer['peerId']) ??
      _string(producer['producerId']) ??
      '';
}

class DaemonMediaStatus {
  const DaemonMediaStatus({
    required this.available,
    required this.released,
    required this.state,
    required this.detail,
    required this.cameraRuntime,
    required this.bluetoothAudioRuntime,
    required this.raw,
  });

  final bool available;
  final bool? released;
  final String state;
  final String detail;
  final MediaRuntimeGateSummary cameraRuntime;
  final MediaRuntimeGateSummary bluetoothAudioRuntime;
  final Object? raw;
}

class MediaRuntimeGateSummary {
  const MediaRuntimeGateSummary({
    required this.known,
    required this.enabled,
    required this.running,
    required this.lastReason,
    required this.changedAt,
    required this.raw,
  });

  factory MediaRuntimeGateSummary.unknown() {
    return const MediaRuntimeGateSummary(
      known: false,
      enabled: false,
      running: false,
      lastReason: '',
      changedAt: '',
      raw: null,
    );
  }

  final bool known;
  final bool enabled;
  final bool running;
  final String lastReason;
  final String changedAt;
  final Object? raw;

  String get detail {
    final parts = <String>[
      running
          ? 'running'
          : enabled
          ? 'enabled'
          : known
          ? 'disabled'
          : 'runtime unknown',
      if (lastReason.isNotEmpty) lastReason,
      if (changedAt.isNotEmpty) changedAt,
    ];
    return parts.join(' / ');
  }
}

class CameraSourceSummary {
  const CameraSourceSummary({
    required this.id,
    required this.name,
    required this.kind,
    required this.status,
    required this.detail,
    required this.raw,
  });

  final String id;
  final String name;
  final String kind;
  final String status;
  final String detail;
  final Object? raw;

  bool get ready {
    final normalized = status.trim().toLowerCase();
    if (normalized == 'ready' || normalized == 'live' || normalized == 'ok') {
      return true;
    }
    final record = _record(raw);
    return _readBool(record, const ['ready', 'available']) == true;
  }

  String get diagnosticCode {
    final record = _record(raw);
    final direct = _readString(record, const ['errorCode', 'code']);
    if (direct != null && direct.isNotEmpty) return direct;
    final errors = _list(record?['errors']);
    for (final error in errors ?? const []) {
      final item = _record(error);
      final code = _readString(item, const ['code']);
      if (code != null && code.isNotEmpty) return code;
    }
    return detail;
  }
}

class MediaLibraryStatus {
  const MediaLibraryStatus({
    required this.ready,
    required this.rootPath,
    required this.detail,
    required this.errors,
    required this.errorCode,
    required this.raw,
  });

  final bool ready;
  final String rootPath;
  final String detail;
  final List<String> errors;
  final String errorCode;
  final Object? raw;
}

class MediaLibraryItem {
  const MediaLibraryItem({
    required this.id,
    required this.name,
    required this.category,
    required this.relativePath,
    required this.sizeBytes,
    required this.sizeLabel,
    required this.modifiedLabel,
    required this.mediaType,
    required this.archived,
    required this.thumbnailUrl,
    required this.raw,
  });

  final String id;
  final String name;
  final String category;
  final String relativePath;
  final int sizeBytes;
  final String sizeLabel;
  final String modifiedLabel;
  final String mediaType;
  final bool archived;
  final String thumbnailUrl;
  final Object? raw;

  bool get isVideo {
    final type = mediaType.toLowerCase();
    final path = relativePath.toLowerCase();
    return type.startsWith('video/') ||
        path.endsWith('.mp4') ||
        path.endsWith('.mov') ||
        path.endsWith('.mkv') ||
        path.endsWith('.webm');
  }

  bool get isRecording {
    final normalizedCategory = category.toLowerCase();
    final path = relativePath.toLowerCase();
    return normalizedCategory.contains('record') ||
        path.contains('/recordings/') ||
        path.startsWith('recordings/');
  }

  bool get isEmptyRecording => isRecording && isVideo && sizeBytes <= 4096;

  bool get canArchive => !archived && !isEmptyRecording;
}

class MediaRecordingSummary {
  const MediaRecordingSummary({
    required this.running,
    required this.path,
    required this.durationMs,
    required this.sizeBytes,
    required this.mediaType,
    required this.videoCodec,
    required this.audioCodec,
    required this.hasAudio,
    required this.audioRequired,
    required this.audioReady,
    required this.audioEncoder,
    required this.blockedReason,
    required this.detail,
    required this.raw,
  });

  final bool running;
  final String path;
  final int durationMs;
  final int sizeBytes;
  final String mediaType;
  final String videoCodec;
  final String audioCodec;
  final bool hasAudio;
  final bool audioRequired;
  final bool audioReady;
  final String audioEncoder;
  final String blockedReason;
  final String detail;
  final Object? raw;
}

class MediaStreamQualitySummary {
  const MediaStreamQualitySummary({
    required this.available,
    required this.metricsComplete,
    required this.width,
    required this.height,
    required this.fps,
    required this.codec,
    required this.bitrateKbps,
    required this.packetLossPercent,
    required this.droppedFrames,
    required this.qualityScore,
    required this.qualityLabel,
    required this.detail,
    required this.errors,
    required this.raw,
  });

  final bool available;
  final bool metricsComplete;
  final int? width;
  final int? height;
  final int? fps;
  final String codec;
  final num? bitrateKbps;
  final num? packetLossPercent;
  final int? droppedFrames;
  final num? qualityScore;
  final String qualityLabel;
  final String detail;
  final List<String> errors;
  final Object? raw;
}

class AudioRouteSummary {
  const AudioRouteSummary({
    required this.id,
    required this.name,
    required this.kind,
    required this.isDefault,
    required this.isReachySpeaker,
    required this.volume,
    required this.detail,
    required this.raw,
  });

  final String id;
  final String name;
  final String kind;
  final bool isDefault;
  final bool isReachySpeaker;
  final num? volume;
  final String detail;
  final Object? raw;
}

class BluetoothDeviceSummary {
  const BluetoothDeviceSummary({
    required this.address,
    required this.name,
    required this.connected,
    required this.paired,
    required this.trusted,
    required this.detail,
    required this.raw,
  });

  final String address;
  final String name;
  final bool connected;
  final bool paired;
  final bool trusted;
  final String detail;
  final Object? raw;
}

class BluetoothStatusSummary {
  const BluetoothStatusSummary({
    required this.available,
    required this.powered,
    required this.pairing,
    required this.pairingSecondsRemaining,
    required this.pairingRequest,
    required this.connectedDevices,
    required this.knownDevices,
    required this.compatibility,
    required this.errors,
    required this.raw,
  });

  final bool available;
  final bool powered;
  final bool pairing;
  final int? pairingSecondsRemaining;
  final String pairingRequest;
  final List<BluetoothDeviceSummary> connectedDevices;
  final List<BluetoothDeviceSummary> knownDevices;
  final String compatibility;
  final List<String> errors;
  final Object? raw;
}

DaemonMediaStatus normalizeMediaSnapshot(Object? value) {
  final payload = unwrapEnvelope(value);
  final record = _record(payload);
  final runtime = normalizeMediaRuntime(payload);
  final released = _readBool(record, const ['released', 'isReleased']);
  final ready =
      _readBool(record, const ['ready', 'available', 'videoReady']) ??
      released == false;
  final state =
      _readString(record, const ['state', 'status', 'mode']) ??
      (ready
          ? 'ready'
          : released == true
          ? 'released'
          : 'unknown');
  final detail =
      _readString(record, const ['message', 'detail', 'error']) ??
      _compact(payload);
  return DaemonMediaStatus(
    available: ready,
    released: released,
    state: state,
    detail: detail,
    cameraRuntime: runtime.camera,
    bluetoothAudioRuntime: runtime.bluetoothAudio,
    raw: payload,
  );
}

class MediaRuntimeSummary {
  const MediaRuntimeSummary({
    required this.camera,
    required this.bluetoothAudio,
    required this.raw,
  });

  final MediaRuntimeGateSummary camera;
  final MediaRuntimeGateSummary bluetoothAudio;
  final Object? raw;
}

MediaRuntimeSummary normalizeMediaRuntime(Object? value) {
  final payload = unwrapEnvelope(value);
  final record = _record(payload);
  final runtime = _record(record?['runtime']) ?? record;
  final camera =
      _record(runtime?['camera']) ??
      _record(runtime?['cameraRuntime']) ??
      _record(record?['cameraRuntime']);
  final bluetoothAudio =
      _record(runtime?['bluetoothAudio']) ??
      _record(runtime?['bluetooth_audio']) ??
      _record(runtime?['bluetooth']) ??
      _record(record?['bluetoothAudioRuntime']);
  return MediaRuntimeSummary(
    camera: _runtimeGate(camera),
    bluetoothAudio: _runtimeGate(bluetoothAudio),
    raw: runtime,
  );
}

List<CameraSourceSummary> normalizeCameraSources(Object? value) {
  final payload = unwrapEnvelope(value);
  final record = _record(payload);
  final list =
      _list(record?['sources']) ??
      _list(record?['cameras']) ??
      _list(record?['items']) ??
      _list(payload);
  if (list == null && record != null && record.isNotEmpty) {
    return [_cameraSourceFromRecord(record, 0)];
  }
  return [
    for (final entry in list ?? const [])
      if (_record(entry) != null)
        _cameraSourceFromRecord(_record(entry)!, list!.indexOf(entry)),
  ];
}

MediaLibraryStatus normalizeMediaLibraryStatus(ApiResult<Object?>? result) {
  final payload = unwrapEnvelope(result?.data);
  final record = _record(payload);
  final envelopeError = _envelopeError(result?.data);
  final root =
      _record(record?['mediaRoot']) ??
      _record(record?['root']) ??
      _record(record?['media_root']);
  final errors = [
    ..._errorMessages(record?['errors']),
    if (envelopeError.message.isNotEmpty) envelopeError.message,
  ];
  final ready =
      result?.ok == true &&
      envelopeError.code.isEmpty &&
      (errors.isEmpty) &&
      (_readBool(record, const ['ok', 'ready', 'available']) ??
          _readBool(root, const ['exists', 'writable']) ??
          true);
  final rootPath =
      _readString(root, const ['path', 'mediaRoot', 'root']) ??
      _readString(record, const ['mediaRoot', 'path', 'root']) ??
      '--';
  final detail = result == null
      ? '--'
      : result.ok
      ? errors.isNotEmpty
            ? errors.first
            : _readString(root, const ['message', 'detail']) ?? rootPath
      : result.error ?? 'unavailable';
  return MediaLibraryStatus(
    ready: ready,
    rootPath: rootPath,
    detail: detail,
    errors: errors,
    errorCode: envelopeError.code,
    raw: payload,
  );
}

List<MediaLibraryItem> normalizeMediaLibraryItems(ApiResult<Object?>? result) {
  final payload = unwrapEnvelope(result?.data);
  final record = _record(payload);
  final items =
      _list(record?['items']) ??
      _list(record?['files']) ??
      _list(record?['data']) ??
      _list(payload);
  final normalized = <MediaLibraryItem>[];
  final sourceItems = items ?? const [];
  for (var index = 0; index < sourceItems.length; index += 1) {
    final record = _record(sourceItems[index]);
    if (record == null) continue;
    final item = _mediaLibraryItemFromRecord(record, index);
    if (item.isEmptyRecording) continue;
    normalized.add(item);
  }
  return normalized;
}

MediaRecordingSummary normalizeRecordingStatus(ApiResult<Object?>? result) {
  final payload = unwrapEnvelope(result?.data);
  final record = _record(payload);
  final envelopeError = _envelopeError(result?.data);
  final running =
      result?.ok == true &&
      envelopeError.code.isEmpty &&
      (_readBool(record, const ['running', 'active']) ?? false);
  final path = _readString(record, const ['path', 'outputPath']) ?? '--';
  final sizeBytes = _readInt(record, const ['sizeBytes', 'bytes']) ?? 0;
  final videoCodec = _readString(record, const ['videoCodec']) ?? '--';
  final audioCodec = _readString(record, const ['audioCodec']) ?? '--';
  final audioRequired =
      _readBool(record, const ['audioRequired', 'requiresAudio']) ?? false;
  final audioReady = _readBool(record, const ['audioReady']) ?? false;
  final audioEncoder = _readString(record, const ['audioEncoder']) ?? '--';
  final blockedReason =
      _readString(record, const ['blockedReason', 'recordingBlockedReason']) ??
      '';
  final detail = envelopeError.message.isNotEmpty
      ? envelopeError.message
      : running
      ? 'recording'
      : _readString(record, const ['error', 'detail']) ??
            (path != '--' && sizeBytes > 0
                ? '$videoCodec/$audioCodec ${_formatBytes(sizeBytes)}'
                : 'idle');
  return MediaRecordingSummary(
    running: running,
    path: path,
    durationMs: _readInt(record, const ['durationMs', 'durationMillis']) ?? 0,
    sizeBytes: sizeBytes,
    mediaType: _readString(record, const ['mediaType']) ?? '--',
    videoCodec: videoCodec,
    audioCodec: audioCodec,
    hasAudio: _readBool(record, const ['hasAudio']) ?? false,
    audioRequired: audioRequired,
    audioReady: audioReady,
    audioEncoder: audioEncoder,
    blockedReason: blockedReason,
    detail: detail,
    raw: payload,
  );
}

MediaStreamQualitySummary normalizeStreamQuality(ApiResult<Object?>? result) {
  final payload = unwrapEnvelope(result?.data);
  final record = _record(payload);
  final envelopeError = _envelopeError(result?.data);
  final errors = [
    ..._errorMessages(record?['errors']),
    if (envelopeError.message.isNotEmpty) envelopeError.message,
    if (_readString(record, const ['staleReason']) != null)
      _readString(record, const ['staleReason'])!,
    if (_readString(record, const ['error']) != null)
      _readString(record, const ['error'])!,
  ];
  final envelopeOk = _readBool(_record(result?.data), const ['ok']);
  final metricsComplete =
      _readBool(record, const ['metricsComplete', 'complete']) ?? false;
  final available =
      result?.ok == true &&
      envelopeOk != false &&
      envelopeError.code.isEmpty &&
      errors.isEmpty &&
      metricsComplete;
  final width = _readInt(record, const ['width']);
  final height = _readInt(record, const ['height']);
  final fps = _readInt(record, const ['fps', 'framesPerSecond']);
  final bitrate = _readNumOrNull(record, const [
    'bitrateKbps',
    'bitrate',
    'bitrateMbps',
  ]);
  final qualityLabel =
      _readString(record, const ['qualityLabel', 'quality']) ?? '--';
  final detail = available
      ? [
          if (width != null && height != null) '${width}x$height',
          if (fps != null) '$fps FPS',
          if (bitrate != null) '${bitrate.toStringAsFixed(1)} Kbps',
        ].join(' / ')
      : errors.isNotEmpty
      ? errors.first
      : result?.error ?? 'quality metrics unavailable';
  return MediaStreamQualitySummary(
    available: available,
    metricsComplete: metricsComplete,
    width: width,
    height: height,
    fps: fps,
    codec: _readString(record, const ['codec']) ?? '--',
    bitrateKbps: bitrate,
    packetLossPercent: _readNumOrNull(record, const [
      'packetLossPercent',
      'packetLoss',
    ]),
    droppedFrames: _readInt(record, const ['droppedFrames']),
    qualityScore: _readNumOrNull(record, const ['qualityScore']),
    qualityLabel: qualityLabel,
    detail: detail.isEmpty ? '--' : detail,
    errors: errors,
    raw: payload,
  );
}

List<AudioRouteSummary> normalizeAudioRoutes(Object? value) {
  final payload = unwrapEnvelope(value);
  final record = _record(payload);
  final routes =
      _list(record?['routes']) ??
      _list(record?['items']) ??
      _list(record?['audioRoutes']) ??
      _list(payload);
  return [
    for (final entry in routes ?? const [])
      if (_record(entry) != null)
        _audioRouteFromRecord(_record(entry)!, routes!.indexOf(entry)),
  ];
}

BluetoothStatusSummary normalizeBluetoothStatus(Object? value) {
  final payload = unwrapEnvelope(value);
  final record = _record(payload);
  final controller = _record(record?['controller']);
  final pairing = _record(record?['pairing']);
  final connected = _devicesFrom(record?['connectedDevices']);
  final known = _dedupeDevices([
    ...connected,
    ..._devicesFrom(record?['devices']),
    ..._devicesFrom(record?['knownDevices']),
  ]);
  final errors = [
    ..._stringList(record?['errors']),
    ..._stringList(_record(record?['backend'])?['errors']),
  ];
  return BluetoothStatusSummary(
    available:
        _readBool(record, const ['available', 'ok']) ??
        _readBool(controller, const ['available']) ??
        false,
    powered:
        _readBool(controller, const ['powered']) ??
        _readBool(record, const ['powered']) ??
        false,
    pairing:
        _readBool(pairing, const ['active', 'enabled']) ??
        _readBool(record, const ['pairing']) ??
        false,
    pairingSecondsRemaining: _readInt(pairing, const [
      'secondsRemaining',
      'seconds_remaining',
      'remaining',
    ]),
    pairingRequest: _pairingRequest(pairing),
    connectedDevices: connected,
    knownDevices: known,
    compatibility:
        _readString(_record(record?['backend']), const ['mode', 'profile']) ??
        _readString(record, const ['compatibility', 'mode']) ??
        '--',
    errors: errors,
    raw: payload,
  );
}

AudioMixerSummary normalizeAudioMixer(Object? value) {
  final payload = unwrapEnvelope(value);
  final record = _record(payload);
  final mixer =
      _record(record?['audioMixer']) ?? _record(record?['mixer']) ?? record;
  final bridge =
      _record(record?['bluetoothBridge']) ??
      _record(mixer?['bluetoothBridge']) ??
      (_readString(record, const ['kind']) == 'webrtc-audio-bridge'
          ? record
          : null);
  final playback = _record(record?['playback']) ?? _record(mixer?['playback']);
  final activePcms = _list(playback?['activePcms']) ?? const [];
  final activePcm = _firstRecord(activePcms);
  final activeStream =
      _record(record?['activeStream']) ?? _record(mixer?['activeStream']);
  final workerDiagnostics =
      _record(bridge?['workerDiagnostics']) ??
      _record(record?['workerDiagnostics']) ??
      _record(mixer?['workerDiagnostics']);
  final bluealsa = _record(bridge?['bluealsa']);
  final sources = _list(mixer?['sources']) ?? const [];
  final bluetooth =
      _record(mixer?['bluetooth']) ?? _firstSourceByKind(sources, 'bluetooth');
  final webrtc = _list(mixer?['webrtc']) ?? const [];
  final lastError =
      _readString(bridge, const ['lastError', 'error']) ??
      _readString(bluealsa, const ['lastError', 'error']) ??
      _readString(mixer, const ['lastError', 'error']);
  final lastFailedSource = _readString(mixer, const ['lastFailedSource']);
  final lastErrorCode =
      _readString(bridge, const ['lastErrorCode', 'errorCode']) ??
      _readString(mixer, const ['lastErrorCode']);
  final rawErrors = [
    if (lastError != null && lastError.isNotEmpty) lastError,
    if (lastErrorCode != null && lastErrorCode.isNotEmpty) lastErrorCode,
    ..._stringList(bridge?['errors']),
    ..._stringList(bluealsa?['errors']),
    ..._stringList(mixer?['errors']),
    ..._stringList(record?['errors']),
  ];
  final bridgeRunning = _readBool(bridge, const ['running', 'active']) ?? false;
  final workerDependenciesReady =
      _readBool(bridge, const ['dependenciesReady']) ??
      _readBool(workerDiagnostics, const ['bluetoothReady', 'webRtcReady']) ??
      true;
  final workerBlockedReason =
      _readString(bridge, const ['blockedReason']) ??
      _readString(record, const ['blockedReason']) ??
      _readString(workerDiagnostics, const ['message', 'detail']) ??
      '';
  final errors = [
    for (final error in rawErrors)
      if (!_bridgeLimitationOnlyError(error, bridgeRunning)) error,
  ];
  final bridgeAudioReady =
      _readBool(bridge, const ['audioReady', 'audiblePathReady']) ?? false;
  final bridgeAudioBuffers =
      _readInt(bridge, const ['audioBuffers', 'buffers', 'bufferCount']) ?? 0;
  final bridgeAudioBytes =
      _readInt(bridge, const ['audioBytes', 'bytes', 'byteCount']) ?? 0;
  final bridgeWaitingForAudio =
      bridgeRunning &&
      !bridgeAudioReady &&
      bridgeAudioBuffers <= 0 &&
      bridgeAudioBytes <= 0 &&
      errors.isEmpty;
  final bluetoothActive = _readBool(bluetooth, const ['active']) ?? false;
  final bluetoothWaitingForAudio =
      (_readBool(bluetooth, const ['waitingForAudio']) ?? false) ||
      (_readBool(mixer, const ['bluetoothWaitingForAudio']) ?? false) ||
      bridgeWaitingForAudio;
  final bluetoothPcmActive =
      activeStream != null ||
      (_readBool(bridge, const ['bluealsaPcmActive']) ?? false) ||
      (_readBool(playback, const ['streamActive']) ?? false) ||
      activePcms.isNotEmpty;
  final machineInputReady =
      _readBool(bridge, const ['machineInputReady']) ?? bluetoothPcmActive;
  final bluetoothRecovering =
      (_readBool(bluetooth, const ['recovering']) ?? false) ||
      (_readBool(mixer, const ['bluetoothRecovering']) ?? false) ||
      (_readBool(mixer, const ['bluetoothReconnectPending']) ?? false);
  final bluetoothSourceRunning =
      _readBool(bluetooth, const ['running']) ?? false;
  final bluetoothFailed =
      errors.isNotEmpty &&
      !bluetoothActive &&
      !bluetoothWaitingForAudio &&
      !bluetoothRecovering &&
      !bridgeRunning &&
      !bluetoothPcmActive &&
      (lastFailedSource == null || lastFailedSource == 'bluetooth');
  final bluetoothRunning =
      !bluetoothFailed &&
      (bluetoothActive ||
          bluetoothWaitingForAudio ||
          bluetoothRecovering ||
          bluetoothSourceRunning ||
          bridgeRunning);
  final audiblePathReady =
      _readBool(bridge, const ['machinePathReady']) ??
      _readBool(bridge, const ['audiblePathReady', 'audioReady']) ??
      _readBool(mixer, const ['audiblePathReady']) ??
      _readBool(bluetooth, const ['audiblePathReady']) ??
      bluetoothActive;
  final running =
      _readBool(mixer, const ['running', 'active']) ??
      (bridgeRunning || sources.isNotEmpty);
  final available =
      bridge != null ||
      (_readBool(mixer, const ['available']) ??
          _readBool(record, const ['available']) ??
          false);
  final ducking =
      _readBool(mixer, const ['ducking']) ??
      _readBool(bluetooth, const ['ducked']) ??
      false;
  final ptt = _record(mixer?['ptt']);
  final mixerEvents = _record(mixer?['eventCounts']);
  final bluetoothEvents = _record(bluetooth?['eventCounts']);
  final lastBufferGapMs =
      _readInt(bluetooth, const ['lastBufferGapMs']) ??
      _readInt(mixer, const ['lastBufferGapMs']) ??
      0;
  final maxBufferGapMs =
      _readInt(bluetooth, const ['maxBufferGapMs']) ??
      _readInt(mixer, const ['maxBufferGapMs']) ??
      0;
  final bufferGapCount =
      _readInt(bluetooth, const ['bufferGapCount']) ??
      _readInt(mixer, const ['bufferGapCount']) ??
      0;
  final queueUnderrunCount =
      _readInt(bridge, const ['queueUnderrunCount', 'underrunCount']) ??
      _readInt(bluetooth, const ['queueUnderrunCount']) ??
      _readInt(mixer, const ['queueUnderrunCount']) ??
      _readInt(bluetoothEvents, const ['queue_underrun']) ??
      _readInt(mixerEvents, const ['queue_underrun']) ??
      0;
  final queueOverrunCount =
      _readInt(bridge, const ['queueOverrunCount', 'overrunCount']) ??
      _readInt(bluetooth, const ['queueOverrunCount']) ??
      _readInt(mixer, const ['queueOverrunCount']) ??
      _readInt(bluetoothEvents, const ['queue_overrun']) ??
      _readInt(mixerEvents, const ['queue_overrun']) ??
      0;
  final recoveryCount =
      _readInt(bluetooth, const ['recoveryCount']) ??
      _readInt(mixer, const ['bluetoothRecoveryCount']) ??
      0;
  final lastRecoveryReason =
      _readString(bluetooth, const ['lastRecoveryReason']) ??
      _readString(mixer, const ['bluetoothLastRecoveryReason']) ??
      '';
  final lastBufferAgeMs =
      _readInt(bluetooth, const ['lastBufferAgeMs']) ??
      _readInt(mixer, const ['bluetoothLastBufferAgeMs']);
  final daemonStutterRisk =
      _readBool(bluetooth, const ['stutterRisk']) == true ||
      _readBool(mixer, const ['stutterRisk']) == true;
  final daemonStutterRiskKnown =
      _readBool(bluetooth, const ['stutterRisk']) != null ||
      _readBool(mixer, const ['stutterRisk']) != null;
  final inferredStutterRisk =
      lastBufferGapMs >= 120 || bufferGapCount > 0 || queueOverrunCount > 0;
  final stutterRisk =
      daemonStutterRisk || (!daemonStutterRiskKnown && inferredStutterRisk);
  final stutterLevel =
      _readString(bluetooth, const ['stutterLevel']) ??
      _readString(mixer, const ['stutterLevel']) ??
      (stutterRisk
          ? (queueOverrunCount > 0 ||
                    bufferGapCount > 0 ||
                    maxBufferGapMs >= 150
                ? 'bad'
                : 'warn')
          : 'none');
  final stutterReasons = <String>[
    ..._stringList(bluetooth?['stutterReasons']),
    ..._stringList(mixer?['stutterReasons']),
  ];
  if (stutterReasons.isEmpty && stutterRisk) {
    if (maxBufferGapMs >= 250) {
      stutterReasons.add('max gap ${maxBufferGapMs}ms');
    }
    if (lastBufferGapMs >= 120) {
      stutterReasons.add('last gap ${lastBufferGapMs}ms');
    }
    if (queueOverrunCount > 0) {
      stutterReasons.add('overrun $queueOverrunCount');
    }
  }
  return AudioMixerSummary(
    available: available,
    running: running,
    bluetoothRunning: bluetoothRunning,
    bluetoothWaitingForAudio: bluetoothWaitingForAudio,
    bluetoothRecovering: bluetoothRecovering,
    audiblePathReady: audiblePathReady,
    bluetoothFailed: bluetoothFailed,
    bluetoothPcmActive: bluetoothPcmActive,
    machineInputReady: machineInputReady,
    workerDependenciesReady: workerDependenciesReady,
    workerBlockedReason: workerBlockedReason,
    bluetoothSource:
        _readString(bridge, const ['address', 'deviceAddress']) ??
        _readString(bridge, const ['candidateAddress']) ??
        _readString(activeStream, const ['address', 'deviceAddress']) ??
        _readString(activePcm, const ['address', 'deviceAddress']) ??
        _readString(_record(bluetooth?['metadata']), const [
          'address',
          'device',
        ]) ??
        _readString(bluetooth, const ['label', 'source', 'address']) ??
        '--',
    speakerSink:
        _readString(bridge, const ['speakerSink', 'sink']) ??
        _readString(mixer, const ['speakerSink', 'sink']) ??
        _readString(record, const ['speakerSink', 'sink']) ??
        '--',
    latencyMs: _readInt(mixer, const ['latencyMs']) ?? 0,
    queueLevel: _readInt(mixer, const ['queueLevel']) ?? 0,
    droppedBuffers: _readInt(mixer, const ['droppedBuffers']) ?? 0,
    bufferGapCount: bufferGapCount,
    lastBufferGapMs: lastBufferGapMs,
    maxBufferGapMs: maxBufferGapMs,
    queueUnderrunCount: queueUnderrunCount,
    queueOverrunCount: queueOverrunCount,
    recoveryCount: recoveryCount,
    lastRecoveryReason: lastRecoveryReason,
    lastBufferAgeMs: lastBufferAgeMs,
    stutterRisk: stutterRisk,
    stutterLevel: stutterLevel,
    stutterReasons: stutterReasons,
    activeSources:
        _readInt(mixer, const ['activeSources']) ??
        (bridgeRunning ? 1 : sources.length),
    overloaded: _readBool(mixer, const ['overloaded']) ?? false,
    pttActive: _readBool(ptt, const ['active']) ?? false,
    detail:
        (bluetoothWaitingForAudio ? 'waiting for bluetooth audio' : null) ??
        (bluetoothRecovering ? 'recovering bluetooth audio' : null) ??
        lastError ??
        (machineInputReady && !bridgeRunning
            ? 'bluetooth pcm ready'
            : null) ??
        ((_readBool(mixer, const ['overloaded']) ?? false)
            ? 'overloaded'
            : null) ??
        (ducking
            ? 'ducking'
            : bluetoothWaitingForAudio
            ? 'waiting for bluetooth audio'
            : bluetoothRunning
            ? 'bluetooth audio active'
            : webrtc.isNotEmpty
            ? 'webrtc voice source active'
            : available
            ? 'ready'
            : 'unavailable'),
    ducking: ducking,
    errors: errors,
    raw: payload,
  );
}

bool _bridgeLimitationOnlyError(String error, bool bridgeRunning) {
  final normalized = error.toLowerCase();
  if (normalized.contains('unsupported_official_daemon_capability')) {
    return true;
  }
  if (!bridgeRunning && normalized.contains('audio_stream_not_audible')) {
    return true;
  }
  return false;
}

Object? mediaSnapshotValue(MonitoringSnapshot? snapshot, String endpointId) {
  return snapshot?.result(endpointId)?.data;
}

Object? unwrapEnvelope(Object? value) {
  var current = value;
  for (var i = 0; i < 6; i += 1) {
    final record = _record(current);
    if (record == null) return current;
    final next =
        record['payload'] ??
        record['data'] ??
        record['snapshot'] ??
        record['result'];
    if (next == null) return current;
    current = next;
  }
  return current;
}

String formatRaw(Object? value) {
  if (value == null) return '--';
  try {
    return const JsonEncoder.withIndent('  ').convert(value);
  } catch (_) {
    return value.toString();
  }
}

CameraSourceSummary _cameraSourceFromRecord(
  Map<String, Object?> record,
  int i,
) {
  final id = _readString(record, const ['id', 'name', 'device']) ?? 'camera-$i';
  final name = _readString(record, const ['name', 'label']) ?? id;
  final kind = _readString(record, const ['kind', 'type']) ?? '--';
  final status =
      _readString(record, const ['status', 'state']) ??
      (_readBool(record, const ['ready', 'available']) == true
          ? 'ready'
          : 'unknown');
  return CameraSourceSummary(
    id: id,
    name: name,
    kind: kind,
    status: status,
    detail: _readString(record, const ['detail', 'path', 'resolution']) ?? kind,
    raw: record,
  );
}

MediaLibraryItem _mediaLibraryItemFromRecord(
  Map<String, Object?> record,
  int i,
) {
  final id =
      _readString(record, const ['id', 'fileId', 'relativePath', 'path']) ??
      'media-$i';
  final relativePath =
      _readString(record, const ['relativePath', 'path', 'name']) ?? id;
  final sizeBytes =
      _readInt(record, const ['sizeBytes', 'size_bytes', 'size', 'bytes']) ?? 0;
  return MediaLibraryItem(
    id: id,
    name: _readString(record, const ['name', 'filename']) ?? relativePath,
    category: _readString(record, const ['category']) ?? '--',
    relativePath: relativePath,
    sizeBytes: sizeBytes,
    sizeLabel: _formatBytes(sizeBytes),
    modifiedLabel:
        _readString(record, const ['modified', 'modifiedAt', 'mtime']) ?? '--',
    mediaType:
        _readString(record, const ['mediaType', 'mimeType', 'type']) ?? '--',
    archived: _readBool(record, const ['archived', 'isArchived']) ?? false,
    thumbnailUrl:
        _readString(record, const [
          'thumbnailUrl',
          'thumbnail',
          'thumbnailPath',
        ]) ??
        '',
    raw: record,
  );
}

MediaRuntimeGateSummary _runtimeGate(Map<String, Object?>? record) {
  if (record == null) return MediaRuntimeGateSummary.unknown();
  return MediaRuntimeGateSummary(
    known: true,
    enabled: _readBool(record, const ['enabled']) ?? false,
    running: _readBool(record, const ['running', 'active']) ?? false,
    lastReason:
        _readString(record, const ['lastReason', 'reason', 'detail']) ?? '',
    changedAt:
        _readString(record, const ['changedAt', 'updatedAt', 'timestamp']) ??
        '',
    raw: record,
  );
}

AudioRouteSummary _audioRouteFromRecord(Map<String, Object?> record, int i) {
  final id = _readString(record, const ['id', 'name']) ?? 'route-$i';
  final volume = _readNum(record, const ['volume', 'level']);
  return AudioRouteSummary(
    id: id,
    name: _readString(record, const ['name', 'label']) ?? id,
    kind: _readString(record, const ['kind', 'type']) ?? '--',
    isDefault: _readBool(record, const ['default', 'isDefault']) ?? false,
    isReachySpeaker:
        _readBool(record, const ['isReachySpeaker', 'reachySpeaker']) ?? false,
    volume: volume,
    detail: [
      _readString(record, const ['outputPcm', 'pcm']),
      _readString(record, const ['device', 'sink']),
      if (volume != null) 'vol: $volume',
    ].whereType<String>().join(' / '),
    raw: record,
  );
}

List<BluetoothDeviceSummary> _devicesFrom(Object? value) {
  final devices = _list(value);
  return [
    for (final entry in devices ?? const [])
      if (_record(entry) != null) _bluetoothDeviceFromRecord(_record(entry)!),
  ];
}

BluetoothDeviceSummary _bluetoothDeviceFromRecord(Map<String, Object?> record) {
  final address = _readString(record, const ['address', 'mac', 'id']) ?? '--';
  return BluetoothDeviceSummary(
    address: address,
    name: _readString(record, const ['name', 'alias']) ?? address,
    connected: _readBool(record, const ['connected']) ?? false,
    paired: _readBool(record, const ['paired']) ?? false,
    trusted: _readBool(record, const ['trusted']) ?? false,
    detail: _stringList(record['capabilities']).join(' / '),
    raw: record,
  );
}

List<BluetoothDeviceSummary> _dedupeDevices(
  List<BluetoothDeviceSummary> devices,
) {
  final byAddress = <String, BluetoothDeviceSummary>{};
  for (final device in devices) {
    final current = byAddress[device.address];
    byAddress[device.address] = current == null
        ? device
        : BluetoothDeviceSummary(
            address: device.address,
            name: device.name != '--' ? device.name : current.name,
            connected: current.connected || device.connected,
            paired: current.paired || device.paired,
            trusted: current.trusted || device.trusted,
            detail: device.detail.isNotEmpty ? device.detail : current.detail,
            raw: device.raw,
          );
  }
  return byAddress.values.toList(growable: false);
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

({String code, String message}) _envelopeError(Object? value) {
  final record = _record(value);
  final error = _record(record?['error']);
  if (error == null) return (code: '', message: '');
  final code = _string(error['code']) ?? '';
  final message = _string(error['message']) ?? code;
  return (code: code, message: message);
}

String? _string(Object? value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  if (value is num || value is bool) return value.toString();
  return null;
}

String? _sdpString(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  return _string(value);
}

List<Object?>? _list(Object? value) {
  if (value is List) return List<Object?>.from(value);
  return null;
}

Map<String, Object?>? _firstSourceByKind(List<Object?> sources, String kind) {
  for (final source in sources) {
    final record = _record(source);
    if (record == null) continue;
    final value = _readString(record, const ['kind', 'type']);
    if (value == kind) return record;
  }
  return null;
}

Map<String, Object?>? _firstRecord(List<Object?> values) {
  for (final value in values) {
    final record = _record(value);
    if (record != null) return record;
  }
  return null;
}

String? _readString(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num || value is bool) return value.toString();
  }
  return null;
}

bool? _readBool(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is bool) return value;
    if (value is num) return value > 0;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      if ([
        'true',
        'yes',
        'ok',
        'ready',
        'running',
        'active',
        'on',
      ].contains(normalized)) {
        return true;
      }
      if ([
        'false',
        'no',
        'offline',
        'error',
        'released',
        'off',
      ].contains(normalized)) {
        return false;
      }
    }
  }
  return null;
}

int? _readInt(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value);
  }
  return null;
}

num? _readNum(Map<String, Object?> record, List<String> keys) {
  for (final key in keys) {
    final value = record[key];
    if (value is num) return value;
    if (value is String) return num.tryParse(value);
  }
  return null;
}

num? _readNumOrNull(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  return _readNum(record, keys);
}

String _pairingRequest(Map<String, Object?>? pairing) {
  final request =
      _record(pairing?['latestRequest']) ??
      _record(pairing?['latest_request']) ??
      _record(pairing?['request']);
  if (request == null) return '';
  return _readString(request, const ['passkey', 'marker', 'code', 'kind']) ??
      '';
}

List<String> _stringList(Object? value) {
  if (value is List) return value.map((item) => item.toString()).toList();
  if (value is String && value.trim().isNotEmpty) return [value.trim()];
  return const [];
}

List<String> _errorMessages(Object? value) {
  if (value is List) {
    return [
      for (final item in value)
        if (_record(item) != null)
          _readString(_record(item), const ['message', 'code', 'error']) ??
              item.toString()
        else if (item.toString().trim().isNotEmpty)
          item.toString(),
    ];
  }
  return _stringList(value);
}

String _compact(Object? value) {
  if (value == null) return '--';
  final text = value.toString();
  return text.length <= 120 ? text : '${text.substring(0, 117)}...';
}

String _formatBytes(num? value) {
  if (value == null || value < 0) return '--';
  if (value == 0) return '0 B';
  final units = ['B', 'KB', 'MB', 'GB'];
  var size = value.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit += 1;
  }
  return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}
