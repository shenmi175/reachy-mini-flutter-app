import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../services/endpoints/endpoint_spec.dart';
import '../../services/http/reachy_http_client.dart';
import 'event_log.dart';

const _machineLogsEndpoint = EndpointSpec(
  id: 'agent.logs.recent',
  source: EndpointSource.agent,
  method: HttpVerb.get,
  path: '/api/v2/logs/recent?limit=80',
  label: 'Machine logs',
  group: 'logs',
  risk: EndpointRisk.read,
  poll: PollKind.core,
  optional: true,
);

class MachineLogController extends ChangeNotifier {
  MachineLogController({
    required this.httpClient,
    EventLogController? eventLog,
    this.pollInterval = const Duration(seconds: 2),
    this.failureInterval = const Duration(seconds: 5),
  }) : eventLog = eventLog ?? EventLogController(maxEntries: 300);

  final ReachyHttpClient httpClient;
  final EventLogController eventLog;
  final Duration pollInterval;
  final Duration failureInterval;
  final Set<String> _seenServerIds = <String>{};
  Timer? _timer;
  AppConfig? _config;
  String? _sinceId;
  bool _polling = false;
  bool _enabled = false;
  String? _lastError;
  String? _lastSourceErrorSignature;

  List<EventLogEntry> get entries => eventLog.entries;

  void start(AppConfig config) {
    _enabled = true;
    _config = config;
    _timer?.cancel();
    _schedule(Duration.zero);
  }

  void stop() {
    _enabled = false;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh({AppConfig? config}) async {
    if (_polling || (!_enabled && config == null)) return;
    if (config != null) _config = config;
    final activeConfig = _config;
    if (activeConfig == null) return;
    _polling = true;
    try {
      final endpoint = _sinceId == null
          ? _machineLogsEndpoint
          : EndpointSpec(
              id: _machineLogsEndpoint.id,
              source: _machineLogsEndpoint.source,
              method: _machineLogsEndpoint.method,
              path:
                  '${_machineLogsEndpoint.path}&since_id=${Uri.encodeQueryComponent(_sinceId!)}',
              label: _machineLogsEndpoint.label,
              group: _machineLogsEndpoint.group,
              risk: _machineLogsEndpoint.risk,
              poll: _machineLogsEndpoint.poll,
              optional: _machineLogsEndpoint.optional,
              unsupportedStatuses: _machineLogsEndpoint.unsupportedStatuses,
            );
      final result = await httpClient.requestEndpoint(
        activeConfig,
        endpoint,
        timeout: const Duration(seconds: 3),
      );
      if (!result.ok) {
        _recordFailure(result.error ?? 'machine logs unavailable');
        return;
      }
      _lastError = null;
      var changed = false;
      final data = _record(result.data);
      final payload = _record(data?['data']) ?? data;
      _sinceId = payload?['nextSinceId']?.toString() ?? _sinceId;
      final rawEntries = payload?['entries'];
      if (rawEntries is Iterable) {
        for (final raw in rawEntries) {
          changed = _addMachineEntry(_record(raw)) || changed;
        }
      }
      final errors = payload?['errors'];
      if (errors is Iterable && errors.isNotEmpty) {
        final errorList = errors.toList();
        final signature = errorList.toString();
        if (_lastSourceErrorSignature != signature) {
          _lastSourceErrorSignature = signature;
          eventLog.warn(
            'Machine log source degraded',
            domain: EventLogDomain.machine,
            source: 'control-agent',
            category: 'logs',
            tags: const ['machine', 'logs'],
            details: {'errors': errorList},
          );
          changed = true;
        }
      } else {
        _lastSourceErrorSignature = null;
      }
      if (changed) notifyListeners();
    } finally {
      _polling = false;
      if (_enabled) {
        _schedule(_lastError == null ? pollInterval : failureInterval);
      }
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  void _schedule(Duration delay) {
    if (!_enabled) return;
    _timer?.cancel();
    _timer = Timer(delay, () {
      unawaited(refresh());
    });
  }

  bool _addMachineEntry(Map<String, Object?>? raw) {
    if (raw == null) return false;
    final serverId = raw['id']?.toString();
    if (serverId != null && !_seenServerIds.add(serverId)) return false;
    final level = _level(raw['level']);
    final source = _string(raw['source']);
    final category = _string(raw['category']);
    final tags = <String>['machine'];
    if (source != null) tags.add(source);
    if (category != null) tags.add(category);
    final details = _record(raw['details']) ?? const <String, Object?>{};
    final entryDetails = <String, Object?>{...details};
    if (serverId != null) entryDetails['serverId'] = serverId;
    eventLog.add(
      level,
      _string(raw['message']) ?? 'Machine log event',
      domain: EventLogDomain.machine,
      timestamp: _timestamp(raw['timestamp']),
      source: source,
      category: category,
      requestId: _string(raw['requestId']),
      commandId: _string(raw['commandId']),
      state: _string(raw['state']),
      parameters: _record(raw['parameters']) ?? const <String, Object?>{},
      tags: tags,
      details: entryDetails,
    );
    return true;
  }

  void _recordFailure(String error) {
    if (_lastError == error) return;
    _lastError = error;
    eventLog.warn(
      'Machine logs unavailable: $error',
      domain: EventLogDomain.machine,
      source: 'control-agent',
      category: 'logs',
      tags: const ['machine', 'logs'],
    );
    notifyListeners();
  }
}

EventLogLevel _level(Object? value) {
  return switch (value?.toString().toLowerCase()) {
    'error' => EventLogLevel.error,
    'warn' || 'warning' => EventLogLevel.warn,
    _ => EventLogLevel.info,
  };
}

DateTime? _timestamp(Object? value) {
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(value.round());
  }
  if (value is String) {
    return DateTime.tryParse(value);
  }
  return null;
}

String? _string(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}
