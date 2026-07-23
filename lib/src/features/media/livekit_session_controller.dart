import 'dart:async';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/endpoints/edge_catalog.dart';
import '../../services/endpoints/endpoint_spec.dart';
import '../../services/http/reachy_http_client.dart';
import '../../services/livekit/reachy_livekit_runtime.dart';
import 'media_models.dart';

class LiveKitSessionController {
  LiveKitSessionController({
    required this.runtime,
    required this.httpClient,
    required this.eventLog,
    required this.onStateChanged,
    this.onOperationNotice,
    this.bridgeHeartbeatInterval = const Duration(seconds: 15),
    this.bridgeHeartbeatFailureLimit = 3,
  });

  final ReachyLiveKitRuntime runtime;
  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  final void Function(LiveKitSessionState state) onStateChanged;
  final void Function(String message)? onOperationNotice;
  final Duration bridgeHeartbeatInterval;
  final int bridgeHeartbeatFailureLimit;

  LiveKitSessionState _state = LiveKitSessionState.initial();
  LiveKitRoomHandle? _room;
  bool _disposed = false;
  int _generation = 0;
  Timer? _bridgeHeartbeat;
  Timer? _roomReconnectDeadline;
  String? _bridgeLeaseId;
  AppConfig? _bridgeConfig;
  int _bridgeHeartbeatFailures = 0;
  bool _bridgeHeartbeatInFlight = false;
  bool _pttStopping = false;
  Future<void>? _pttStarting;
  Future<void>? _pttStopRequest;
  int _pttIntentGeneration = 0;
  bool _pttHeld = false;
  String _pttOperationId = '';
  int _pttOperationGeneration = 0;
  String _lastStoppedOperationId = '';
  bool _microphoneTrackPrepared = false;
  bool _desktopListenDesired = false;
  bool _voiceDiagnosticsActive = false;
  String _voiceDiagnosticsProfile = '';
  bool _captureAudioEvidenceArmed = false;
  int _voiceReadinessGeneration = 0;

  LiveKitSessionState get state => _state;

  void setCaptureAudioEvidenceArmed(bool enabled) {
    if (_disposed || _voiceDiagnosticsActive) return;
    _captureAudioEvidenceArmed = enabled;
    _setState(_state.copyWith(captureAudioEvidenceArmed: enabled));
  }

  Future<void> probe(MediaCopy copy) async {
    if (_disposed ||
        _state.capabilities.status == LiveKitRuntimeStatus.checking) {
      return;
    }
    _setState(
      _state.copyWith(
        capabilities: LiveKitRuntimeCapabilities.checking(
          'Checking LiveKit runtime',
        ),
        detail: 'Checking LiveKit runtime',
      ),
    );
    final generation = _generation;
    final capabilities = await runtime.probe();
    if (!_isCurrent(generation)) return;
    _setState(
      _state.copyWith(capabilities: capabilities, detail: capabilities.detail),
    );
    if (capabilities.available) {
      eventLog.info(
        'LiveKit runtime available',
        tags: const ['media', 'livekit'],
      );
    } else {
      eventLog.warn(
        'LiveKit runtime unavailable: ${capabilities.detail}',
        tags: const ['media', 'livekit'],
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
          status: LiveKitSessionStatus.error,
          detail: _state.capabilities.detail.isEmpty
              ? 'LiveKit runtime unavailable'
              : _state.capabilities.detail,
        ),
      );
      return;
    }

