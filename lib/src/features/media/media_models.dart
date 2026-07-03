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

class DaemonWebRtcSessionState {
  const DaemonWebRtcSessionState({
    required this.status,
    required this.detail,
    required this.signalUrl,
    required this.stats,
    required this.capabilities,
    required this.audio,
    this.surface,
  });

  factory DaemonWebRtcSessionState.initial() {
    return DaemonWebRtcSessionState(
      status: DaemonWebRtcSessionStatus.idle,
      detail: '',
      signalUrl: '',
      stats: '',
      capabilities: WebRtcRuntimeCapabilities.unknown(),
      audio: WebRtcAudioState.initial(),
    );
  }

  final DaemonWebRtcSessionStatus status;
  final String detail;
  final String signalUrl;
  final String stats;
  final WebRtcRuntimeCapabilities capabilities;
  final WebRtcAudioState audio;
  final WebRtcVideoSurfaceHandle? surface;

  bool get running => status.running;

  DaemonWebRtcSessionState copyWith({
    DaemonWebRtcSessionStatus? status,
    String? detail,
    String? signalUrl,
    String? stats,
    WebRtcRuntimeCapabilities? capabilities,
    WebRtcAudioState? audio,
    WebRtcVideoSurfaceHandle? surface,
    bool clearSurface = false,
  }) {
    return DaemonWebRtcSessionState(
      status: status ?? this.status,
      detail: detail ?? this.detail,
      signalUrl: signalUrl ?? this.signalUrl,
      stats: stats ?? this.stats,
      capabilities: capabilities ?? this.capabilities,
      audio: audio ?? this.audio,
      surface: clearSurface ? null : surface ?? this.surface,
    );
  }
}

class AudioMixerSummary {
  const AudioMixerSummary({
    required this.available,
    required this.running,
    required this.bluetoothRunning,
    required this.bluetoothFailed,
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
  final bool bluetoothFailed;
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
    required this.raw,
  });

  final bool available;
  final bool? released;
  final String state;
  final String detail;
  final Object? raw;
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
}

class MediaLibraryStatus {
  const MediaLibraryStatus({
    required this.ready,
    required this.rootPath,
    required this.detail,
    required this.errors,
    required this.raw,
  });

  final bool ready;
  final String rootPath;
  final String detail;
  final List<String> errors;
  final Object? raw;
}

class MediaLibraryItem {
  const MediaLibraryItem({
    required this.id,
    required this.name,
    required this.category,
    required this.relativePath,
    required this.sizeLabel,
    required this.modifiedLabel,
    required this.mediaType,
    required this.raw,
  });

