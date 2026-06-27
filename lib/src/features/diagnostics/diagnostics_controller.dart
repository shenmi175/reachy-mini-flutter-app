import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/endpoints/endpoint_catalog.dart';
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
    final query = _state.eventQuery.trim().toLowerCase();
    return events
        .where((entry) {
          if (_state.eventFilter != EventLogFilter.all &&
              entry.level.name != _state.eventFilter.name) {
            return false;
          }
          if (query.isEmpty) return true;
          final haystack = '${entry.message} ${entry.tags.join(' ')}'
              .toLowerCase();
          return haystack.contains(query);
        })
        .toList(growable: false);
  }

  Future<void> copyVisibleEvents(List<EventLogEntry> events) async {
    await Clipboard.setData(ClipboardData(text: _eventsText(events)));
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
    await file.writeAsString(_eventsText(events));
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
  return readEndpointCatalog
      .map((spec) {
        final result = snapshot?.result(spec.id);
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
      .toList(growable: false);
}

ApiResult<Object?>? selectedRawResult(
  MonitoringSnapshot? snapshot,
  String endpointId,
) {
  return snapshot?.result(endpointId);
}

String compactJson(Object? value, {int maxChars = 2200}) {
  if (value == null) return '';
  Object? normalized = value;
  if (value is ApiResult<Object?>) {
    normalized = value.data ?? value.error ?? value.text;
  }
  String text;
  try {
    text = const JsonEncoder.withIndent('  ').convert(normalized);
  } catch (_) {
    text = normalized.toString();
  }
  if (text.length <= maxChars) return text;
  return '${text.substring(0, maxChars)}\n...';
}

String _eventsText(List<EventLogEntry> events) {
  return events
      .map((event) {
        final tags = event.tags.isEmpty ? '' : ' [${event.tags.join(',')}]';
        return '${event.timestamp.toIso8601String()} ${event.level.name.toUpperCase()}$tags ${event.message}';
      })
      .join('\n');
}

String? _resultDetail(ApiResult<Object?>? result) {
  if (result == null) return null;
  if (result.ignored) return result.ignoredReason ?? 'ignored';
  if (result.ok) return 'ok';
  return result.error ?? result.text ?? 'failed';
}