    _roomReconnectDeadline?.cancel();
    await stop(config, copy, emitEvent: false);
    final generation = ++_generation;
    _setState(
      _state.copyWith(
        status: LiveKitSessionStatus.connecting,
        detail: 'Requesting LiveKit token from Edge Gateway',
        stats: '',
        clearSurface: true,
      ),
    );
    try {
      final tokenResult = await httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.livekit_token',
          method: HttpVerb.post,
          path: EdgeEndpoints.liveKitToken,
          label: 'LiveKit token',
          risk: EndpointRisk.control,
        ),
        body: {
          'identity': 'flutter-${DateTime.now().millisecondsSinceEpoch}',
          'name': 'Reachy Flutter',
          'canPublish': true,
          'canSubscribe': true,
          'canPublishData': true,
        },
        timeout: const Duration(seconds: 5),
      );
      if (!_isCurrent(generation)) return;
      final connection = _connectionInfo(tokenResult);
      if (connection == null) {
        throw StateError(_resultError(tokenResult));
      }
      _setState(
        _state.copyWith(
          status: LiveKitSessionStatus.connecting,
          detail: 'Connecting to LiveKit room ${connection.room}',
          url: connection.url,
          room: connection.room,
          identity: connection.identity,
        ),
      );
      final room = await runtime.connect(
        connection,
        callbacks: LiveKitRoomCallbacks(
          onConnected: () {
            if (!_isCurrent(generation)) return;
            _syncFromRoom(
              status: LiveKitSessionStatus.connected,
              detail: 'LiveKit room connected; waiting for robot video track',
            );
          },
          onDisconnected: (detail) {
            if (!_isCurrent(generation)) return;
            _roomReconnectDeadline?.cancel();
            unawaited(
              _fail(
                detail.isEmpty ? 'LiveKit room disconnected' : detail,
                generation,
              ),
            );
          },
          onReconnecting: () {
            if (!_isCurrent(generation)) return;
            _roomReconnectDeadline?.cancel();
            _roomReconnectDeadline = Timer(const Duration(seconds: 30), () {
              if (!_isCurrent(generation)) return;
              unawaited(_fail('livekit_session_reconnect_timeout', generation));
            });
            _syncFromRoom(
              status: LiveKitSessionStatus.connecting,
              detail: 'LiveKit reconnecting',
            );
          },
          onReconnected: () {
            if (!_isCurrent(generation)) return;
            _roomReconnectDeadline?.cancel();
            _syncFromRoom(detail: 'LiveKit reconnected');
          },
          onVideoChanged: () {
            if (!_isCurrent(generation)) return;
            _syncFromRoom();
          },
          onRecordingChanged: (active) {
            if (!_isCurrent(generation)) return;
            _syncFromRoom(recordingActive: active);
          },
          onDetail: (detail) {
            if (!_isCurrent(generation)) return;
            _syncFromRoom(detail: detail);
          },
          onError: (error) => unawaited(_fail(error, generation)),
        ),
      );
      if (!_isCurrent(generation)) {
        await room.dispose();
        return;
      }
      _room = room;
      _desktopListenDesired = false;
      _voiceDiagnosticsActive = false;
      _voiceDiagnosticsProfile = '';
      _voiceReadinessGeneration += 1;
      _microphoneTrackPrepared = false;
      await room.setRemoteAudioEnabled(false);
      _setState(
        _state.copyWith(
          status: LiveKitSessionStatus.connecting,
          detail: 'Starting Edge media bridge for ${connection.room}',
          microphoneEnabled: false,
          desktopListenDesired: false,
          voiceDiagnosticsActive: false,
        ),
      );
      final bridgeLease = await _requestMediaBridgeStart(config, connection);
      if (!_isCurrent(generation)) {
        await _releaseBridgeLeaseId(config, bridgeLease.id);
        return;
      }
      _bridgeLeaseId = bridgeLease.id;
      _bridgeConfig = config;
      _setState(
        _state.copyWith(
          status: LiveKitSessionStatus.connecting,
          detail: 'Waiting for robot media tracks in ${connection.room}',
          pttReady: false,
        ),
      );
      _startBridgeHeartbeat(generation);
      _syncFromRoom(
        status: room.hasVideo
            ? LiveKitSessionStatus.live
            : LiveKitSessionStatus.connected,
        detail: room.hasVideo
            ? 'LiveKit video track is live'
            : 'LiveKit room connected; waiting for robot video track',
      );
      eventLog.info(
        'LiveKit room connected',
        tags: const ['media', 'livekit'],
        details: {
          'url': connection.url,
          'room': connection.room,
          'identity': connection.identity,
        },
      );
    } catch (error) {
      await _fail(_liveKitFailureDetail(error, _state.url), generation);
    }
  }

  Future<void> stop(
    AppConfig config,
    MediaCopy copy, {
    bool emitEvent = true,
  }) async {
    if (_disposed) return;
    _roomReconnectDeadline?.cancel();
    _roomReconnectDeadline = null;
    await setVoiceDiagnosticsEnabled(config, false);
    await stopPtt(config, notifyEdge: true);
    _generation += 1;
    _cancelBridgeHeartbeat();
    final room = _room;
    _room = null;
    _microphoneTrackPrepared = false;
    _desktopListenDesired = false;
    _voiceDiagnosticsActive = false;
    _voiceDiagnosticsProfile = '';
    _voiceReadinessGeneration += 1;
    try {
      await room?.disconnect().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Local state cleanup is authoritative for the client.
    }
    try {
      await room?.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Lease release below stops the authoritative Edge media producer.
    }
    final cleanupError = await _releaseBridgeLease(config);
    _setState(
      _state.copyWith(
        status: cleanupError == null
            ? LiveKitSessionStatus.idle
            : LiveKitSessionStatus.error,
        detail: cleanupError ?? '',
        stats: '',
        microphoneEnabled: false,
        pttReady: false,
        pttActive: false,
        desktopListenDesired: false,
        voiceDiagnosticsActive: false,
        recordingActive: false,
        remoteParticipants: 0,
        clearSurface: true,
      ),
    );
    if (emitEvent) {
      if (cleanupError == null) {
        eventLog.info(
          'LiveKit preview stopped and Edge bridge lease released',
          tags: const ['media', 'livekit', 'bridge'],
        );
      } else {
        eventLog.warn(
          'LiveKit preview stopped but Edge cleanup failed: $cleanupError',
          tags: const ['media', 'livekit', 'bridge'],
        );
      }
    }
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    if (_disposed) return;
    final room = _room;
    if (room == null) {
      _setState(
        _state.copyWith(
          detail: 'LiveKit room is not connected',
          microphoneEnabled: false,
        ),
      );
      return;
    }
    try {
      await room.setMicrophoneEnabled(enabled);
      _syncFromRoom(microphoneEnabled: enabled);
      eventLog.info(
        enabled
            ? 'LiveKit phone audio upstream enabled'
            : 'LiveKit phone audio upstream disabled',
        tags: const ['media', 'livekit', 'audio'],
      );
    } catch (error) {
      eventLog.warn(
        'LiveKit audio upstream failed: $error',
        tags: const ['media', 'livekit', 'audio'],
      );
      _setState(_state.copyWith(detail: error.toString()));
    }
  }

  Future<void> setDesktopListenEnabled(AppConfig config, bool enabled) async {
    if (_disposed) return;
    final room = _room;
    final leaseId = _bridgeLeaseId;
    if (room == null || leaseId == null || !_state.running) return;
    if (!enabled) {
      await room.setRemoteAudioEnabled(false);
    }
    final result = await httpClient.requestEndpoint(
      config,
      edgeEndpoint(
        id: 'edge.media_desktop_listen',
        method: HttpVerb.put,
        path: EdgeEndpoints.mediaDesktopListen,
        label: enabled
            ? 'Enable robot audio listening'
            : 'Disable robot audio listening',
        risk: EndpointRisk.control,
      ),
      body: {
        'enabled': enabled,
        'leaseId': leaseId,
        'identity': _state.identity,
      },
      timeout: const Duration(seconds: 4),
    );
    if (!result.ok || _envelopeFailed(result.data)) {
      final detail = _resultError(result);
      _desktopListenDesired = false;
      await room.setRemoteAudioEnabled(false);
      _setState(_state.copyWith(desktopListenDesired: false, detail: detail));
      onOperationNotice?.call('机器人声音切换失败：$detail');
      return;
    }
    _desktopListenDesired = enabled;
    await room.setRemoteAudioEnabled(enabled && !_state.pttActive);
    _setState(_state.copyWith(desktopListenDesired: enabled));
    onOperationNotice?.call(enabled ? '已开始听取机器人声音' : '已关闭机器人声音');
  }

  Future<void> setVoiceDiagnosticsEnabled(
    AppConfig config,
    bool enabled, {
    String profile = 'baseline',
  }) async {
    if (_disposed) return;
    if (enabled && _voiceDiagnosticsActive) {
      if (_voiceDiagnosticsProfile == profile) {
        unawaited(_waitForVoiceDiagnosticReady(config));
        return;
      }
      // A profile is a property of the diagnostic session.  Switching from
      // baseline to the official Conversation profile must close and restore
      // the current session before starting the next one.
      await setVoiceDiagnosticsEnabled(config, false);
      if (_disposed) return;
    } else if (!enabled && !_voiceDiagnosticsActive) {
      return;
    }
    final room = _room;
    final leaseId = _bridgeLeaseId;
    if (room == null || leaseId == null || !_state.running) return;
    if (!enabled) {
      // Do not send an idle PTT stop before every diagnostic stop. Edge's
      // diagnostic endpoint already closes the gate and clears daemon audio
      // exactly once. The old unconditional request caused two or three slow
      // clear_incoming_audio calls and regularly exceeded the UI timeout.
      if (_state.pttActive || _pttStarting != null || _pttHeld) {
        await stopPtt(config, notifyEdge: true);
      }
      try {
        await room.setMicrophoneEnabled(false);
      } catch (_) {}
      final result = await httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.media_voice_diagnostics_stop',
          method: HttpVerb.post,
          path: EdgeEndpoints.mediaVoiceDiagnosticsStop,
          label: 'Stop voice diagnostics',
          risk: EndpointRisk.control,
        ),
        timeout: const Duration(seconds: 5),
      );
      if (!result.ok || _envelopeFailed(result.data)) {
        onOperationNotice?.call('停止语音诊断失败：${_resultError(result)}');
      }
      _voiceDiagnosticsActive = false;
      _voiceDiagnosticsProfile = '';
      _voiceReadinessGeneration += 1;
      _microphoneTrackPrepared = false;
      _setState(
        _state.copyWith(
          voiceDiagnosticsActive: false,
          microphoneEnabled: false,
          pttReady: false,
          pttActive: false,
        ),
      );
      await room.setRemoteAudioEnabled(_desktopListenDesired);
      return;
    }

    // Create one Windows capture track only for the explicit diagnostic
    // session. stopAudioCaptureOnMute=false keeps this SID stable during PTT.
    await room.setMicrophoneEnabled(true);
    await room.setMicrophoneEnabled(false);
    _microphoneTrackPrepared = await room.waitForMicrophoneTrackReady();
    if (!_microphoneTrackPrepared) {
      const detail =
          'livekit_microphone_track_timeout: microphone publication did not become ready';
      _setState(
        _state.copyWith(
          voiceDiagnosticsActive: false,
          pttReady: false,
          detail: detail,
        ),
      );
      onOperationNotice?.call('启动语音诊断失败：$detail');
      return;
    }
    final result = await httpClient.requestEndpoint(
      config,
      edgeEndpoint(
        id: 'edge.media_voice_diagnostics_start',
        method: HttpVerb.post,
        path: EdgeEndpoints.mediaVoiceDiagnosticsStart,
        label: 'Start voice diagnostics',
        risk: EndpointRisk.control,
      ),
      body: {
        'profile': profile,
        'leaseId': leaseId,
        'identity': _state.identity,
        'captureAudioEvidence': _captureAudioEvidenceArmed,
      },
      // The read-only XMOS snapshot is collected from the robot before Edge
      // acknowledges the diagnostic session.  On the real Windows/Reachy
      // path that takes roughly 9-10 seconds, so the former 8 second client
      // timeout reported a false failure while Edge completed successfully.
      timeout: const Duration(seconds: 20),
    );
    if (!result.ok || _envelopeFailed(result.data)) {
      _microphoneTrackPrepared = false;
      final detail = _resultError(result);
      _setState(
        _state.copyWith(
          voiceDiagnosticsActive: false,
          pttReady: false,
          detail: detail,
        ),
      );
      onOperationNotice?.call('启动语音诊断失败：$detail');
      return;
    }
    _voiceDiagnosticsActive = true;
    _voiceDiagnosticsProfile = profile;
    final response = _record(_unwrapEnvelope(result.data));
    _captureAudioEvidenceArmed = false;
    _setState(
      _state.copyWith(
        voiceDiagnosticsActive: true,
        captureAudioEvidenceArmed: false,
        echoProbeState: 'idle',
        echoProbeDetail: '',
        echoEvidencePath: response?['evidencePath']?.toString() ?? '',
        pttReady: false,
        detail: '语音诊断正在连接操作员麦克风轨道',
      ),
    );
    onOperationNotice?.call('语音诊断已启动，等待按住说话就绪');
    unawaited(_waitForVoiceDiagnosticReady(config));
  }

  Future<void> startEchoProbe(AppConfig config) async {
    if (_disposed ||
        !_voiceDiagnosticsActive ||
        _state.pttActive ||
        _state.echoProbeState == 'running') {
      return;
    }
    final room = _room;
    try {
      await room?.setMicrophoneEnabled(false);
      await room?.setRemoteAudioEnabled(false);
      _setState(
        _state.copyWith(
          echoProbeState: 'starting',
          echoProbeDetail: '正在启动 13 秒机器端残留回声探测',
        ),
      );
      final started = await httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.media_voice_echo_probe_start',
          method: HttpVerb.post,
          path: EdgeEndpoints.mediaVoiceEchoProbe,
          label: 'Start residual echo probe',
          risk: EndpointRisk.control,
        ),
        timeout: const Duration(seconds: 3),
      );
      if (!started.ok || _envelopeFailed(started.data)) {
        throw StateError(_resultError(started));
      }
      final startData = _record(_unwrapEnvelope(started.data));
      final operationId = startData?['operationId']?.toString() ?? '';
      if (operationId.isEmpty) {
        throw StateError('edge_media_voice_echo_probe_operation_missing');
      }
      _setState(
        _state.copyWith(
          echoProbeState: 'running',
          echoProbeDetail: '探测进行中，请保持 Reachy 附近安静',
        ),
      );
      for (var attempt = 0; attempt < 45; attempt += 1) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final status = await httpClient.requestEndpoint(
          config,
          edgeEndpoint(
            id: 'edge.media_voice_echo_probe_status',
            method: HttpVerb.get,
            path: EdgeEndpoints.mediaVoiceEchoProbeStatus(operationId),
            label: 'Read residual echo probe status',
            risk: EndpointRisk.read,
          ),
          timeout: const Duration(seconds: 3),
        );
        if (!status.ok || _envelopeFailed(status.data)) continue;
        final statusData = _record(_unwrapEnvelope(status.data));
        final probeState = statusData?['state']?.toString() ?? '';
        if (probeState == 'complete') {
          final report = _record(statusData?['result']);
          final detected = report?['echoDetected'] == true;
          final detail = detected
              ? '检测到机器端声学残留回声；请查看诊断证据'
              : '声学探测未达阈值；这不代表真实 PTT 无回声，请以 PTT 链路证据和现场听感为准';
          _setState(
            _state.copyWith(
              echoProbeState: 'complete',
              echoProbeDetail: detail,
              echoEvidencePath:
                  report?['evidencePath']?.toString() ??
                  _state.echoEvidencePath,
            ),
          );
          onOperationNotice?.call(detail);
          return;
        }
        if (probeState == 'fault') {
          throw StateError(
            statusData?['error']?.toString() ?? 'echo_probe_fault',
          );
        }
      }
      throw StateError('edge_media_voice_echo_probe_timeout');
    } catch (error) {
      _setState(
        _state.copyWith(
          echoProbeState: 'fault',
          echoProbeDetail: error.toString(),
        ),
      );
      onOperationNotice?.call('机器端回声探测失败：$error');
    } finally {
      try {
        await room?.setRemoteAudioEnabled(_desktopListenDesired);
      } catch (_) {}
    }
  }

  Future<void> _waitForVoiceDiagnosticReady(AppConfig config) async {
    final readinessGeneration = ++_voiceReadinessGeneration;
    final sessionGeneration = _generation;
    for (var attempt = 0; attempt < 32; attempt += 1) {
      if (_disposed ||
          readinessGeneration != _voiceReadinessGeneration ||
          !_isCurrent(sessionGeneration) ||
          !_voiceDiagnosticsActive) {
        return;
      }
      final result = await httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.media_bridge_status.voice_readiness',
          method: HttpVerb.get,
          path: EdgeEndpoints.mediaBridgeStatus,
          label: 'Edge voice diagnostic readiness',
          risk: EndpointRisk.read,
        ),
        timeout: const Duration(seconds: 2),
      );
      if (result.ok && !_envelopeFailed(result.data)) {
        final data = _record(_unwrapEnvelope(result.data));
        if (_voiceReady(data)) {
          _setState(_state.copyWith(pttReady: true, detail: '语音诊断已就绪'));
          return;
        }
        final voice = _record(data?['voice']);
        final fault = voice?['fault']?.toString() ?? '';
        if (fault.isNotEmpty) {
          _setState(_state.copyWith(pttReady: false, detail: fault));
          return;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (readinessGeneration == _voiceReadinessGeneration &&
        _voiceDiagnosticsActive) {
      const detail =
          'voice_diagnostic_track_timeout: operator microphone track was not observed by Edge';
      _setState(_state.copyWith(pttReady: false, detail: detail));
      onOperationNotice?.call('语音诊断未就绪：$detail');
    }
  }

  Future<void> startPtt(AppConfig config) async {
    final rejection = _disposed
        ? 'disposed'
        : _state.pttActive
        ? 'already_active'
        : !_voiceDiagnosticsActive
        ? 'voice_diagnostics_inactive'
        : _pttStopping
        ? 'previous_operation_draining'
        : '';
    if (rejection.isNotEmpty) {
      eventLog.warn(
        'PTT press rejected before Edge request',
        tags: const ['media', 'livekit', 'audio', 'ptt'],
        details: {
          'reason': rejection,
          'pttActive': _state.pttActive,
          'pttReady': _state.pttReady,
          'pttStopping': _pttStopping,
          'voiceDiagnosticsActive': _voiceDiagnosticsActive,
        },
      );
      if (rejection == 'previous_operation_draining') {
        onOperationNotice?.call('上一轮语音仍在排空，请稍后再按');
      }
      return;
    }
    final inFlight = _pttStarting;
    if (inFlight != null) {
      eventLog.warn(
        'PTT press coalesced with start already in flight',
        tags: const ['media', 'livekit', 'audio', 'ptt'],
      );
      return inFlight;
    }
    _pttHeld = true;
    final intent = ++_pttIntentGeneration;
    _setState(_state.copyWith(pttReady: false, detail: '正在建立按住说话链路'));
    eventLog.info(
      'PTT press accepted',
      tags: const ['media', 'livekit', 'audio', 'ptt'],
      details: {'intent': intent},
    );
    final operation = _startPtt(config, intent);
    _pttStarting = operation;
    try {
      await operation;
    } finally {
      if (identical(_pttStarting, operation)) _pttStarting = null;
    }
  }

  Future<void> _startPtt(AppConfig config, int intent) async {
    final room = _room;
    final leaseId = _bridgeLeaseId;
    if (room == null || leaseId == null || !_state.running) {
      const detail = 'ptt_runtime_not_ready';
      _setState(_state.copyWith(pttReady: false, detail: detail));
      eventLog.warn(
        'PTT start aborted before Edge request',
        tags: const ['media', 'livekit', 'audio', 'ptt'],
        details: {
          'roomPresent': room != null,
          'leasePresent': leaseId != null,
          'running': _state.running,
        },
      );
      return;
    }
    final startedAt = Stopwatch()..start();
    try {
      // Establish half-duplex acoustics before Edge opens the return gate.
      await room.setRemoteAudioEnabled(false);
      if (!_pttIntentCurrent(intent)) {
        await room.setRemoteAudioEnabled(_desktopListenDesired);
        return;
      }
      if (room.microphoneEnabled) {
        await room.setMicrophoneEnabled(false);
      }
      final result = await httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.media_voice_ptt_start',
          method: HttpVerb.post,
          path: EdgeEndpoints.mediaVoicePttStart,
          label: 'Start push to talk',
          risk: EndpointRisk.control,
        ),
        body: {
          'leaseId': leaseId,
          'identity': _state.identity,
          'operationId':
              'flutter-${DateTime.now().microsecondsSinceEpoch}-$intent',
        },
        timeout: const Duration(seconds: 3),
      );
      if (!result.ok || _envelopeFailed(result.data)) {
        final detail = _resultError(result);
        _setState(_state.copyWith(pttReady: false, detail: detail));
        onOperationNotice?.call('按住说话失败：$detail');
        await room.setRemoteAudioEnabled(_desktopListenDesired);
        return;
      }
      final response = _record(_unwrapEnvelope(result.data));
      final operationId = response?['operationId']?.toString() ?? '';
      final generation =
          int.tryParse(response?['generation']?.toString() ?? '') ?? 0;
      if (response?['state'] != 'active' ||
          response?['gateOpen'] != true ||
          response?['robotAudioSuppressed'] != true ||
          operationId.isEmpty ||
          generation <= 0) {
        throw StateError('edge_media_voice_ptt_not_active');
      }
      _pttOperationId = operationId;
      _pttOperationGeneration = generation;
      if (!_pttIntentCurrent(intent)) {
        await _notifyPttStop(config);
        await room.setRemoteAudioEnabled(_desktopListenDesired);
        return;
      }
      await room.setMicrophoneEnabled(true);
      if (!_pttIntentCurrent(intent)) {
        await room.setMicrophoneEnabled(false);
        await _notifyPttStop(config);
        await room.setRemoteAudioEnabled(_desktopListenDesired);
        return;
      }
      _syncFromRoom(microphoneEnabled: true, pttActive: true, pttReady: true);
      eventLog.info(
        'PTT active after Edge gate acknowledgement',
        tags: const ['media', 'livekit', 'audio', 'ptt'],
        details: {
          'operationId': response?['operationId'],
          'participantSid': response?['operatorParticipantSid'],
          'trackSid': response?['operatorTrackSid'],
          'startLatencyMs': startedAt.elapsedMilliseconds,
        },
      );
    } catch (error) {
      try {
        await room.setMicrophoneEnabled(false);
      } catch (_) {}
      _syncFromRoom(microphoneEnabled: false, pttActive: false);
      var releaseConfirmed = false;
      try {
        await _notifyPttStop(config);
        releaseConfirmed = true;
      } catch (_) {}
      try {
        await room.setRemoteAudioEnabled(
          releaseConfirmed ? _desktopListenDesired : false,
        );
      } catch (_) {}
      final detail = error.toString();
      _setState(_state.copyWith(pttReady: false, detail: detail));
      eventLog.warn(
        'PTT start failed',
        tags: const ['media', 'livekit', 'audio', 'ptt'],
        details: {
          'intent': intent,
          'elapsedMs': startedAt.elapsedMilliseconds,
          'error': detail,
        },
      );
      onOperationNotice?.call('按住说话失败：$detail');
    }
  }

  Future<void> stopPtt(AppConfig config, {bool notifyEdge = true}) async {
    if (_pttStopping) return;
    if (!_state.pttActive &&
        _pttStarting == null &&
        !_pttHeld &&
        _pttOperationId.isEmpty) {
      return;
    }
    _pttHeld = false;
    _pttIntentGeneration += 1;
    _pttStopping = true;
    _setState(_state.copyWith(pttReady: false, detail: '正在关闭上行并排空机器端音频'));
    final room = _room;
    var releaseConfirmed = !notifyEdge;
    try {
      final starting = _pttStarting;
      if (starting != null) {
        try {
          await starting;
        } catch (_) {}
      }
      try {
        await room?.setMicrophoneEnabled(false);
      } catch (_) {}
      _syncFromRoom(microphoneEnabled: false, pttActive: false);
      if (notifyEdge) {
        await _notifyPttStop(config);
        releaseConfirmed = true;
      }
    } finally {
      if (releaseConfirmed) {
        _pttOperationId = '';
        _pttOperationGeneration = 0;
        try {
          await room?.setRemoteAudioEnabled(_desktopListenDesired);
        } catch (_) {}
        if (_voiceDiagnosticsActive && _state.running) {
          _setState(_state.copyWith(pttReady: true, detail: '语音诊断已就绪'));
        }
      } else {
        try {
          await room?.setRemoteAudioEnabled(false);
        } catch (_) {}
        _setState(
          _state.copyWith(
            pttReady: false,
            detail: 'edge_media_voice_ptt_release_unconfirmed',
          ),
        );
        onOperationNotice?.call('机器人回传仍保持静音：PTT 排空未被 Edge 确认');
      }
      _pttStopping = false;
    }
  }

  bool _pttIntentCurrent(int intent) {
    return !_disposed && _pttHeld && intent == _pttIntentGeneration;
  }

  Future<void> _notifyPttStop(AppConfig config) async {
    final leaseId = _bridgeLeaseId;
    if (_state.identity.isEmpty ||
        leaseId == null ||
        _pttOperationId.isEmpty ||
        _pttOperationGeneration <= 0) {
      throw StateError('edge_media_voice_ptt_operation_missing');
    }
    if (_lastStoppedOperationId == _pttOperationId) return;
    final inFlight = _pttStopRequest;
    if (inFlight != null) return inFlight;
    final operationId = _pttOperationId;
    final operation = () async {
      final result = await httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.media_voice_ptt_stop',
          method: HttpVerb.post,
          path: EdgeEndpoints.mediaVoicePttStop,
          label: 'Stop push to talk',
          risk: EndpointRisk.control,
        ),
        body: {
          'identity': _state.identity,
          'leaseId': leaseId,
          'operationId': operationId,
          'generation': _pttOperationGeneration,
        },
        timeout: const Duration(seconds: 3),
      );
      if (!result.ok || _envelopeFailed(result.data)) {
        throw StateError(_resultError(result));
      }
      final response = _record(_unwrapEnvelope(result.data));
      final responseGeneration =
          int.tryParse(response?['generation']?.toString() ?? '') ?? 0;
      if (response?['state'] != 'idle' ||
          response?['daemonQueueCleared'] != true ||
          response?['robotAudioSuppressed'] == true ||
          response?['operationId']?.toString() != operationId ||
          responseGeneration != _pttOperationGeneration) {
        throw StateError('edge_media_voice_ptt_release_unconfirmed');
      }
      _lastStoppedOperationId = operationId;
    }();
    _pttStopRequest = operation;
    try {
      await operation;
    } finally {
      if (identical(_pttStopRequest, operation)) _pttStopRequest = null;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _roomReconnectDeadline?.cancel();
    _roomReconnectDeadline = null;
    final pttConfig = _bridgeConfig;
    if (pttConfig != null) {
      await setVoiceDiagnosticsEnabled(pttConfig, false);
      if (_state.pttActive || _pttStarting != null || _pttHeld) {
        await stopPtt(pttConfig, notifyEdge: true);
      }
    }
    _generation += 1;
    _cancelBridgeHeartbeat();
    final room = _room;
    _room = null;
    _microphoneTrackPrepared = false;
    _desktopListenDesired = false;
    _voiceDiagnosticsActive = false;
    _voiceDiagnosticsProfile = '';
    _voiceReadinessGeneration += 1;
    try {
      await room?.disconnect();
      await room?.dispose();
    } catch (_) {
      // The lease release below remains authoritative for Edge cleanup.
    }
    final config = _bridgeConfig;
    if (config != null) {
      await _releaseBridgeLease(config);
    }
    _disposed = true;
  }

  void _syncFromRoom({
    LiveKitSessionStatus? status,
    String? detail,
    bool? microphoneEnabled,
    bool? pttReady,
    bool? pttActive,
    bool? recordingActive,
  }) {
    final room = _room;
    final hasVideo = room?.hasVideo == true;
    _setState(
      _state.copyWith(
        status:
            status ??
            (hasVideo
                ? LiveKitSessionStatus.live
                : _state.running
                ? LiveKitSessionStatus.connected
                : _state.status),
        detail:
            detail ??
            (hasVideo
                ? 'LiveKit video track is live'
                : 'LiveKit room connected; waiting for robot video track'),
        stats: room?.statsLabel ?? _state.stats,
        microphoneEnabled:
            microphoneEnabled ??
            room?.microphoneEnabled ??
            _state.microphoneEnabled,
        pttReady: pttReady ?? _state.pttReady,
        pttActive: pttActive ?? _state.pttActive,
        desktopListenDesired: _desktopListenDesired,
        voiceDiagnosticsActive: _voiceDiagnosticsActive,
        recordingActive:
            recordingActive ?? room?.recordingActive ?? _state.recordingActive,
        remoteParticipants:
            room?.remoteParticipants ?? _state.remoteParticipants,
        surface: room,
      ),
    );
  }

  Future<void> _fail(String detail, int generation) async {
    if (!_isCurrent(generation)) return;
    _roomReconnectDeadline?.cancel();
    _roomReconnectDeadline = null;
    _generation += 1;
    _cancelBridgeHeartbeat();
    final config = _bridgeConfig;
    if (config != null) {
      await setVoiceDiagnosticsEnabled(config, false);
      await stopPtt(config, notifyEdge: true);
    }
    final room = _room;
    _room = null;
    try {
      await room?.disconnect();
      await room?.dispose();
    } catch (_) {}
    final cleanupError = config == null
        ? null
        : await _releaseBridgeLease(config);
    final fullDetail = cleanupError == null
        ? detail
        : '$detail; Edge cleanup failed: $cleanupError';
    eventLog.warn(
      'LiveKit session failed: $fullDetail',
      tags: const ['media', 'livekit'],
    );
    _setState(
      _state.copyWith(
        status: LiveKitSessionStatus.error,
        detail: fullDetail,
        stats: '',
        microphoneEnabled: false,
        pttReady: false,
        pttActive: false,
        desktopListenDesired: false,
        voiceDiagnosticsActive: false,
        recordingActive: false,
        remoteParticipants: 0,
        clearSurface: true,
      ),
    );
  }

  void _setState(LiveKitSessionState state) {
    if (_disposed) return;
    _state = state;
    onStateChanged(state);
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  Future<_BridgeLease> _requestMediaBridgeStart(
    AppConfig config,
    LiveKitConnectionInfo connection,
  ) async {
    final result = await httpClient.requestEndpoint(
      config,
      edgeEndpoint(
        id: 'edge.media_bridge_start',
        method: HttpVerb.post,
        path: EdgeEndpoints.mediaBridgeStart,
        label: 'Edge media bridge start',
        risk: EndpointRisk.control,
        optional: true,
      ),
      body: {
        'source': 'daemon',
        'room': connection.room,
        'ownerId': connection.identity,
      },
      timeout: const Duration(seconds: 15),
    );
    if (result.ok && !_envelopeFailed(result.data)) {
      final data = _record(_unwrapEnvelope(result.data));
      final lease = _record(data?['lease']);
      final leaseId = _string(lease?['id']);
      if (data?['ready'] != true || leaseId == null) {
        throw StateError(
          'Edge media bridge response did not contain a ready lease',
        );
      }
      eventLog.info(
        'Edge media bridge ready and lease acquired',
        tags: const ['media', 'livekit', 'bridge'],
        details: {
          'room': connection.room,
          'status': result.status,
          ..._bridgeSafeDetails(result.data),
        },
      );
      return _BridgeLease(
        leaseId,
        _microphoneTrackPrepared && _voiceReady(data),
      );
    }
    final detail = _resultError(result);
    eventLog.warn(
      'Edge media bridge start failed: $detail',
      tags: const ['media', 'livekit', 'bridge'],
      details: {
        'room': connection.room,
        'status': result.status,
        'ignored': result.ignored,
        'error': detail,
      },
    );
    throw StateError(detail);
  }

  void _startBridgeHeartbeat(int generation) {
    _cancelBridgeHeartbeat();
    _bridgeHeartbeatFailures = 0;
    _bridgeHeartbeat = Timer.periodic(
      bridgeHeartbeatInterval,
      (_) => unawaited(_renewBridgeLease(generation)),
    );
  }

  void _cancelBridgeHeartbeat() {
    _bridgeHeartbeat?.cancel();
    _bridgeHeartbeat = null;
    _bridgeHeartbeatInFlight = false;
  }

  Future<void> _renewBridgeLease(int generation) async {
    final config = _bridgeConfig;
    final leaseId = _bridgeLeaseId;
    if (!_isCurrent(generation) ||
        config == null ||
        leaseId == null ||
        _bridgeHeartbeatInFlight) {
      return;
    }
    _bridgeHeartbeatInFlight = true;
    try {
      final result = await httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.media_bridge_lease_renew',
          method: HttpVerb.post,
          path: EdgeEndpoints.mediaBridgeLeaseRenew,
          label: 'Edge media bridge lease renew',
          risk: EndpointRisk.control,
        ),
        body: {'leaseId': leaseId},
        timeout: const Duration(seconds: 5),
      );
      if (!_isCurrent(generation)) return;
      if (!result.ok || _envelopeFailed(result.data)) {
        throw StateError(_resultError(result));
      }
      final data = _record(_unwrapEnvelope(result.data));
      _setState(
        _state.copyWith(
          pttReady:
              _voiceDiagnosticsActive &&
              _microphoneTrackPrepared &&
              _voiceReady(data),
        ),
      );
      _bridgeHeartbeatFailures = 0;
    } catch (error) {
      if (!_isCurrent(generation)) return;
      _bridgeHeartbeatFailures += 1;
      eventLog.warn(
        'Edge media bridge lease heartbeat failed: $error',
        tags: const ['media', 'livekit', 'bridge'],
        details: {'failures': _bridgeHeartbeatFailures},
      );
      if (_bridgeHeartbeatFailures >= bridgeHeartbeatFailureLimit) {
        await _fail(
          'Edge media bridge lease heartbeat failed '
          '$_bridgeHeartbeatFailures times',
          generation,
        );
      }
    } finally {
      _bridgeHeartbeatInFlight = false;
    }
  }

  Future<String?> _releaseBridgeLease(AppConfig config) async {
    final leaseId = _bridgeLeaseId;
    _bridgeLeaseId = null;
    _bridgeConfig = null;
    _bridgeHeartbeatFailures = 0;
    if (leaseId == null) return null;
    return _releaseBridgeLeaseId(config, leaseId);
  }

  Future<String?> _releaseBridgeLeaseId(
    AppConfig config,
    String leaseId,
  ) async {
    final result = await httpClient.requestEndpoint(
      config,
      edgeEndpoint(
        id: 'edge.media_bridge_stop',
        method: HttpVerb.post,
        path: EdgeEndpoints.mediaBridgeStop,
        label: 'Edge media bridge lease release',
        risk: EndpointRisk.control,
      ),
      body: {'leaseId': leaseId},
      timeout: const Duration(seconds: 8),
    );
    if (result.ok && !_envelopeFailed(result.data)) return null;
    return _resultError(result);
  }
}

