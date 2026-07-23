import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../app/app_copy.dart';
import '../../app/route_registry.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/endpoints/edge_catalog.dart';
import '../../services/endpoints/endpoint_spec.dart';
import '../../services/http/reachy_http_client.dart';
import '../../services/livekit/reachy_livekit_runtime.dart';
import '../../services/operations/agent_operation.dart';
import '../../services/operations/agent_operation_coordinator.dart';
import 'livekit_session_controller.dart';
import 'media_models.dart';

enum RecordingUiPhase { idle, starting, recording, finalizing }

class MediaOperationNotice {
  const MediaOperationNotice({required this.sequence, required this.message});

  final int sequence;
  final String message;
}

class MediaState {
  const MediaState({
    required this.tab,
    required this.refreshing,
    required this.runtime,
    required this.liveKit,
    this.libraryStatus,
    this.libraryFiles,
    this.cameraCapture,
    this.recordingStatus,
    this.lastUpdated,
    this.errorMessage,
    this.capturing = false,
    this.recordingBusy = false,
    this.bluetoothBusy = false,
    this.libraryActionBusyId,
    this.libraryActionBusyLabel,
    this.recordingUiPhase = RecordingUiPhase.idle,
    this.operationNotice,
  });

  factory MediaState.initial() {
    return MediaState(
      tab: MediaTab.camera,
      refreshing: false,
      runtime: EdgeMediaRuntimeState.initial(),
      liveKit: LiveKitSessionState.initial(),
    );
  }

  final MediaTab tab;
  final bool refreshing;
  final EdgeMediaRuntimeState runtime;
  final LiveKitSessionState liveKit;
  final ApiResult<Object?>? libraryStatus;
  final ApiResult<Object?>? libraryFiles;
  final ApiResult<Object?>? cameraCapture;
  final ApiResult<Object?>? recordingStatus;
  final DateTime? lastUpdated;
  final String? errorMessage;
  final bool capturing;
  final bool recordingBusy;
  final bool bluetoothBusy;
  final String? libraryActionBusyId;
  final String? libraryActionBusyLabel;
  final RecordingUiPhase recordingUiPhase;
  final MediaOperationNotice? operationNotice;

  MediaState copyWith({
    MediaTab? tab,
    bool? refreshing,
    EdgeMediaRuntimeState? runtime,
    LiveKitSessionState? liveKit,
    ApiResult<Object?>? libraryStatus,
    ApiResult<Object?>? libraryFiles,
    ApiResult<Object?>? cameraCapture,
    ApiResult<Object?>? recordingStatus,
    DateTime? lastUpdated,
    String? errorMessage,
    bool? capturing,
    bool? recordingBusy,
    bool? bluetoothBusy,
    String? libraryActionBusyId,
    String? libraryActionBusyLabel,
    RecordingUiPhase? recordingUiPhase,
    MediaOperationNotice? operationNotice,
    bool clearError = false,
    bool clearLibraryActionBusy = false,
  }) {
    return MediaState(
      tab: tab ?? this.tab,
      refreshing: refreshing ?? this.refreshing,
      runtime: runtime ?? this.runtime,
      liveKit: liveKit ?? this.liveKit,
      libraryStatus: libraryStatus ?? this.libraryStatus,
      libraryFiles: libraryFiles ?? this.libraryFiles,
      cameraCapture: cameraCapture ?? this.cameraCapture,
      recordingStatus: recordingStatus ?? this.recordingStatus,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      capturing: capturing ?? this.capturing,
      recordingBusy: recordingBusy ?? this.recordingBusy,
      bluetoothBusy: bluetoothBusy ?? this.bluetoothBusy,
      libraryActionBusyId: clearLibraryActionBusy
          ? null
          : libraryActionBusyId ?? this.libraryActionBusyId,
      libraryActionBusyLabel: clearLibraryActionBusy
          ? null
          : libraryActionBusyLabel ?? this.libraryActionBusyLabel,
      recordingUiPhase: recordingUiPhase ?? this.recordingUiPhase,
      operationNotice: operationNotice ?? this.operationNotice,
    );
  }
}

