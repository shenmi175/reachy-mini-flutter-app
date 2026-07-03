import '../../core/result/api_result.dart';
import '../../services/monitoring/monitoring_snapshot.dart';

enum OverviewSummaryTone { good, warn, bad, idle, info }

class OverviewSummaryItem {
  const OverviewSummaryItem({
    required this.id,
    required this.label,
    required this.value,
    required this.detail,
    required this.tone,
    this.endpointId,
    this.stale = false,
    this.recovering = false,
  });

  final String id;
  final String label;
  final String value;
  final String detail;
  final OverviewSummaryTone tone;
  final String? endpointId;
  final bool stale;
  final bool recovering;
}

List<OverviewSummaryItem> summarizeOverview(
  MonitoringSnapshot? snapshot, {
  Set<String> staleEndpointIds = const <String>{},
  Set<String> recoveringEndpointIds = const <String>{},
}) {
  if (snapshot == null) {
    return const [
      OverviewSummaryItem(
        id: 'summary.control_link',
        label: 'Control link',
        value: 'Waiting',
        detail: 'waiting for snapshot',
        tone: OverviewSummaryTone.idle,
        endpointId: 'agent.health',
      ),
      OverviewSummaryItem(
        id: 'summary.media',
        label: 'Media',
        value: 'Waiting',
        detail: 'waiting for snapshot',
        tone: OverviewSummaryTone.idle,
        endpointId: 'daemon.media',
      ),
      OverviewSummaryItem(
        id: 'summary.safety',
        label: 'Safety',
        value: 'Idle',
        detail: 'no command service in Phase 3',
        tone: OverviewSummaryTone.idle,
        endpointId: 'daemon.running_moves',
      ),
    ];
  }

  final agentHealth = snapshot.result('agent.health');
  final agentSnapshot = snapshot.result('agent.snapshot');
  final daemon =
      _dataRecord(snapshot.result('daemon.status')?.data) ??
      _dataRecord(snapshot.result('testbench.daemon')?.data);
  final media = _dataRecord(snapshot.result('daemon.media')?.data);
  final audioMixer = _dataRecord(snapshot.result('daemon.audio_mixer')?.data);
  final continuous = _dataRecord(
    snapshot.result('testbench.continuous_move')?.data,
  );
  final runningMoves = snapshot.result('daemon.running_moves')?.data;
  final daemonRunning =
      _booleanish(daemon, const ['running', 'started', 'is_running']) ||
      _stringIncludes(daemon, const ['status', 'state'], 'run');
  final mediaReady =
      !_mediaReleased(media) &&
      (_booleanish(media, const ['video', 'ready']) ||
          _stringIncludes(media, const ['status', 'state'], 'ready'));
  final mediaUnavailable =
      _mediaReleased(media) ||
      _boolValue(media, const ['available']) == false ||
      _boolValue(audioMixer, const ['audiblePathReady']) == false ||
      _boolValue(audioMixer, const ['audible_path_ready']) == false;
  final continuousRunning = _booleanish(continuous, const [
    'running',
    'active',
  ]);
  final runningMoveCount = runningMoves is List ? runningMoves.length : 0;
  final agentStale = _isStale('agent.health', staleEndpointIds);
  final agentRecovering = _isRecovering('agent.health', recoveringEndpointIds);
  final daemonStale = _isStale('daemon.status', staleEndpointIds);
  final daemonRecovering = _isRecovering(
    'daemon.status',
    recoveringEndpointIds,
  );
  final controlRecovering = agentRecovering || daemonRecovering;
  final controlStale = agentStale || daemonStale;
  final daemonStatusResult =
      snapshot.result('daemon.status') ?? snapshot.result('testbench.daemon');
  final mediaStale = _isStale('daemon.media', staleEndpointIds);
  final mediaRecovering = _isRecovering('daemon.media', recoveringEndpointIds);
  final safetyEndpointId = snapshot.result('daemon.running_moves') != null
      ? 'daemon.running_moves'
      : 'testbench.continuous_move';
  final safetyStale = _isStale(safetyEndpointId, staleEndpointIds);
  final safetyRecovering = _isRecovering(
    safetyEndpointId,
    recoveringEndpointIds,
  );

  return [
    OverviewSummaryItem(
      id: 'summary.control_link',
      label: 'Control link',
      value: controlRecovering
          ? 'Connecting'
          : agentHealth?.ok == true && daemonRunning
          ? 'Ready'
          : agentHealth?.ok == true &&
                snapshot.result('daemon.status')?.ok == true
          ? 'Reported'
          : agentHealth?.ok == true
          ? 'No response'
          : 'Offline',
      detail: controlRecovering
          ? _controlLinkRecoveryDetail(
              agentRecovering: agentRecovering,
              daemonRecovering: daemonRecovering,
              agentHealth: agentHealth,
              daemonStatus: daemonStatusResult,
            )
          : agentHealth?.ok == true && daemonStatusResult?.ok == true
          ? _controlLinkReadyDetail(agentHealth, daemonStatusResult)
          : agentHealth?.ok == true
          ? _briefForDisplay(daemonStatusResult)
          : _briefForDisplay(agentSnapshot ?? agentHealth),
      tone: controlRecovering
          ? OverviewSummaryTone.info
          : agentHealth?.ok == true && daemonRunning
          ? OverviewSummaryTone.good
          : agentHealth?.ok == true
          ? OverviewSummaryTone.warn
          : OverviewSummaryTone.bad,
      endpointId: 'agent.health',
      stale: controlStale,
      recovering: controlRecovering,
    ),
    OverviewSummaryItem(
      id: 'summary.media',
      label: 'Media',
      value: mediaRecovering
          ? 'Confirming'
          : _mediaReleased(media)
          ? 'Released'
          : mediaReady
          ? 'Ready'
          : mediaUnavailable
          ? 'Unavailable'
          : snapshot.result('daemon.media')?.ok == true
          ? 'Reported'
          : 'Unknown',
      detail: mediaRecovering
          ? _lastStableOr(
              'confirming media status',
              snapshot.result('daemon.media'),
            )
          : _mediaDetail(snapshot, media, audioMixer),
      tone: mediaRecovering
          ? OverviewSummaryTone.info
          : mediaReady
          ? OverviewSummaryTone.good
          : mediaUnavailable
          ? OverviewSummaryTone.warn
          : snapshot.result('daemon.media')?.ok == true
          ? OverviewSummaryTone.warn
          : OverviewSummaryTone.idle,
      endpointId: 'daemon.media',
      stale: mediaStale,
      recovering: mediaRecovering,
    ),
    OverviewSummaryItem(
      id: 'summary.safety',
      label: 'Safety',
      value: safetyRecovering
          ? 'Confirming'
          : continuousRunning || runningMoveCount > 0
          ? 'Motion active'
          : 'No active move',
      detail: safetyRecovering
          ? _lastStableOr(
              'confirming safety status',
              snapshot.result('daemon.running_moves') ??
                  snapshot.result('testbench.continuous_move'),
            )
          : runningMoveCount > 0 ||
                snapshot.result('daemon.running_moves')?.ok == true
          ? '$runningMoveCount daemon move(s)'
          : _briefForDisplay(snapshot.result('testbench.continuous_move')),
      tone: safetyRecovering
          ? OverviewSummaryTone.info
          : continuousRunning || runningMoveCount > 0
          ? OverviewSummaryTone.warn
          : OverviewSummaryTone.good,
      endpointId: safetyEndpointId,
      stale: safetyStale,
      recovering: safetyRecovering,
    ),
  ];
}

