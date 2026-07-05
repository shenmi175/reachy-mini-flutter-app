import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../app/app_copy.dart';
import '../../app/route_registry.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/commands/reachy_command_client.dart';
import '../../services/endpoints/endpoint_catalog.dart';
import '../../services/http/reachy_http_client.dart';
import '../../services/operations/agent_operation.dart';
import '../../services/operations/agent_operation_coordinator.dart';
import '../../services/webrtc/reachy_webrtc_runtime.dart';
import '../../services/websocket/app_websocket_transport.dart';
import 'daemon_webrtc_session_controller.dart';
import 'media_models.dart';

class MediaState {
  const MediaState({
    required this.tab,
    required this.refreshing,
    required this.webRtc,
    this.libraryStatus,
    this.libraryFiles,
    this.cameraCapture,
    this.recordingStatus,
    this.streamQuality,
    this.lastUpdated,
    this.errorMessage,
    this.capturing = false,
    this.recordingBusy = false,
    this.qualityRefreshing = false,
    this.libraryActionBusyId,
    this.libraryActionBusyLabel,
  });

  factory MediaState.initial() {
    return MediaState(
      tab: MediaTab.camera,
      refreshing: false,
      webRtc: DaemonWebRtcSessionState.initial(),
    );
  }

  final MediaTab tab;
  final bool refreshing;
  final DaemonWebRtcSessionState webRtc;
  final ApiResult<Object?>? libraryStatus;
  final ApiResult<Object?>? libraryFiles;
  final ApiResult<Object?>? cameraCapture;
  final ApiResult<Object?>? recordingStatus;
  final ApiResult<Object?>? streamQuality;
  final DateTime? lastUpdated;
  final String? errorMessage;
  final bool capturing;
  final bool recordingBusy;
  final bool qualityRefreshing;
  final String? libraryActionBusyId;
  final String? libraryActionBusyLabel;

  MediaState copyWith({
    MediaTab? tab,
    bool? refreshing,
    DaemonWebRtcSessionState? webRtc,
    ApiResult<Object?>? libraryStatus,
    ApiResult<Object?>? libraryFiles,
    ApiResult<Object?>? cameraCapture,
    ApiResult<Object?>? recordingStatus,
    ApiResult<Object?>? streamQuality,
    DateTime? lastUpdated,
    String? errorMessage,
    bool? capturing,
    bool? recordingBusy,
    bool? qualityRefreshing,
    String? libraryActionBusyId,
    String? libraryActionBusyLabel,
    bool clearError = false,
    bool clearLibraryActionBusy = false,
  }) {
    return MediaState(
      tab: tab ?? this.tab,
      refreshing: refreshing ?? this.refreshing,
      webRtc: webRtc ?? this.webRtc,
      libraryStatus: libraryStatus ?? this.libraryStatus,
      libraryFiles: libraryFiles ?? this.libraryFiles,
      cameraCapture: cameraCapture ?? this.cameraCapture,
      recordingStatus: recordingStatus ?? this.recordingStatus,
      streamQuality: streamQuality ?? this.streamQuality,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      capturing: capturing ?? this.capturing,
      recordingBusy: recordingBusy ?? this.recordingBusy,
      qualityRefreshing: qualityRefreshing ?? this.qualityRefreshing,
      libraryActionBusyId: clearLibraryActionBusy
          ? null
          : libraryActionBusyId ?? this.libraryActionBusyId,
      libraryActionBusyLabel: clearLibraryActionBusy
          ? null
          : libraryActionBusyLabel ?? this.libraryActionBusyLabel,
    );
  }
}

class MediaController extends ChangeNotifier {
  MediaController({
    required this.httpClient,
    required ReachyCommandClient commandClient,
    required this.eventLog,
    required ReachyWebRtcRuntime webRtcRuntime,
    required AppWebSocketTransport webSocketTransport,
    AgentOperationCoordinator? operationCoordinator,
  }) {
    this.operationCoordinator =
        operationCoordinator ??
        AgentOperationCoordinator(httpClient: httpClient, eventLog: eventLog);
    _webRtcSession = DaemonWebRtcSessionController(
      runtime: webRtcRuntime,
      transport: webSocketTransport,
      commandClient: commandClient,
      eventLog: eventLog,
      onStateChanged: (webRtc) {
        if (_disposed) return;
        _setState(_state.copyWith(webRtc: webRtc));
      },
    );
  }

  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  late final AgentOperationCoordinator operationCoordinator;
  late final DaemonWebRtcSessionController _webRtcSession;
  bool _disposed = false;
  MediaState _state = MediaState.initial();

  MediaState get state => _state;

  void setTab(MediaTab tab, [MediaCopy? copy]) {
    if (_disposed || tab == _state.tab) return;
    _setState(_state.copyWith(tab: tab));
    if (tab == MediaTab.camera) {
      if (copy != null) unawaited(ensureWebRtcRuntimeChecked(copy));
    }
  }

