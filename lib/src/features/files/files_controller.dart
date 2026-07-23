import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../features/media/media_models.dart';
import '../../services/endpoints/edge_catalog.dart';
import '../../services/endpoints/endpoint_spec.dart';
import '../../services/http/reachy_http_client.dart';

class FilesState {
  const FilesState({
    this.refreshing = false,
    this.status,
    this.files,
    this.busyItemId = '',
    this.error = '',
  });

  final bool refreshing;
  final ApiResult<Object?>? status;
  final ApiResult<Object?>? files;
  final String busyItemId;
  final String error;

  FilesState copyWith({
    bool? refreshing,
    ApiResult<Object?>? status,
    ApiResult<Object?>? files,
    String? busyItemId,
    String? error,
  }) => FilesState(
    refreshing: refreshing ?? this.refreshing,
    status: status ?? this.status,
    files: files ?? this.files,
    busyItemId: busyItemId ?? this.busyItemId,
    error: error ?? this.error,
  );
}

class FilesController extends ChangeNotifier {
  FilesController({required this.httpClient, required this.eventLog});

  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  FilesState _state = const FilesState();
  bool _disposed = false;

  FilesState get state => _state;

  Future<void> refresh(AppConfig config) async {
    if (_disposed || _state.refreshing) return;
    _setState(_state.copyWith(refreshing: true, error: ''));
    final results = await Future.wait([
      httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.files.library_status',
          method: HttpVerb.get,
          path: EdgeEndpoints.mediaLibraryStatus,
          label: 'Edge media library status',
          risk: EndpointRisk.read,
          optional: true,
        ),
        timeout: const Duration(seconds: 5),
      ),
      httpClient.requestEndpoint(
        config,
        edgeEndpoint(
          id: 'edge.files.library_files',
          method: HttpVerb.get,
          path: EdgeEndpoints.mediaLibraryFiles,
          label: 'Edge media library files',
          risk: EndpointRisk.read,
          optional: true,
        ),
        timeout: const Duration(seconds: 7),
      ),
    ]);
    if (_disposed) return;
    final error = results
        .where((result) => !result.ok)
        .map((result) => result.error ?? 'HTTP ${result.status}')
        .join(', ');
    _setState(
      _state.copyWith(
        refreshing: false,
        status: results[0],
        files: results[1],
        error: error,
      ),
    );
  }

  Future<void> archive(AppConfig config, MediaLibraryItem item) {
    return _mutate(config, item, archive: true);
  }

  Future<void> delete(AppConfig config, MediaLibraryItem item) {
    return _mutate(config, item, archive: false);
  }

  Future<void> _mutate(
    AppConfig config,
    MediaLibraryItem item, {
    required bool archive,
  }) async {
    if (_disposed || _state.busyItemId.isNotEmpty) return;
    _setState(_state.copyWith(busyItemId: item.id, error: ''));
    final result = await httpClient.requestEndpoint(
      config,
      EndpointSpec(
        id: 'edge.files.library_${archive ? 'archive' : 'delete'}.${item.id}',
        source: EndpointSource.edge,
        method: archive ? HttpVerb.post : HttpVerb.delete,
        path: archive
            ? EdgeEndpoints.mediaLibraryArchive(item.id)
            : EdgeEndpoints.mediaLibraryDelete(item.id),
        label: archive ? 'Archive media file' : 'Delete media file',
        group: 'Files',
        risk: EndpointRisk.control,
        poll: PollKind.manual,
        optional: true,
      ),
      timeout: const Duration(seconds: 12),
    );
    if (_disposed) return;
    if (!result.ok || _envelopeFailed(result.data)) {
      final message = _errorLabel(result);
      eventLog.warn(
        'File ${archive ? 'archive' : 'delete'} failed: $message',
        tags: const ['files', 'library'],
        details: {'id': item.id, 'path': item.relativePath},
      );
      _setState(_state.copyWith(busyItemId: '', error: message));
      return;
    }
    eventLog.info(
      'File ${archive ? 'archived' : 'deleted'}',
      tags: const ['files', 'library'],
      details: {'id': item.id, 'path': item.relativePath},
    );
    _setState(_state.copyWith(busyItemId: ''));
    await refresh(config);
  }

  void _setState(FilesState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

bool _envelopeFailed(Object? value) {
  if (value is! Map) return false;
  return value['ok'] == false;
}

String _errorLabel(ApiResult<Object?> result) {
  if (result.data case final Map value) {
    final error = value['error'];
    if (error is Map) {
      return error['message']?.toString() ??
          error['code']?.toString() ??
          'unknown';
    }
  }
  return result.error ?? 'unknown';
}
