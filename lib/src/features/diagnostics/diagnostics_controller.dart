import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/endpoints/endpoint_catalog.dart';
import '../../services/monitoring/agent_snapshot_view.dart';
import '../../services/monitoring/monitoring_snapshot.dart';

enum DiagnosticsTab { health, interfaces, raw, logs }

enum EventLogFilter { all, info, warn, error }

class DiagnosticsState {
  const DiagnosticsState({
    this.tab = DiagnosticsTab.health,
    this.selectedRawId = 'agent.snapshot',
    this.eventFilter = EventLogFilter.all,
    this.eventQuery = '',
    this.actionMessage,
  });

  final DiagnosticsTab tab;
  final String selectedRawId;
  final EventLogFilter eventFilter;
  final String eventQuery;
  final String? actionMessage;

  DiagnosticsState copyWith({
    DiagnosticsTab? tab,
    String? selectedRawId,
    EventLogFilter? eventFilter,
    String? eventQuery,
    String? actionMessage,
    bool clearActionMessage = false,
  }) {
    return DiagnosticsState(
      tab: tab ?? this.tab,
      selectedRawId: selectedRawId ?? this.selectedRawId,
      eventFilter: eventFilter ?? this.eventFilter,
      eventQuery: eventQuery ?? this.eventQuery,
      actionMessage: clearActionMessage
          ? null
          : actionMessage ?? this.actionMessage,
    );
  }
}

class EndpointChecklistRow {
  const EndpointChecklistRow({
    required this.id,
    required this.label,
    required this.source,
    this.ok,
    this.status,
    this.latencyMs,
    this.detail,
  });

  final String id;
  final String label;
  final EndpointSource source;
  final bool? ok;
  final int? status;
  final int? latencyMs;
  final String? detail;
}

class MediaPipelineRow {
  const MediaPipelineRow({
    required this.id,
    required this.state,
    required this.required,
    this.updatedAt,
    this.evidence = const <String, Object?>{},
  });

  final String id;
  final String state;
  final bool required;
  final String? updatedAt;
  final Map<String, Object?> evidence;
}

class DiagnosticIssueView {
  const DiagnosticIssueView({
    required this.severity,
    required this.code,
    required this.component,
    required this.stage,
    required this.summary,
    this.detail,
    this.firstSeenAt,
    this.lastSeenAt,
    this.consecutiveFailures = 0,
    this.blockingCapabilities = const <String>[],
    this.remediation,
  });

  final String severity;
  final String code;
  final String component;
  final String stage;
  final String summary;
  final String? detail;
  final String? firstSeenAt;
  final String? lastSeenAt;
  final int consecutiveFailures;
  final List<String> blockingCapabilities;
  final String? remediation;
}

class DiagnosticsController extends ChangeNotifier {
  DiagnosticsController({required this.eventLog});

  final EventLogController eventLog;
  DiagnosticsState _state = const DiagnosticsState();

  DiagnosticsState get state => _state;

  void setTab(DiagnosticsTab tab) {
    _setState(_state.copyWith(tab: tab, clearActionMessage: true));
  }

  void setSelectedRawId(String id) {
    _setState(_state.copyWith(selectedRawId: id, clearActionMessage: true));
  }

  void setEventFilter(EventLogFilter filter) {
    _setState(_state.copyWith(eventFilter: filter, clearActionMessage: true));
  }

  void setEventQuery(String query) {
    _setState(_state.copyWith(eventQuery: query, clearActionMessage: true));
  }

  List<EventLogEntry> visibleEvents(List<EventLogEntry> events) {
    final level = switch (_state.eventFilter) {
      EventLogFilter.all => null,
      EventLogFilter.info => EventLogLevel.info,
      EventLogFilter.warn => EventLogLevel.warn,
      EventLogFilter.error => EventLogLevel.error,
    };
    return filterEventEntries(events, level: level, query: _state.eventQuery);
  }

  Future<void> copyVisibleEvents(List<EventLogEntry> events) async {
    await Clipboard.setData(ClipboardData(text: eventLog.exportText(events)));
    _setState(_state.copyWith(actionMessage: 'copied'));
  }

  Future<File> exportVisibleEvents(List<EventLogEntry> events) async {
    final root = Platform.environment['LOCALAPPDATA'];
    final directory = Directory(
      root == null || root.isEmpty
          ? 'ReachyMiniControl/logs'
          : '$root\\ReachyMiniControl\\logs',
    );
    await directory.create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final file = File('${directory.path}\\reachy-mini-$stamp.log');
    await file.writeAsString(eventLog.exportText(events));
    _setState(_state.copyWith(actionMessage: file.path));
    return file;
  }

