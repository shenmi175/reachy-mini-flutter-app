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
  });

  final String id;
  final String label;
  final String value;
  final String detail;
  final OverviewSummaryTone tone;
  final String? endpointId;
}

List<OverviewSummaryItem> summarizeOverview(MonitoringSnapshot? snapshot) {
  if (snapshot == null) {
    return const [
      OverviewSummaryItem(
        id: 'summary.agent',
        label: 'Agent',
        value: 'Waiting',
        detail: 'waiting for snapshot',
        tone: OverviewSummaryTone.idle,
        endpointId: 'agent.snapshot',
      ),
      OverviewSummaryItem(
        id: 'summary.daemon',
        label: 'Daemon',
        value: 'Waiting',
        detail: 'waiting for snapshot',
        tone: OverviewSummaryTone.idle,
        endpointId: 'daemon.status',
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
  final continuous = _dataRecord(
    snapshot.result('testbench.continuous_move')?.data,
  );
  final runningMoves = snapshot.result('daemon.running_moves')?.data;
  final daemonRunning =
      _booleanish(daemon, const ['running', 'started', 'is_running']) ||
      _stringIncludes(daemon, const ['status', 'state'], 'run');
  final mediaReady =
      _booleanish(media, const ['video', 'ready']) ||
      _stringIncludes(media, const ['status', 'state'], 'ready');
  final continuousRunning = _booleanish(continuous, const [
    'running',
    'active',
  ]);
  final runningMoveCount = runningMoves is List ? runningMoves.length : 0;

  return [
    OverviewSummaryItem(
      id: 'summary.agent',
      label: 'Agent',
      value: agentHealth?.ok == true ? 'Connected' : 'Offline',
      detail: agentHealth?.ok == true
          ? _briefForDisplay(agentHealth)
          : _briefForDisplay(agentSnapshot ?? agentHealth),
      tone: agentHealth?.ok == true
          ? OverviewSummaryTone.good
          : OverviewSummaryTone.bad,
      endpointId: 'agent.health',
    ),
    OverviewSummaryItem(
      id: 'summary.daemon',
      label: 'Daemon',
      value: daemonRunning
          ? 'Running'
          : snapshot.result('daemon.status')?.ok == true
          ? 'Reported'
          : 'No response',
      detail: _briefForDisplay(
        snapshot.result('daemon.status') ?? snapshot.result('testbench.daemon'),
      ),
      tone: daemonRunning
          ? OverviewSummaryTone.good
          : snapshot.result('daemon.status')?.ok == true
          ? OverviewSummaryTone.warn
          : OverviewSummaryTone.bad,
      endpointId: 'daemon.status',
    ),
    OverviewSummaryItem(
      id: 'summary.media',
      label: 'Media',
      value: mediaReady
          ? 'Ready'
          : snapshot.result('daemon.media')?.ok == true
          ? 'Reported'
          : 'Unknown',
      detail: _briefForDisplay(snapshot.result('daemon.media')),
      tone: mediaReady
          ? OverviewSummaryTone.good
          : snapshot.result('daemon.media')?.ok == true
          ? OverviewSummaryTone.warn
          : OverviewSummaryTone.idle,
      endpointId: 'daemon.media',
    ),
    OverviewSummaryItem(
      id: 'summary.safety',
      label: 'Safety',
      value: continuousRunning || runningMoveCount > 0
          ? 'Motion active'
          : 'No active move',
      detail:
          runningMoveCount > 0 ||
              snapshot.result('daemon.running_moves')?.ok == true
          ? '$runningMoveCount daemon move(s)'
          : _briefForDisplay(snapshot.result('testbench.continuous_move')),
      tone: continuousRunning || runningMoveCount > 0
          ? OverviewSummaryTone.warn
          : OverviewSummaryTone.good,
      endpointId: snapshot.result('daemon.running_moves') != null
          ? 'daemon.running_moves'
          : 'testbench.continuous_move',
    ),
  ];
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