  Future<void> refresh(AppConfig config) async {
    if (_disposed || _state.refreshing) return;
    _setState(_state.copyWith(refreshing: true, clearError: true));
    try {
      final statusSpec = endpointById('agent.media_library_status');
      final filesSpec = endpointById('agent.media_library_files');
      final recordingSpec = endpointById('agent.media_recordings_status');
      final qualitySpec = endpointById('agent.media_stream_quality');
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
        httpClient.requestEndpoint(
          config,
          recordingSpec,
          timeout: const Duration(seconds: 5),
        ),
        httpClient.requestEndpoint(
          config,
          qualitySpec,
          timeout: const Duration(seconds: 5),
        ),
      ]);
      if (_disposed) return;
      final failures = results.where((result) => !result.ok).toList();
      final envelopeFailures = results
          .where((result) => result.ok && _envelopeFailed(result.data))
          .toList();
      if (failures.isEmpty) {
        eventLog.info(
          'Media read-only refresh completed',
          tags: const ['media'],
          details: {
            'libraryStatusLatencyMs': results[0].latencyMs,
            'libraryFilesLatencyMs': results[1].latencyMs,
            'recordingStatusLatencyMs': results[2].latencyMs,
            'streamQualityLatencyMs': results[3].latencyMs,
          },
        );
      } else {
        eventLog.warn(
          'Media refresh degraded: ${failures.map((result) => result.error ?? result.status ?? 'unknown').join(', ')}',
          tags: const ['media'],
          details: {
            'failures': [
              for (final result in failures)
                {
                  'status': result.status,
                  'error': result.error,
                  'latencyMs': result.latencyMs,
                },
            ],
          },
        );
      }
      if (envelopeFailures.isNotEmpty) {
        eventLog.warn(
          'Media backend reported hard errors: ${envelopeFailures.map((result) => _envelopeErrorLabel(result.data)).join(', ')}',
          tags: const ['media'],
          details: {
            'failures': [
              for (final result in envelopeFailures)
                _envelopeErrorMap(result.data),
            ],
          },
        );
      }
      _setState(
        _state.copyWith(
          refreshing: false,
          libraryStatus: results[0],
          libraryFiles: results[1],
          recordingStatus: results[2],
          streamQuality: results[3],
          lastUpdated: DateTime.now(),
          errorMessage: failures.isEmpty
              ? null
              : failures
                    .map((result) => result.error ?? 'HTTP ${result.status}')
                    .join(', '),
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
    final spec = endpointById('agent.media_camera_capture');
    final result = await httpClient.requestEndpoint(
      config,
      spec,
      timeout: const Duration(seconds: 12),
    );
    final resolved = await _resolveOperation(
      config,
      result,
      label: 'Media capture',
      timeout: const Duration(seconds: 30),
      tags: const ['media', 'capture'],
    );
    if (_disposed) return;
    final libraryResults = _operationSucceeded(resolved)
        ? await _refreshLibrarySummary(config, tags: const ['media', 'capture'])
        : null;
    if (_disposed) return;
    _setState(
      _state.copyWith(
        capturing: false,
        cameraCapture: resolved,
        libraryStatus: libraryResults?.status ?? _state.libraryStatus,
        libraryFiles: libraryResults?.files ?? _state.libraryFiles,
        errorMessage: _operationError(resolved),
      ),
    );
  }

  Future<void> startRecording(AppConfig config, MediaCopy copy) async {
    if (_disposed || _state.recordingBusy) return;
    _setState(_state.copyWith(recordingBusy: true, clearError: true));
    final spec = endpointById('agent.media_recordings_start');
    final result = await httpClient.requestEndpoint(
      config,
      spec,
      body: {'capturedAt': DateTime.now().toIso8601String()},
      timeout: const Duration(seconds: 12),
    );
    final resolved = await _resolveOperation(
      config,
      result,
      label: 'Media recording start',
      timeout: const Duration(seconds: 30),
      tags: const ['media', 'recording'],
    );
    if (_disposed) return;
    ApiResult<Object?> recordingStatus = resolved;
    if (_operationSucceeded(resolved)) {
      final statusResult = await httpClient.requestEndpoint(
        config,
        endpointById('agent.media_recordings_status'),
        timeout: const Duration(seconds: 5),
      );
      if (!_disposed &&
          statusResult.ok &&
          !_envelopeFailed(statusResult.data)) {
        recordingStatus = statusResult;
      } else if (!_disposed) {
        eventLog.warn(
          'Media recording status refresh failed after start: ${_envelopeErrorLabel(statusResult.data, fallback: statusResult.error)}',
          tags: const ['media', 'recording'],
          details: _operationDetails(statusResult),
        );
      }
    }
    if (_disposed) return;
    _setState(
      _state.copyWith(
        recordingBusy: false,
        recordingStatus: recordingStatus,
        errorMessage: _operationError(resolved),
      ),
    );
  }

  Future<void> stopRecording(AppConfig config, MediaCopy copy) async {
    if (_disposed || _state.recordingBusy) return;
    _setState(_state.copyWith(recordingBusy: true, clearError: true));
    final spec = endpointById('agent.media_recordings_stop');
    final result = await httpClient.requestEndpoint(
      config,
      spec,
      timeout: const Duration(seconds: 12),
    );
    final resolved = await _resolveOperation(
      config,
      result,
      label: 'Media recording stop',
      timeout: const Duration(seconds: 60),
      tags: const ['media', 'recording'],
    );
    if (_disposed) return;
    _LibraryRefreshResults? libraryResults;
    ApiResult<Object?> recordingStatus = resolved;
    final emptyRecording = _isRecordingEmptyFile(resolved);
    if (_operationSucceeded(resolved) || emptyRecording) {
      libraryResults = await _refreshLibrarySummary(
        config,
        tags: const ['media', 'recording'],
      );
    }
    if (emptyRecording && !_disposed) {
      final statusResult = await httpClient.requestEndpoint(
        config,
        endpointById('agent.media_recordings_status'),
        timeout: const Duration(seconds: 5),
      );
      if (statusResult.ok && !_envelopeFailed(statusResult.data)) {
        recordingStatus = statusResult;
      } else {
        eventLog.warn(
          'Media recording status refresh failed after empty recording: ${_envelopeErrorLabel(statusResult.data, fallback: statusResult.error)}',
          tags: const ['media', 'recording'],
          details: _operationDetails(statusResult),
        );
      }
    }
    if (_disposed) return;
    _setState(
      _state.copyWith(
        recordingBusy: false,
        recordingStatus: recordingStatus,
        libraryStatus: libraryResults?.status ?? _state.libraryStatus,
        libraryFiles: libraryResults?.files ?? _state.libraryFiles,
        errorMessage: _operationError(resolved),
      ),
    );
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
        id: 'agent.media_library_archive.${item.id}',
        source: EndpointSource.agent,
        method: HttpVerb.post,
        path: AgentEndpoints.mediaLibraryArchive(item.id),
        label: 'Media library archive',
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
        id: 'agent.media_library_delete.${item.id}',
        source: EndpointSource.agent,
        method: HttpVerb.delete,
        path: AgentEndpoints.mediaLibraryDelete(item.id),
        label: 'Media library delete',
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

  Future<void> refreshStreamQuality(AppConfig config) async {
    if (_disposed || _state.qualityRefreshing) return;
    _setState(_state.copyWith(qualityRefreshing: true));
    final spec = endpointById('agent.media_stream_quality');
    final result = await httpClient.requestEndpoint(
      config,
      spec,
      timeout: const Duration(seconds: 5),
    );
    if (_disposed) return;
    if (_envelopeFailed(result.data) || !result.ok) {
      eventLog.warn(
        'Media quality metrics unavailable: ${_envelopeErrorLabel(result.data, fallback: result.error)}',
        tags: const ['media', 'quality'],
        details: _operationDetails(result),
      );
    }
    _setState(
      _state.copyWith(
        qualityRefreshing: false,
        streamQuality: result,
        errorMessage: _operationError(result),
      ),
    );
  }

  Future<void> ensureWebRtcRuntimeChecked(MediaCopy copy) {
    return _webRtcSession.probe(copy);
  }

  Future<void> startDaemonWebRtc(AppConfig config, MediaCopy copy) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.start(config, copy);
  }

  Future<void> stopDaemonWebRtc(MediaCopy copy) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.stop(copy);
  }