class MediaController extends ChangeNotifier {
  MediaController({
    required this.httpClient,
    required this.eventLog,
    required ReachyLiveKitRuntime liveKitRuntime,
    AgentOperationCoordinator? operationCoordinator,
    Duration liveKitBridgeHeartbeatInterval = const Duration(seconds: 15),
    int liveKitBridgeHeartbeatFailureLimit = 3,
    this.runtimePollInterval = const Duration(seconds: 1),
  }) {
    this.operationCoordinator =
        operationCoordinator ??
        AgentOperationCoordinator(httpClient: httpClient, eventLog: eventLog);
    _liveKitSession = LiveKitSessionController(
      runtime: liveKitRuntime,
      httpClient: httpClient,
      eventLog: eventLog,
      bridgeHeartbeatInterval: liveKitBridgeHeartbeatInterval,
      bridgeHeartbeatFailureLimit: liveKitBridgeHeartbeatFailureLimit,
      onStateChanged: (liveKit) {
        if (_disposed) return;
        _setState(_state.copyWith(liveKit: liveKit));
      },
      onOperationNotice: (message) {
        _publishOperationNotice(
          message,
          tags: const ['media', 'livekit', 'audio', 'ptt'],
        );
      },
    );
  }

  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  final Duration runtimePollInterval;
  late final AgentOperationCoordinator operationCoordinator;
  late final LiveKitSessionController _liveKitSession;
  bool _disposed = false;
  bool _runtimeRefreshInFlight = false;
  int _runtimeRefreshFailures = 0;
  int _operationNoticeSequence = 0;
  Timer? _runtimePollTimer;
  AppConfig? _runtimePollConfig;
  MediaState _state = MediaState.initial();

  MediaState get state => _state;

  void setTab(MediaTab tab, [MediaCopy? copy]) {
    if (_disposed || tab == _state.tab) return;
    _setState(_state.copyWith(tab: tab));
    if (tab == MediaTab.camera) {
      if (copy != null) unawaited(ensureLiveKitRuntimeChecked(copy));
    }
  }