bool _isStale(String endpointId, Set<String> staleEndpointIds) {
  return staleEndpointIds.contains(endpointId);
}

bool _isRecovering(String endpointId, Set<String> recoveringEndpointIds) {
  return recoveringEndpointIds.contains(endpointId);
}

String _controlLinkRecoveryDetail({
  required bool agentRecovering,
  required bool daemonRecovering,
  required ApiResult<Object?>? agentHealth,
  required ApiResult<Object?>? daemonStatus,
}) {
  if (agentRecovering && daemonRecovering) {
    return 'attempting to reconnect';
  }
  if (agentRecovering) {
    return _lastStableOr('attempting to reconnect', agentHealth);
  }
  if (daemonRecovering) {
    return _lastStableOr('confirming daemon status', daemonStatus);
  }
  return 'attempting to reconnect';
}

String _controlLinkReadyDetail(
  ApiResult<Object?>? agentHealth,
  ApiResult<Object?>? daemonStatus,
) {
  final agentDetail = _briefForDisplay(agentHealth);
  final daemonDetail = _briefForDisplay(daemonStatus);
  if (agentDetail == 'ok') return daemonDetail;
  if (daemonDetail == 'ok') return agentDetail;
  return 'agent: $agentDetail, daemon: $daemonDetail';
}

String _lastStableOr(String fallback, ApiResult<Object?>? result) {
  if (result == null || !result.ok) return fallback;
  return 'last stable: ${_brief(result)}';
}

String _briefForDisplay(ApiResult<Object?>? result) {
  if (result == null) return 'not requested';
  if (!result.ok) return _shortError(result);
  return _brief(result);
}