String _liveKitFailureDetail(Object error, String url) {
  final text = error.toString().trim();
  if (text.isEmpty ||
      text.startsWith("Instance of '") ||
      error.runtimeType.toString().contains('WebSocketException')) {
    final endpoint = url.isEmpty ? 'the configured LiveKit endpoint' : url;
    return 'livekit_connection_failed: Could not connect to LiveKit at $endpoint';
  }
  return text;
}

class _BridgeLease {
  const _BridgeLease(this.id, this.voiceReady);

  final String id;
  final bool voiceReady;
}

bool _voiceReady(Map<String, Object?>? data) {
  final voice = _record(data?['voice']);
  return voice?['diagnosticsActive'] == true &&
      voice?['operatorAudioLive'] == true &&
      voice?['returnAudioReady'] == true &&
      voice?['rtcConnected'] == true &&
      voice?['operatorParticipantReady'] == true &&
      (voice?['trackSid']?.toString().isNotEmpty ?? false) &&
      (voice?['gatewayParticipantSid']?.toString().isNotEmpty ?? false) &&
      voice?['transport'] == 'livekit_native_audio' &&
      (voice?['fault']?.toString().isEmpty ?? true) &&
      voice?['receivePath'] == 'livekit_rtc_audio_stream';
}

LiveKitConnectionInfo? _connectionInfo(ApiResult<Object?> result) {
  if (!result.ok || _envelopeFailed(result.data)) return null;
  final data = _record(_unwrapEnvelope(result.data));
  final url = _string(data?['url']);
  final token = _string(data?['token']);
  final room = _string(data?['room']);
  final identity = _string(data?['identity']);
  if (url == null || token == null || room == null || identity == null) {
    return null;
  }
  return LiveKitConnectionInfo(
    url: url,
    token: token,
    room: room,
    identity: identity,
  );
}