  final String id;
  final String name;
  final String category;
  final String relativePath;
  final String sizeLabel;
  final String modifiedLabel;
  final String mediaType;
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
    raw: payload,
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
  final root =
      _record(record?['mediaRoot']) ??
      _record(record?['root']) ??
      _record(record?['media_root']);
  final errors = _stringList(record?['errors']);
  final ready =
      result?.ok == true &&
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
      ? _readString(root, const ['message', 'detail']) ?? rootPath
      : result.error ?? 'unavailable';
  return MediaLibraryStatus(
    ready: ready,
    rootPath: rootPath,
    detail: detail,
    errors: errors,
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
  return [
    for (final entry in items ?? const [])
      if (_record(entry) != null)
        _mediaLibraryItemFromRecord(_record(entry)!, items!.indexOf(entry)),
  ];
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
  final sources = _list(mixer?['sources']) ?? const [];
  final bluetooth =
      _record(mixer?['bluetooth']) ?? _firstSourceByKind(sources, 'bluetooth');
  final webrtc = _list(mixer?['webrtc']) ?? const [];
  final lastError = _readString(mixer, const ['lastError', 'error']);
  final lastFailedSource = _readString(mixer, const ['lastFailedSource']);
  final lastErrorCode = _readString(mixer, const ['lastErrorCode']);
  final errors = [
    if (lastError != null && lastError.isNotEmpty) lastError,
    if (lastErrorCode != null && lastErrorCode.isNotEmpty) lastErrorCode,
    ..._stringList(mixer?['errors']),
    ..._stringList(record?['errors']),
  ];
  final bluetoothActive = _readBool(bluetooth, const ['active']) ?? false;
  final bluetoothRunning = bluetoothActive;
  final bluetoothFailed =
      errors.isNotEmpty &&
      !bluetoothActive &&
      (lastFailedSource == null || lastFailedSource == 'bluetooth');
  final running =
      _readBool(mixer, const ['running', 'active']) ?? sources.isNotEmpty;
  final available =
      _readBool(mixer, const ['available']) ??
      _readBool(record, const ['available']) ??
      false;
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
      _readInt(bluetooth, const ['queueUnderrunCount']) ??
      _readInt(mixer, const ['queueUnderrunCount']) ??
      _readInt(bluetoothEvents, const ['queue_underrun']) ??
      _readInt(mixerEvents, const ['queue_underrun']) ??
      0;
  final queueOverrunCount =
      _readInt(bluetooth, const ['queueOverrunCount']) ??
      _readInt(mixer, const ['queueOverrunCount']) ??
      _readInt(bluetoothEvents, const ['queue_overrun']) ??
      _readInt(mixerEvents, const ['queue_overrun']) ??
      0;
  final daemonStutterRisk =
      _readBool(bluetooth, const ['stutterRisk']) == true ||
      _readBool(mixer, const ['stutterRisk']) == true;
  final inferredStutterRisk =
      maxBufferGapMs >= 80 ||
      lastBufferGapMs >= 80 ||
      bufferGapCount > 0 ||
      queueOverrunCount > 0 ||
      queueUnderrunCount >= 20;
  final stutterRisk = daemonStutterRisk == true || inferredStutterRisk;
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
    if (maxBufferGapMs >= 80) stutterReasons.add('max gap ${maxBufferGapMs}ms');
    if (lastBufferGapMs >= 80)
      stutterReasons.add('last gap ${lastBufferGapMs}ms');
    if (queueOverrunCount > 0) stutterReasons.add('overrun $queueOverrunCount');
    if (queueUnderrunCount >= 20) {
      stutterReasons.add('underrun $queueUnderrunCount');
    }
  }
  return AudioMixerSummary(
    available: available,
    running: running,
    bluetoothRunning: bluetoothRunning,
    bluetoothFailed: bluetoothFailed,
    bluetoothSource:
        _readString(_record(bluetooth?['metadata']), const [
          'address',
          'device',
        ]) ??
        _readString(bluetooth, const ['label', 'source', 'address']) ??
        '--',
    speakerSink:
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
    stutterRisk: stutterRisk,
    stutterLevel: stutterLevel,
    stutterReasons: stutterReasons,
    activeSources: _readInt(mixer, const ['activeSources']) ?? sources.length,
    overloaded: _readBool(mixer, const ['overloaded']) ?? false,
    pttActive: _readBool(ptt, const ['active']) ?? false,
    detail:
        lastError ??
        ((_readBool(mixer, const ['overloaded']) ?? false)
            ? 'overloaded'
            : null) ??
        (ducking
            ? 'ducking'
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
  return MediaLibraryItem(
    id: id,
    name: _readString(record, const ['name', 'filename']) ?? relativePath,
    category: _readString(record, const ['category']) ?? '--',
    relativePath: relativePath,
    sizeLabel: _formatBytes(_readNum(record, const ['size', 'bytes'])),
    modifiedLabel:
        _readString(record, const ['modified', 'modifiedAt', 'mtime']) ?? '--',
    mediaType:
        _readString(record, const ['mediaType', 'mimeType', 'type']) ?? '--',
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

String _compact(Object? value) {
  if (value == null) return '--';
  final text = value.toString();
  return text.length <= 120 ? text : '${text.substring(0, 117)}...';
}

String _formatBytes(num? value) {
  if (value == null || value <= 0) return '--';
  final units = ['B', 'KB', 'MB', 'GB'];
  var size = value.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit += 1;
  }
  return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}