String _brief(ApiResult<Object?> result) {
  final data = result.data;
  if (data == null) return 'ok';
  if (data is String) return _truncate(data, 80);
  if (data is List) return '${data.length} item(s)';
  final record = _dataRecord(data);
  if (record == null) return 'ok';
  const preferred = ['status', 'state', 'connected', 'running', 'mode', 'name'];
  final parts = <String>[];
  for (final key in preferred) {
    if (record.containsKey(key)) {
      parts.add('$key: ${record[key]}');
    }
    if (parts.length == 3) break;
  }
  return parts.isNotEmpty ? parts.join(', ') : '${record.keys.length} field(s)';
}

String _mediaDetail(
  MonitoringSnapshot snapshot,
  Map<String, Object?>? media,
  Map<String, Object?>? audioMixer,
) {
  if (media == null && audioMixer == null) {
    return _briefForDisplay(snapshot.result('daemon.media'));
  }
  final parts = <String>[];
  final released = _boolValue(media, const ['released', 'media_released']);
  if (released != null) parts.add('released: $released');
  final available = _boolValue(media, const ['available']);
  if (available != null) parts.add('available: $available');
  final audiblePathReady = _boolValue(audioMixer, const [
    'audiblePathReady',
    'audible_path_ready',
  ]);
  if (audiblePathReady != null) {
    parts.add('audiblePathReady: $audiblePathReady');
  }
  final activeSources =
      audioMixer?['activeSources'] ?? audioMixer?['active_sources'];
  final activeSourcesDetail = _activeSourcesDetail(
    snapshot,
    mediaReleased: released == true,
    activeSources: activeSources,
  );
  if (activeSourcesDetail != null) parts.add(activeSourcesDetail);
  final lastError = audioMixer?['lastError'] ?? audioMixer?['error'];
  if (lastError != null && lastError.toString().trim().isNotEmpty) {
    parts.add('lastError: ${_truncate(lastError.toString().trim(), 48)}');
  }
  return parts.isEmpty
      ? _briefForDisplay(snapshot.result('daemon.media'))
      : parts.join(', ');
}

String? _activeSourcesDetail(
  MonitoringSnapshot snapshot, {
  required bool mediaReleased,
  required Object? activeSources,
}) {
  if (activeSources == null) return null;
  final count = _intValue(activeSources);
  if (mediaReleased &&
      count != null &&
      count > 0 &&
      _resultIsOlder(
        snapshot.result('daemon.audio_mixer'),
        snapshot.result('daemon.media'),
      )) {
    return 'activeSources: stale';
  }
  return 'activeSources: $activeSources';
}

String _shortError(ApiResult<Object?> result) {
  if (result.status != null) return 'HTTP ${result.status}';
  final error = result.error ?? result.text ?? '';
  if (error.toLowerCase().contains('timed out')) return error;
  if (error.isEmpty) return 'request failed';
  return _truncate(error, 96);
}

String _truncate(String value, int length) {
  return value.length <= length ? value : '${value.substring(0, length)}...';
}

int? _intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

bool _resultIsOlder(ApiResult<Object?>? candidate, ApiResult<Object?>? anchor) {
  if (candidate == null || anchor == null) return false;
  return candidate.timestamp.isBefore(anchor.timestamp);
}

Map<String, Object?>? _dataRecord(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  if (value is ApiResult<Object?>) return _dataRecord(value.data);
  return null;
}

bool _booleanish(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return false;
  for (final key in keys) {
    final value = record[key];
    if (value is bool && value) return true;
    if (value is num && value > 0) return true;
    if (value is String &&
        [
          'true',
          'yes',
          'ok',
          'running',
          'ready',
          'connected',
        ].contains(value.toLowerCase())) {
      return true;
    }
  }
  return false;
}

bool _mediaReleased(Map<String, Object?>? record) {
  return _boolValue(record, const ['released', 'media_released']) == true;
}

bool? _boolValue(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is bool) return value;
    if (value is num) return value > 0;
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if ([
        'true',
        'yes',
        'ok',
        'running',
        'ready',
        'connected',
      ].contains(normalized)) {
        return true;
      }
      if (['false', 'no', 'error', 'offline', 'stopped'].contains(normalized)) {
        return false;
      }
    }
  }
  return null;
}

bool _stringIncludes(
  Map<String, Object?>? record,
  List<String> keys,
  String needle,
) {
  if (record == null) return false;
  for (final key in keys) {
    if (record[key].toString().toLowerCase().contains(needle)) return true;
  }
  return false;
}