String _resultError(ApiResult<Object?> result) {
  final error = _record(_record(result.data)?['error']);
  final code = _string(error?['code']);
  final message = _string(error?['message']);
  if (code != null && message != null) return '$code: $message';
  if (message != null || code != null) return message ?? code!;
  if (result.error != null && result.error!.isNotEmpty) return result.error!;
  return 'LiveKit token response was invalid';
}

bool _envelopeFailed(Object? value) {
  final record = _record(value);
  return record?['ok'] == false;
}

Object? _unwrapEnvelope(Object? value) {
  final record = _record(value);
  if (record == null) return value;
  return record['data'] ?? record['payload'] ?? value;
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

Map<String, Object?> _bridgeSafeDetails(Object? value) {
  final data = _record(_unwrapEnvelope(value));
  if (data == null) return const <String, Object?>{};
  return {
    if (data['running'] != null) 'running': data['running'],
    if (data['pid'] != null) 'pid': data['pid'],
    if (data['source'] != null) 'source': data['source'],
    if (data['participantSid'] != null)
      'participantSid': data['participantSid'],
    if (data['videoTrackSid'] != null) 'videoTrackSid': data['videoTrackSid'],
    if (data['fps'] != null) 'fps': data['fps'],
    if (data['lastFrameAt'] != null) 'lastFrameAt': data['lastFrameAt'],
    if (data['ready'] != null) 'ready': data['ready'],
    if (data['decoder'] != null) 'decoder': data['decoder'],
    if (data['contentState'] != null) 'contentState': data['contentState'],
    if (data['activeLeaseCount'] != null)
      'activeLeaseCount': data['activeLeaseCount'],
  };
}