  void clearEvents() {
    eventLog.clear();
    _setState(_state.copyWith(actionMessage: 'cleared'));
  }

  void _setState(DiagnosticsState state) {
    _state = state;
    notifyListeners();
  }
}

List<EndpointChecklistRow> endpointChecklistRows(MonitoringSnapshot? snapshot) {
  if (snapshot == null) return const [];
  final rows = readEndpointCatalog
      .where((spec) => snapshot.results.containsKey(spec.id))
      .map((spec) {
        final result = snapshot.result(spec.id);
        return EndpointChecklistRow(
          id: spec.id,
          label: spec.label,
          source: spec.source,
          ok: result?.ok,
          status: result?.status,
          latencyMs: result?.latencyMs,
          detail: _resultDetail(result),
        );
      })
      .toList();
  for (final stage in mediaPipelineRows(snapshot)) {
    final ok = switch (stage.state.toLowerCase()) {
      'ready' || 'online' || 'connected' || 'published' || 'live' => true,
      'failed' || 'offline' || 'missing' || 'timeout' => false,
      _ => null,
    };
    rows.add(
      EndpointChecklistRow(
        id: 'media.${stage.id}',
        label: stage.id,
        source: EndpointSource.edge,
        ok: ok,
        detail: compactJson(stage.evidence, maxChars: 320),
      ),
    );
  }
  return rows;
}

List<MediaPipelineRow> mediaPipelineRows(MonitoringSnapshot? snapshot) {
  final edge = _record(snapshot?.result('edge.status')?.data);
  final media = _record(edge?['media']);
  final values = media?['pipeline'];
  if (values is! List) return const <MediaPipelineRow>[];
  return values
      .map(_record)
      .whereType<Map<String, Object?>>()
      .map((row) {
        return MediaPipelineRow(
          id: row['id']?.toString() ?? 'unknown',
          state: row['state']?.toString() ?? 'unknown',
          required: row['required'] == true,
          updatedAt: row['updatedAt']?.toString(),
          evidence: _record(row['evidence']) ?? const <String, Object?>{},
        );
      })
      .toList(growable: false);
}

List<DiagnosticIssueView> diagnosticIssues(MonitoringSnapshot? snapshot) {
  final edge = _record(snapshot?.result('edge.status')?.data);
  final values = edge?['issues'];
  if (values is! List) return const <DiagnosticIssueView>[];
  return values
      .map(_record)
      .whereType<Map<String, Object?>>()
      .map((row) {
        final capabilities = row['blockingCapabilities'];
        return DiagnosticIssueView(
          severity: row['severity']?.toString() ?? 'warning',
          code: row['code']?.toString() ?? 'unknown_error',
          component: row['component']?.toString() ?? 'unknown',
          stage: row['stage']?.toString() ?? 'unknown',
          summary:
              row['summary']?.toString() ?? row['code']?.toString() ?? 'Error',
          detail: row['detail']?.toString(),
          firstSeenAt: row['firstSeenAt']?.toString(),
          lastSeenAt: row['lastSeenAt']?.toString(),
          consecutiveFailures: _integer(row['consecutiveFailures']) ?? 0,
          blockingCapabilities: capabilities is List
              ? capabilities
                    .map((value) => value.toString())
                    .toList(growable: false)
              : const <String>[],
          remediation: row['remediation']?.toString(),
        );
      })
      .toList(growable: false);
}