  Future<void> refresh(AppConfig config) async {
    if (_disposed || _state.refreshing) return;
    _setState(_state.copyWith(refreshing: true, clearError: true));
    try {
      await refreshRuntime(config);
      if (_disposed) return;
      _setState(
        _state.copyWith(
          refreshing: false,
          lastUpdated: DateTime.now(),
          clearError: true,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      eventLog.warn(
        'Media refresh failed: $error',
        tags: const ['media'],
        details: {'error': error.toString()},
      );
      _setState(
        _state.copyWith(refreshing: false, errorMessage: error.toString()),
      );
    }
  }

  Future<void> captureStill(AppConfig config, MediaCopy copy) async {
    if (_disposed || _state.capturing) return;
    _setState(_state.copyWith(capturing: true, clearError: true));
    final spec = edgeEndpoint(
      id: 'edge.media_screenshot',
      method: HttpVerb.post,
      path: EdgeEndpoints.mediaScreenshot,
      label: 'Edge media screenshot',
      risk: EndpointRisk.control,
      optional: true,
    );
    final result = await httpClient.requestEndpoint(
      config,
      spec,
      timeout: const Duration(seconds: 12),
    );
    final resolved = result;
    if (_disposed) return;
    if (!_operationSucceeded(resolved)) {
      _logMediaOperationFailure(
        'Media capture failed',
        resolved,
        tags: const ['media', 'capture'],
      );
    }
    _setState(
      _state.copyWith(
        capturing: false,
        cameraCapture: resolved,
        errorMessage: _operationError(resolved),
      ),
    );
    if (_operationSucceeded(resolved)) {
      _publishOperationNotice(
        copy.imageSaved,
        tags: const ['media', 'capture'],
      );
    }
    unawaited(
      _refreshAfterMediaOperation(
        config,
        refreshLibrary: _operationSucceeded(resolved),
        tags: const ['media', 'capture'],
        preserveError: _operationError(resolved) != null,
      ),
    );
  }

  Future<void> startRecording(AppConfig config, MediaCopy copy) async {
    if (_disposed || _state.recordingBusy) return;
    _setState(
      _state.copyWith(
        recordingBusy: true,
        recordingUiPhase: RecordingUiPhase.starting,
        clearError: true,
      ),
    );
    _publishOperationNotice(
      copy.recordingStarting,
      tags: const ['media', 'recording'],
    );
    final spec = edgeEndpoint(
      id: 'edge.media_recordings_start',
      method: HttpVerb.post,
      path: EdgeEndpoints.mediaRecordingsStart,
      label: 'Edge media recording start',
      risk: EndpointRisk.control,
      optional: true,
    );
    final result = await httpClient.requestEndpoint(
      config,
      spec,
      body: {
        'capturedAt': DateTime.now().toIso8601String(),
        if (_state.liveKit.room.isNotEmpty) 'room': _state.liveKit.room,
      },
      timeout: const Duration(seconds: 12),
    );
    final resolved = result;
    if (_disposed) return;
    if (!_operationSucceeded(resolved)) {
      _logMediaOperationFailure(
        'Media recording start failed',
        resolved,
        tags: const ['media', 'recording'],
      );
    }
    if (_disposed) return;
    _setState(
      _state.copyWith(
        recordingBusy: false,
        recordingUiPhase: _operationSucceeded(resolved)
            ? RecordingUiPhase.recording
            : RecordingUiPhase.idle,
        recordingStatus: resolved,
        errorMessage: _operationError(resolved),
      ),
    );
    if (_operationSucceeded(resolved)) {
      _publishOperationNotice(
        copy.recordingStarted,
        tags: const ['media', 'recording'],
      );
      unawaited(_reconcileRecordingState(config, copy, expectRecording: true));
    }
  }

  Future<void> stopRecording(AppConfig config, MediaCopy copy) async {
    if (_disposed || _state.recordingBusy) return;
    _setState(
      _state.copyWith(
        recordingBusy: true,
        recordingUiPhase: RecordingUiPhase.finalizing,
        clearError: true,
      ),
    );
    _publishOperationNotice(
      copy.recordingEnding,
      tags: const ['media', 'recording'],
    );
    final spec = edgeEndpoint(
      id: 'edge.media_recordings_stop',
      method: HttpVerb.post,
      path: EdgeEndpoints.mediaRecordingsStop,
      label: 'Edge media recording stop',
      risk: EndpointRisk.control,
      optional: true,
    );
    final result = await httpClient.requestEndpoint(
      config,
      spec,
      timeout: const Duration(seconds: 12),
    );
    final resolved = result;
    if (_disposed) return;
    final emptyRecording = _isRecordingEmptyFile(resolved);
    if (!_operationSucceeded(resolved)) {
      _logMediaOperationFailure(
        'Media recording stop failed',
        resolved,
        tags: const ['media', 'recording'],
      );
    }
    _setState(
      _state.copyWith(
        recordingBusy: false,
        recordingUiPhase: _operationSucceeded(resolved)
            ? RecordingUiPhase.finalizing
            : RecordingUiPhase.idle,
        recordingStatus: resolved,
        errorMessage: _operationError(resolved),
      ),
    );
    if (_operationSucceeded(resolved)) {
      _publishOperationNotice(
        copy.recordingEnded,
        tags: const ['media', 'recording'],
      );
      unawaited(_reconcileRecordingState(config, copy, expectRecording: false));
    }
    unawaited(
      _refreshAfterMediaOperation(
        config,
        refreshLibrary: _operationSucceeded(resolved) || emptyRecording,
        tags: const ['media', 'recording'],
        preserveError: _operationError(resolved) != null,
      ),
    );
  }

  Future<void> _reconcileRecordingState(
    AppConfig config,
    MediaCopy copy, {
    required bool expectRecording,
  }) async {
    for (var attempt = 0; attempt < 16 && !_disposed; attempt += 1) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await refreshRuntime(config, preserveError: true);
      if (_disposed) return;
      final running =
          _state.runtime.recordingRunning ||
          _state.runtime.recordingState == 'recording';
      if (expectRecording && running) {
        if (_state.recordingUiPhase != RecordingUiPhase.recording) {
          _setState(
            _state.copyWith(recordingUiPhase: RecordingUiPhase.recording),
          );
        }
        return;
      }
      if (!expectRecording &&
          !running &&
          const {'complete', 'idle'}.contains(_state.runtime.recordingState)) {
        _setState(_state.copyWith(recordingUiPhase: RecordingUiPhase.idle));
        _publishOperationNotice(
          copy.recordingSaved,
          tags: const ['media', 'recording'],
        );
        return;
      }
    }
  }

  void _publishOperationNotice(String message, {required List<String> tags}) {
    if (_disposed) return;
    _operationNoticeSequence += 1;
    _setState(
      _state.copyWith(
        operationNotice: MediaOperationNotice(
          sequence: _operationNoticeSequence,
          message: message,
        ),
      ),
    );
    eventLog.info(message, tags: tags);
  }

  Future<void> _refreshAfterMediaOperation(
    AppConfig config, {
    required bool refreshLibrary,
    required List<String> tags,
    required bool preserveError,
  }) async {
    if (_disposed) return;
    await refreshRuntime(config, preserveError: preserveError);
  }

  Future<void> archiveLibraryItem(
    AppConfig config,
    MediaLibraryItem item,
  ) async {
    if (_disposed || _state.libraryActionBusyId != null) return;
    _setState(
      _state.copyWith(
        libraryActionBusyId: item.id,
        libraryActionBusyLabel: 'archive',
        clearError: true,
      ),
    );
    final result = await httpClient.requestEndpoint(
      config,
      EndpointSpec(
        id: 'edge.media_library_archive.${item.id}',
        source: EndpointSource.edge,
        method: HttpVerb.post,
        path: EdgeEndpoints.mediaLibraryArchive(item.id),
        label: 'Edge media library archive',
        group: 'Media',
        risk: EndpointRisk.control,
        poll: PollKind.manual,
        optional: true,
      ),
      timeout: const Duration(seconds: 12),
    );
    if (_disposed) return;
    final libraryResults = _operationSucceeded(result)
        ? await _refreshLibrarySummary(config, tags: const ['media', 'library'])
        : null;
    if (_disposed) return;
    if (_operationSucceeded(result)) {
      eventLog.info(
        'Media library item archived',
        tags: const ['media', 'library'],
        details: {'id': item.id, 'path': item.relativePath},
      );
    } else {
      eventLog.warn(
        'Media library archive failed: ${_envelopeErrorLabel(result.data, fallback: result.error)}',
        tags: const ['media', 'library'],
        details: _operationDetails(result),
      );
    }
    _setState(
      _state.copyWith(
        libraryStatus: libraryResults?.status ?? _state.libraryStatus,
        libraryFiles: libraryResults?.files ?? _state.libraryFiles,
        errorMessage: _operationError(result),
        clearLibraryActionBusy: true,
      ),
    );
  }

  Future<void> deleteLibraryItem(
    AppConfig config,
    MediaLibraryItem item,
  ) async {
    if (_disposed || _state.libraryActionBusyId != null) return;
    _setState(
      _state.copyWith(
        libraryActionBusyId: item.id,
        libraryActionBusyLabel: 'delete',
        clearError: true,
      ),
    );
    final result = await httpClient.requestEndpoint(
      config,
      EndpointSpec(
        id: 'edge.media_library_delete.${item.id}',
        source: EndpointSource.edge,
        method: HttpVerb.delete,
        path: EdgeEndpoints.mediaLibraryDelete(item.id),
        label: 'Edge media library delete',
        group: 'Media',
        risk: EndpointRisk.control,
        poll: PollKind.manual,
        optional: true,
      ),
      timeout: const Duration(seconds: 12),
    );
    if (_disposed) return;
    final libraryResults = _operationSucceeded(result)
        ? await _refreshLibrarySummary(config, tags: const ['media', 'library'])
        : null;
    if (_disposed) return;
    if (_operationSucceeded(result)) {
      eventLog.info(
        'Media library item deleted',
        tags: const ['media', 'library'],
        details: {'id': item.id, 'path': item.relativePath},
      );
    } else {
      eventLog.warn(
        'Media library delete failed: ${_envelopeErrorLabel(result.data, fallback: result.error)}',
        tags: const ['media', 'library'],
        details: _operationDetails(result),
      );
    }
    _setState(
      _state.copyWith(
        libraryStatus: libraryResults?.status ?? _state.libraryStatus,
        libraryFiles: libraryResults?.files ?? _state.libraryFiles,
        errorMessage: _operationError(result),
        clearLibraryActionBusy: true,
      ),
    );
  }

  Future<void> ensureLiveKitRuntimeChecked(MediaCopy copy) {
    return _liveKitSession.probe(copy);
  }

  Future<void> refreshRuntime(
    AppConfig config, {
    bool preserveError = false,
  }) async {
    if (_disposed || _runtimeRefreshInFlight) return;
    _runtimeRefreshInFlight = true;
    final previous = _state.runtime;
    try {
      final result = await httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.media_status',
          method: HttpVerb.get,
          path: EdgeEndpoints.mediaStatus,
          label: 'Edge media runtime status',
          risk: EndpointRisk.read,
          optional: true,
        ),
        timeout: const Duration(seconds: 6),
      );
      if (_disposed) return;
      if (result.ok && !_envelopeFailed(result.data)) {
        _runtimeRefreshFailures = 0;
        final runtime = EdgeMediaRuntimeState.fromApi(result.data);
        _setState(
          _state.copyWith(
            runtime: runtime,
            recordingStatus: result,
            lastUpdated: DateTime.now(),
            clearError: !preserveError,
          ),
        );
        if (!previous.available) {
          eventLog.info(
            'Edge media runtime is available',
            tags: const ['media', 'edge'],
            details: {'revision': runtime.revision},
          );
        }
      } else {
        _handleRuntimeFailure(
          previous,
          result.error ?? 'edge_service_unavailable',
        );
      }
    } catch (error) {
      if (_disposed) return;
      _handleRuntimeFailure(previous, error.toString());
    } finally {
      _runtimeRefreshInFlight = false;
    }
  }

  void startRuntimePolling(AppConfig config) {
    if (_disposed) return;
    _runtimePollConfig = config;
    _runtimePollTimer?.cancel();
    unawaited(refreshRuntime(config, preserveError: true));
    _runtimePollTimer = Timer.periodic(runtimePollInterval, (_) {
      final activeConfig = _runtimePollConfig;
      if (activeConfig != null) {
        unawaited(refreshRuntime(activeConfig, preserveError: true));
      }
    });
  }

  void stopRuntimePolling() {
    _runtimePollTimer?.cancel();
    _runtimePollTimer = null;
    _runtimePollConfig = null;
  }

  Future<void> setCaptureEnabled(AppConfig config, bool enabled) async {
    if (_disposed) return;
    final result = await httpClient.requestEndpoint(
      config,
      edgeEndpoint(
        id: 'edge.media_runtime.update',
        method: HttpVerb.put,
        path: EdgeEndpoints.mediaRuntime,
        label: 'Edge media capture policy',
        risk: EndpointRisk.control,
        optional: true,
      ),
      body: {'captureEnabled': enabled},
      timeout: const Duration(seconds: 5),
    );
    if (_disposed) return;
    if (result.ok && !_envelopeFailed(result.data)) {
      _setState(
        _state.copyWith(
          runtime: EdgeMediaRuntimeState.fromApi(result.data),
          clearError: true,
        ),
      );
      eventLog.info(
        'Edge live capture ${enabled ? 'enabled' : 'disabled'}',
        tags: const ['media', 'edge'],
      );
      return;
    }
    _setState(_state.copyWith(errorMessage: _edgeOperationError(result)));
  }

  Future<void> startLiveKitPreview(AppConfig config, MediaCopy copy) async {
    if (_disposed) return;
    await refreshRuntime(config);
    if (!_state.runtime.canStartLive.allowed) {
      _setState(
        _state.copyWith(errorMessage: _state.runtime.canStartLive.reasonCode),
      );
      return;
    }
    await _liveKitSession.start(config, copy);
    await refreshRuntime(config);
  }

  Future<void> stopLiveKitPreview(AppConfig config, MediaCopy copy) async {
    if (_disposed) return;
    await _liveKitSession.stop(config, copy);
    await refreshRuntime(config);
  }

  Future<void> startBluetoothAudio(AppConfig config, String address) async {
    await _runBluetoothOperation(
      config,
      edgeEndpoint(
        id: 'edge.media_bluetooth.start',
        method: HttpVerb.post,
        path: EdgeEndpoints.bluetoothStart,
        label: 'Edge Bluetooth playback start',
        risk: EndpointRisk.control,
        optional: true,
      ),
      body: {'address': address},
      timeout: const Duration(seconds: 20),
      operationLabel: 'Bluetooth playback start',
    );
  }

  Future<void> stopBluetoothAudio(AppConfig config) async {
    await _runBluetoothOperation(
      config,
      edgeEndpoint(
        id: 'edge.media_bluetooth.stop',
        method: HttpVerb.post,
        path: EdgeEndpoints.bluetoothStop,
        label: 'Edge Bluetooth playback stop',
        risk: EndpointRisk.control,
        optional: true,
      ),
      timeout: const Duration(seconds: 12),
      operationLabel: 'Bluetooth playback stop',
    );
  }

  Future<void> _runBluetoothOperation(
    AppConfig config,
    EndpointSpec endpoint, {
    Object? body,
    required Duration timeout,
    required String operationLabel,
  }) async {
    if (_disposed || _state.bluetoothBusy) return;
    _setState(_state.copyWith(bluetoothBusy: true, clearError: true));
    try {
      final result = await httpClient.requestEndpoint(
        config,
        endpoint,
        body: body,
        timeout: timeout,
      );
      final succeeded = _operationSucceeded(result);
      if (!succeeded) {
        _logMediaOperationFailure(
          '$operationLabel failed',
          result,
          tags: const ['media', 'bluetooth'],
        );
      }
      if (_disposed) return;
      _setState(
        _state.copyWith(
          bluetoothBusy: false,
          errorMessage: succeeded ? null : _edgeOperationError(result),
          clearError: succeeded,
        ),
      );
      if (succeeded) {
        eventLog.info(
          '$operationLabel completed through Edge',
          tags: const ['media', 'bluetooth', 'edge'],
        );
        final data = _record(unwrapEnvelope(result.data));
        final expectedRevision = switch (data?['revision']) {
          int value => value,
          num value => value.toInt(),
          _ => 0,
        };
        await _fastReconcileRuntime(config, expectedRevision: expectedRevision);
      }
    } catch (error) {
      if (_disposed) return;
      eventLog.warn(
        '$operationLabel failed before Edge returned a response',
        tags: const ['media', 'bluetooth', 'edge'],
        details: {'error': error.toString()},
      );
      _setState(
        _state.copyWith(
          bluetoothBusy: false,
          errorMessage: 'edge_operation_failed',
        ),
      );
    }
  }

  Future<void> _fastReconcileRuntime(
    AppConfig config, {
    required int expectedRevision,
  }) async {
    for (var attempt = 0; attempt < 5 && !_disposed; attempt += 1) {
      await refreshRuntime(config, preserveError: true);
      if (_state.runtime.revision >= expectedRevision &&
          !_state.bluetoothBusy) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> setLiveKitAudioEnabled(bool enabled) {
    if (_disposed) return Future<void>.value();
    return _liveKitSession.setMicrophoneEnabled(enabled);
  }

  Future<void> setDesktopListenEnabled(AppConfig config, bool enabled) {
    if (_disposed) return Future<void>.value();
    return _liveKitSession.setDesktopListenEnabled(config, enabled);
  }

  Future<void> setVoiceDiagnosticsEnabled(
    AppConfig config,
    bool enabled, {
    String profile = 'baseline',
  }) {
    if (_disposed) return Future<void>.value();
    return _liveKitSession.setVoiceDiagnosticsEnabled(
      config,
      enabled,
      profile: profile,
    );
  }

  void setCaptureAudioEvidenceArmed(bool enabled) {
    if (_disposed) return;
    _liveKitSession.setCaptureAudioEvidenceArmed(enabled);
  }

  Future<void> startEchoProbe(AppConfig config) {
    if (_disposed) return Future<void>.value();
    return _liveKitSession.startEchoProbe(config);
  }

  Future<void> startPushToTalk(AppConfig config) {
    if (_disposed) return Future<void>.value();
    return _liveKitSession.startPtt(config);
  }

  Future<void> stopPushToTalk(AppConfig config) {
    if (_disposed) return Future<void>.value();
    return _liveKitSession.stopPtt(config);
  }

  void handleRouteChanged(
    DesktopRouteId route,
    MediaCopy copy, {
    AppConfig? config,
  }) {
    if (_disposed) return;
    if (route == DesktopRouteId.media) {
      if (config != null) startRuntimePolling(config);
    } else {
      stopRuntimePolling();
      if (config != null &&
          _liveKitSession.state.running &&
          !_state.runtime.recordingRunning) {
        unawaited(_liveKitSession.stop(config, copy));
      }
    }
    if (route == DesktopRouteId.media && _state.tab == MediaTab.camera) {
      unawaited(ensureLiveKitRuntimeChecked(copy));
    }
  }

  void _setState(MediaState state) {
    _state = state;
    if (!_disposed) notifyListeners();
  }

  void _setEdgeUnavailable(EdgeMediaRuntimeState previous, String diagnostic) {
    const publicError = 'edge_service_unavailable';
    _setState(
      _state.copyWith(
        runtime: EdgeMediaRuntimeState.unavailable(publicError),
        // Service availability is already represented by runtime and the
        // global backend switch. It is not a failed media operation when the
        // user intentionally turned the computer backend off.
        clearError: true,
      ),
    );
    if (previous.available || previous.errorMessage != publicError) {
      eventLog.warn(
        'Edge media runtime is unavailable',
        tags: const ['media', 'edge'],
        details: {'diagnostic': diagnostic},
      );
    }
  }

  void _handleRuntimeFailure(
    EdgeMediaRuntimeState previous,
    String diagnostic,
  ) {
    _runtimeRefreshFailures += 1;
    if (previous.available && _runtimeRefreshFailures < 3) {
      eventLog.warn(
        'Edge media status refresh delayed; keeping the last unified snapshot',
        tags: const ['media', 'edge'],
        details: {
          'diagnostic': diagnostic,
          'consecutiveFailures': _runtimeRefreshFailures,
        },
      );
      return;
    }
    _setEdgeUnavailable(previous, diagnostic);
  }

  @override
  void dispose() {
    _disposed = true;
    stopRuntimePolling();
    unawaited(_liveKitSession.dispose());
    super.dispose();
  }

  Future<_LibraryRefreshResults?> _refreshLibrarySummary(
    AppConfig config, {
    required List<String> tags,
  }) async {
    final statusSpec = edgeEndpoint(
      id: 'edge.media_library_status',
      method: HttpVerb.get,
      path: EdgeEndpoints.mediaLibraryStatus,
      label: 'Edge media library status',
      risk: EndpointRisk.read,
      optional: true,
    );
    final filesSpec = edgeEndpoint(
      id: 'edge.media_library_files',
      method: HttpVerb.get,
      path: EdgeEndpoints.mediaLibraryFiles,
      label: 'Edge media library files',
      risk: EndpointRisk.read,
      optional: true,
    );
    final results = await Future.wait([
      httpClient.requestEndpoint(
        config,
        statusSpec,
        timeout: const Duration(seconds: 5),
      ),
      httpClient.requestEndpoint(
        config,
        filesSpec,
        timeout: const Duration(seconds: 7),
      ),
    ]);
    final failures = results
        .where((result) => !result.ok || _envelopeFailed(result.data))
        .toList();
    if (failures.isNotEmpty) {
      eventLog.warn(
        'Media library refresh after operation failed: ${failures.map((result) => _envelopeErrorLabel(result.data, fallback: result.error)).join(', ')}',
        tags: tags,
        details: {
          'failures': [
            for (final result in failures) _operationDetails(result),
          ],
        },
      );
    }
    return _LibraryRefreshResults(status: results[0], files: results[1]);
  }

  void _logMediaOperationFailure(
    String label,
    ApiResult<Object?> result, {
    required List<String> tags,
  }) {
    final error = _envelopeErrorMap(result.data);
    eventLog.warn(
      '$label: ${_envelopeErrorLabel(result.data, fallback: result.error)}',
      tags: tags,
      details: {
        ..._operationDetails(result),
        if (error['code'] != null) 'errorCode': error['code'],
      },
    );
  }
}

String _edgeOperationError(ApiResult<Object?> result) {
  return _envelopeErrorLabel(
    result.data,
    fallback: result.error ?? 'edge_operation_failed',
  );
}

bool _envelopeFailed(Object? value) {
  final record = _record(value);
  final ok = record?['ok'];
  return ok == false;
}

bool _isRecordingEmptyFile(ApiResult<Object?> result) {
  final label = _operationError(result)?.toLowerCase() ?? '';
  return label.contains('media_recording_empty_file');
}

String? _operationError(ApiResult<Object?> result) {
  final operation = AgentOperationStatus.fromEnvelope(result.data);
  if (operation != null) {
    return operation.failed ? operation.errorLabel : null;
  }
  if (result.ok && !_envelopeFailed(result.data)) return null;
  return _envelopeErrorLabel(result.data, fallback: result.error);
}

bool _operationSucceeded(ApiResult<Object?> result) {
  if (!result.ok || _envelopeFailed(result.data)) return false;
  final operation = AgentOperationStatus.fromEnvelope(result.data);
  return operation == null || operation.succeeded;
}

String _envelopeErrorLabel(Object? value, {String? fallback}) {
  final error = _envelopeErrorMap(value);
  final code = error['code']?.toString();
  final message = error['message']?.toString();
  if (code != null &&
      code.isNotEmpty &&
      message != null &&
      message.isNotEmpty) {
    return '$code: $message';
  }
  if (message != null && message.isNotEmpty) return message;
  if (code != null && code.isNotEmpty) return code;
  return fallback ?? 'unknown';
}

Map<String, Object?> _envelopeErrorMap(Object? value) {
  final record = _record(value);
  final error = _record(record?['error']);
  if (error != null) return error;
  final detail = _record(record?['detail']);
  if (detail != null) return detail;
  return const <String, Object?>{};
}

Map<String, Object?> _operationDetails(ApiResult<Object?> result) {
  final operation = AgentOperationStatus.fromEnvelope(result.data);
  return {
    'status': result.status,
    'error': result.error,
    'latencyMs': result.latencyMs,
    'envelopeError': _envelopeErrorMap(result.data),
    if (operation != null) ...{
      'operationId': operation.operationId,
      'operationKind': operation.kind,
      'operationStatus': operation.status,
      'operationError': operation.error,
    },
  };
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

class _LibraryRefreshResults {
  const _LibraryRefreshResults({required this.status, required this.files});

  final ApiResult<Object?> status;
  final ApiResult<Object?> files;
}