  Future<void> setWebRtcAudioMode(
    AppConfig config,
    WebRtcAudioMode mode,
    MediaCopy copy,
  ) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.setAudioMode(config, mode, copy);
  }

  Future<void> setPushToTalkActive(
    AppConfig config,
    bool active,
    MediaCopy copy,
  ) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.setPushToTalkActive(config, active, copy);
  }

  Future<void> setRemoteAudioMuted(bool muted, MediaCopy copy) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.setRemoteAudioMuted(muted, copy);
  }

  Future<void> prepareBluetoothAudioPlayback(AppConfig config, MediaCopy copy) {
    if (_disposed) return Future<void>.value();
    return _webRtcSession.prepareBluetoothAudioPlayback(config, copy);
  }

  void handleRouteChanged(DesktopRouteId route, MediaCopy copy) {
    if (_disposed) return;
    if (route == DesktopRouteId.media && _state.tab == MediaTab.camera) {
      unawaited(ensureWebRtcRuntimeChecked(copy));
    }
  }

  void _setState(MediaState state) {
    _state = state;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_webRtcSession.dispose());
    super.dispose();
  }

  Future<ApiResult<Object?>> _resolveOperation(
    AppConfig config,
    ApiResult<Object?> result, {
    required String label,
    required Duration timeout,
    required List<String> tags,
  }) async {
    final outcome = await operationCoordinator.resolve(
      config: config,
      initialResponse: result,
      timeout: timeout,
      label: label,
      tags: tags,
    );
    return outcome.response;
  }

  Future<_LibraryRefreshResults?> _refreshLibrarySummary(
    AppConfig config, {
    required List<String> tags,
  }) async {
    final statusSpec = endpointById('agent.media_library_status');
    final filesSpec = endpointById('agent.media_library_files');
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