List<EndpointChecklistRow> diagnosticComponentRows(
  MonitoringSnapshot? snapshot,
) {
  if (snapshot == null) return const <EndpointChecklistRow>[];
  final rows = <EndpointChecklistRow>[];
  final host = _record(snapshot.result('host.backend.controller')?.data);
  final components = _record(host?['components']);
  void addHost(String id, String label, String state, bool ok, Object? detail) {
    rows.add(
      EndpointChecklistRow(
        id: id,
        label: label,
        source: EndpointSource.edge,
        ok: ok,
        detail: detail == null
            ? state
            : '$state · ${compactJson(detail, maxChars: 240)}',
      ),
    );
  }

  final liveKitService = _record(components?['livekitService']);
  if (liveKitService != null) {
    final state = '${liveKitService['state'] ?? 'unknown'}';
    addHost(
      'host.livekitService',
      'Native LiveKit service',
      state,
      state == 'running',
      liveKitService,
    );
  }
  final liveKitRuntime = _record(components?['livekitRuntime']);
  if (liveKitRuntime != null) {
    addHost(
      'host.livekitRuntime',
      'Native LiveKit runtime',
      liveKitRuntime['ready'] == true ? 'ready' : 'offline',
      liveKitRuntime['ready'] == true,
      liveKitRuntime,
    );
  }
  final edgeRuntime = _record(components?['edgeRuntime']);
  if (edgeRuntime != null) {
    addHost(
      'host.edgeRuntime',
      'Edge runtime',
      edgeRuntime['ready'] == true ? 'ready' : 'offline',
      edgeRuntime['ready'] == true,
      edgeRuntime,
    );
  }

  final edge = _record(snapshot.result('edge.status')?.data);
  final media = _record(edge?['media']);
  final video = _record(media?['video']);
  final bridge = _record(video?['bridge']);
  if (bridge != null) {
    final failure = bridge['failureCode']?.toString();
    final running = bridge['running'] == true;
    addHost(
      'edge.mediaBridge',
      'Media bridge',
      failure == null || failure.isEmpty
          ? (running ? 'running' : 'idle')
          : 'failed',
      failure == null || failure.isEmpty,
      bridge,
    );
    final voice = _record(bridge['voice']);
    final pttState =
        voice?['state']?.toString() ??
        voice?['phase']?.toString() ??
        'idle';
    addHost(
      'edge.ptt',
      'Push-to-talk',
      pttState,
      !const {'failed', 'error', 'faulted'}.contains(pttState.toLowerCase()),
      {'state': pttState},
    );
  }
  final recording = _record(media?['recording']);
  if (recording != null) {
    final state =
        recording['state']?.toString() ??
        (recording['running'] == true ? 'recording' : 'idle');
    addHost(
      'edge.recording',
      'Local recording',
      state,
      !const {'failed', 'error', 'faulted'}.contains(state.toLowerCase()),
      recording,
    );
  }
  return rows;
}

List<String> diagnosticRawIds(MonitoringSnapshot? snapshot) {
  if (snapshot == null) return const <String>[];
  final ids = <String>{
    ...readEndpointCatalog
        .where((spec) => snapshot.results.containsKey(spec.id))
        .map((spec) => spec.id),
    if (snapshot.results.containsKey('edge.status')) 'edge.status',
    if (snapshot.results.containsKey('host.backend.controller'))
      'host.backend.controller',
  };
  final edge = _record(snapshot.result('edge.status')?.data);
  final media = _record(edge?['media']);
  final video = _record(media?['video']);
  if (video?['bridge'] != null) ids.add('edge.media.bridge');
  if (edge?['host'] != null) ids.add('host.backend.controller');
  return ids.toList(growable: false);
}

ApiResult<Object?>? selectedRawResult(
  MonitoringSnapshot? snapshot,
  String endpointId,
) {
  final direct = snapshot?.result(endpointId);
  if (direct != null) return direct;
  final edgeResult = snapshot?.result('edge.status');
  final edge = _record(edgeResult?.data);
  final nested = switch (endpointId) {
    'edge.media.bridge' =>
      _record(_record(_record(edge?['media'])?['video'])?['bridge']),
    'host.backend.controller' => edge?['host'],
    _ => null,
  };
  if (nested == null || edgeResult == null) return null;
  return ApiResult<Object?>(
    ok: edgeResult.ok,
    status: edgeResult.status,
    latencyMs: edgeResult.latencyMs,
    timestamp: edgeResult.timestamp,
    data: nested,
    error: edgeResult.error,
  );
}

String compactJson(Object? value, {int maxChars = 2200}) {
  if (value == null) return '';
  Object? normalized = value;
  if (value is ApiResult<Object?>) {
    normalized = value.data ?? value.error ?? value.text;
  }
  normalized = _jsonValue(normalized);
  String text;
  try {
    text = const JsonEncoder.withIndent('  ').convert(normalized);
  } catch (_) {
    text = normalized.toString();
  }
  if (text.length <= maxChars) return text;
  return '${text.substring(0, maxChars)}\n...';
}

Object? _jsonValue(Object? value) {
  if (value is AgentSnapshotView) return _jsonValue(value.raw);
  if (value is DateTime) return value.toIso8601String();
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), _jsonValue(item)));
  }
  if (value is Iterable) return value.map(_jsonValue).toList(growable: false);
  if (value == null || value is num || value is bool || value is String) {
    return value;
  }
  return <String, Object?>{
    'type': value.runtimeType.toString(),
    'value': value.toString(),
  };
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

int? _integer(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '');
}

String? _resultDetail(ApiResult<Object?>? result) {
  if (result == null) return null;
  if (result.ignored) return result.ignoredReason ?? 'ignored';
  if (result.ok) return 'ok';
  return result.error ?? result.text ?? 'failed';
}
