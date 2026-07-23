import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../app/connection_summary.dart';
import '../../core/logging/event_log.dart';
import '../../core/result/api_result.dart';
import '../../services/monitoring/monitoring_snapshot.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'diagnostics_controller.dart';

class DiagnosticsPage extends StatelessWidget {
  const DiagnosticsPage({
    super.key,
    required this.connectionSummary,
    required this.controller,
    required this.copy,
    required this.events,
    required this.snapshot,
  });

  final ConnectionSummary connectionSummary;
  final DiagnosticsController controller;
  final AppCopy copy;
  final List<EventLogEntry> events;
  final MonitoringSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppPanel(
          child: SegmentedTabs<DiagnosticsTab>(
            selected: state.tab,
            values: DiagnosticsTab.values,
            labelBuilder: (tab) => _tabLabel(copy, tab),
            onChanged: controller.setTab,
          ),
        ),
        const SizedBox(height: 14),
        switch (state.tab) {
          DiagnosticsTab.health => _HealthTab(
            connectionSummary: connectionSummary,
            copy: copy,
            snapshot: snapshot,
          ),
          DiagnosticsTab.interfaces => _InterfacesTab(
            copy: copy,
            snapshot: snapshot,
          ),
          DiagnosticsTab.raw => _RawTab(
            controller: controller,
            copy: copy,
            snapshot: snapshot,
          ),
          DiagnosticsTab.logs => _LogsTab(
            controller: controller,
            copy: copy,
            events: events,
          ),
        },
      ],
    );
  }
}

class _HealthTab extends StatelessWidget {
  const _HealthTab({
    required this.connectionSummary,
    required this.copy,
    required this.snapshot,
  });

  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final MonitoringSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final sources = connectionSummary.sources;
    final issues = diagnosticIssues(snapshot);
    final components = diagnosticComponentRows(snapshot);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 980
            ? 3
            : constraints.maxWidth > 640
            ? 2
            : 1;
        return Column(
          children: [
            GridView.count(
              crossAxisCount: columns,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              childAspectRatio: columns == 1 ? 2.8 : 1.7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                MetricCard(
                  icon: Icons.monitor_heart_outlined,
                  label: copy.status.connection,
                  value: _connectionStatusLabel(
                    copy,
                    connectionSummary.overall,
                  ),
                  detail: connectionSummary.detail ?? copy.lastUpdated,
                  tone: connectionSummary.tone,
                  busy: _isBusyStatus(connectionSummary.overall),
                ),
                for (final source in sources)
                  MetricCard(
                    icon: _sourceIcon(source.id),
                    label: _sourceLabel(copy, source.id),
                    value: _connectionStatusLabel(copy, source.status),
                    detail:
                        source.detail ??
                        _snapshotDetail(snapshot, source.id, copy),
                    tone: source.tone,
                    busy: _isBusyStatus(source.status),
                  ),
                for (final component in components)
                  MetricCard(
                    icon: Icons.memory_rounded,
                    label: component.label,
                    value: component.ok == true
                        ? copy.online
                        : component.ok == false
                        ? copy.offline
                        : copy.unknown,
                    detail: component.detail ?? component.id,
                    tone: component.ok == true
                        ? StatusTone.good
                        : component.ok == false
                        ? StatusTone.bad
                        : StatusTone.idle,
                  ),
              ],
            ),
            if (issues.isNotEmpty) ...[
              const SizedBox(height: 14),
              for (final issue in issues) ...[
                _IssueCard(issue: issue),
                const SizedBox(height: 10),
              ],
            ],
          ],
        );
      },
    );
  }
}

class _InterfacesTab extends StatelessWidget {
  const _InterfacesTab({required this.copy, required this.snapshot});

  final AppCopy copy;
  final MonitoringSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final rows = endpointChecklistRows(snapshot);
    final modules = snapshot?.result('agent.modules');
    if (modules == null) {
      return AppPanel(
        child: _EndpointTable(copy: copy, rows: rows),
      );
    }
    return _ResponsiveTwoColumn(
      left: AppPanel(
        child: _EndpointTable(copy: copy, rows: rows),
      ),
      right: AppPanel(
        child: _RawCard(
          copy: copy,
          title: copy.diagnostics.controlAgentModules,
          result: modules,
        ),
      ),
    );
  }
}

class _IssueCard extends StatelessWidget {
  const _IssueCard({required this.issue});

  final DiagnosticIssueView issue;

  @override
  Widget build(BuildContext context) {
    final details = <String>[
      '${issue.component} / ${issue.stage}',
      issue.code,
      if (issue.detail != null && issue.detail!.isNotEmpty) issue.detail!,
      if (issue.consecutiveFailures > 0)
        'consecutive failures: ${issue.consecutiveFailures}',
      if (issue.blockingCapabilities.isNotEmpty)
        'affected: ${issue.blockingCapabilities.join(', ')}',
      if (issue.firstSeenAt != null) 'first: ${issue.firstSeenAt}',
      if (issue.lastSeenAt != null) 'latest: ${issue.lastSeenAt}',
      if (issue.remediation != null && issue.remediation!.isNotEmpty)
        'remediation: ${issue.remediation}',
    ];
    final isError = issue.severity.toLowerCase() == 'error';
    return AppPanel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
            color: isError
                ? context.consoleColors.bad
                : context.consoleColors.warn,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  issue.summary,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                SelectableText(details.join('\n')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RawTab extends StatelessWidget {
  const _RawTab({
    required this.controller,
    required this.copy,
    required this.snapshot,
  });

  final DiagnosticsController controller;
  final AppCopy copy;
  final MonitoringSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final availableEndpoints = diagnosticRawIds(snapshot);
    final selectedId =
        availableEndpoints.any(
          (endpoint) => endpoint == controller.state.selectedRawId,
        )
        ? controller.state.selectedRawId
        : availableEndpoints.isEmpty
        ? null
        : availableEndpoints.first;
    final selected = selectedRawResult(
      snapshot,
      selectedId ?? controller.state.selectedRawId,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppPanel(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  copy.diagnostics.rawPayload,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              DropdownButton<String>(
                value: selectedId,
                items: [
                  for (final endpoint in availableEndpoints)
                    DropdownMenuItem(value: endpoint, child: Text(endpoint)),
                ],
                onChanged: (value) {
                  if (value != null) controller.setSelectedRawId(value);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _ResponsiveTwoColumn(
          left: AppPanel(
            child: _RawCard(
              copy: copy,
              title: selectedId ?? controller.state.selectedRawId,
              result: selected,
              maxChars: 3200,
            ),
          ),
          right: AppPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  copy.diagnostics.mediaInventory,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                _MiniRawCard(
                  copy: copy,
                  title: 'daemon.media',
                  result: snapshot?.result('daemon.media'),
                ),
                _MiniRawCard(
                  copy: copy,
                  title: 'daemon.camera',
                  result: snapshot?.result('daemon.camera'),
                ),
                _MiniRawCard(
                  copy: copy,
                  title: 'agent.bluetooth_status',
                  result: snapshot?.result('agent.bluetooth_status'),
                ),
                _MiniRawCard(
                  copy: copy,
                  title: 'agent.audio_routes',
                  result: snapshot?.result('agent.audio_routes'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LogsTab extends StatelessWidget {
  const _LogsTab({
    required this.controller,
    required this.copy,
    required this.events,
  });

  final DiagnosticsController controller;
  final AppCopy copy;
  final List<EventLogEntry> events;

  @override
  Widget build(BuildContext context) {
    final visible = controller.visibleEvents(events);
    final stats = controller.eventLog.stats;
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _LogStat(label: copy.diagnostics.logTotal, value: stats.total),
              _LogStat(label: copy.diagnostics.logInfo, value: stats.info),
              _LogStat(label: copy.diagnostics.logWarn, value: stats.warn),
              _LogStat(label: copy.diagnostics.logError, value: stats.error),
              _LogStat(
                label: copy.diagnostics.logVisible,
                value: visible.length,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<EventLogFilter>(
                value: controller.state.eventFilter,
                items: [
                  for (final filter in EventLogFilter.values)
                    DropdownMenuItem(
                      value: filter,
                      child: Text(_filterLabel(copy, filter)),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) controller.setEventFilter(value);
                },
              ),
              SizedBox(
                width: 320,
                child: TextField(
                  decoration: InputDecoration(
                    labelText: copy.diagnostics.logSearch,
                    hintText: copy.diagnostics.logSearchPlaceholder,
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                  onChanged: controller.setEventQuery,
                ),
              ),
              ActionButton(
                icon: Icons.copy_rounded,
                label: copy.diagnostics.copyLogs,
                onPressed: () => _copyLogs(context, visible),
              ),
              ActionButton(
                icon: Icons.download_rounded,
                label: copy.diagnostics.exportLogs,
                onPressed: () => _exportLogs(context, visible),
              ),
              ActionButton(
                icon: Icons.delete_outline_rounded,
                label: copy.diagnostics.clearLogs,
                destructive: true,
                onPressed: controller.clearEvents,
              ),
            ],
          ),
          if (controller.state.actionMessage != null) ...[
            const SizedBox(height: 10),
            StatusPill(
              icon: Icons.info_outline_rounded,
              label: copy.diagnostics.logs,
              value: _actionMessage(copy, controller.state.actionMessage!),
              tone: StatusTone.info,
              expanded: true,
            ),
          ],
          const SizedBox(height: 14),
          if (visible.isEmpty)
            EmptyState(
              icon: Icons.event_note_rounded,
              title: copy.diagnostics.noEvents,
              description: copy.diagnostics.logSearchPlaceholder,
            )
          else
            _EventTable(copy: copy, events: visible),
        ],
      ),
    );
  }

  Future<void> _copyLogs(
    BuildContext context,
    List<EventLogEntry> visible,
  ) async {
    await controller.copyVisibleEvents(visible);
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(copy.diagnostics.copied)));
  }

  Future<void> _exportLogs(
    BuildContext context,
    List<EventLogEntry> visible,
  ) async {
    final file = await controller.exportVisibleEvents(visible);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${copy.diagnostics.exported}: ${file.path}')),
    );
  }
}

class _EndpointTable extends StatelessWidget {
  const _EndpointTable({required this.copy, required this.rows});

  final AppCopy copy;
  final List<EndpointChecklistRow> rows;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          copy.diagnostics.endpointChecklist,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingTextStyle: TextStyle(
              color: colors.textDim,
              fontWeight: FontWeight.w800,
            ),
            dataTextStyle: TextStyle(color: colors.textMuted),
            columns: [
              const DataColumn(label: Text('ID')),
              DataColumn(label: Text(copy.control.state)),
              const DataColumn(label: Text('HTTP')),
              const DataColumn(label: Text('ms')),
              DataColumn(label: Text(copy.control.raw)),
            ],
            rows: [
              for (final row in rows)
                DataRow(
                  key: ValueKey(row.id),
                  cells: [
                    DataCell(Text(row.id)),
                    DataCell(
                      StatusPill(
                        label: row.source.name,
                        value: _rowState(copy, row),
                        tone: _rowTone(row),
                      ),
                    ),
                    DataCell(Text(row.status?.toString() ?? '-')),
                    DataCell(Text(row.latencyMs?.toString() ?? '-')),
                    DataCell(Text(row.detail ?? copy.diagnostics.noPayload)),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RawCard extends StatelessWidget {
  const _RawCard({
    required this.copy,
    required this.result,
    required this.title,
    this.maxChars = 1600,
  });

  final AppCopy copy;
  final int maxChars;
  final Object? result;
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final text = compactJson(result, maxChars: maxChars);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            StatusPill(
              label: copy.control.state,
              value: _rawState(copy, result),
              tone: _rawTone(result),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceAlt,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(8),
          ),
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                text.isEmpty ? copy.diagnostics.noPayload : text,
                style: TextStyle(
                  color: colors.textMuted,
                  fontFamily: 'Consolas',
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniRawCard extends StatelessWidget {
  const _MiniRawCard({
    required this.copy,
    required this.result,
    required this.title,
  });

  final AppCopy copy;
  final Object? result;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: StatusPill(
        icon: Icons.data_object_rounded,
        label: title,
        value: _rawState(copy, result),
        tone: _rawTone(result),
        expanded: true,
      ),
    );
  }
}

class _EventTable extends StatelessWidget {
  const _EventTable({required this.copy, required this.events});

  final AppCopy copy;
  final List<EventLogEntry> events;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingTextStyle: TextStyle(
          color: colors.textDim,
          fontWeight: FontWeight.w800,
        ),
        dataTextStyle: TextStyle(color: colors.textMuted),
        columns: [
          DataColumn(label: Text(copy.lastUpdated)),
          DataColumn(label: Text(copy.diagnostics.logLevel)),
          const DataColumn(label: Text('Tags')),
          const DataColumn(label: Text('Message')),
          const DataColumn(label: Text('Details')),
        ],
        rows: [
          for (final event in events)
            DataRow(
              key: ValueKey(
                '${event.timestamp.microsecondsSinceEpoch}:${event.message}',
              ),
              cells: [
                DataCell(
                  Text(TimeOfDay.fromDateTime(event.timestamp).format(context)),
                ),
                DataCell(
                  StatusPill(
                    label: copy.diagnostics.logLevel,
                    value: event.level.name,
                    tone: _eventTone(event.level),
                  ),
                ),
                DataCell(Text(event.tags.join(', '))),
                DataCell(Text(event.message)),
                DataCell(
                  SizedBox(
                    width: 360,
                    child: Text(
                      compactDetails(event.details),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _LogStat extends StatelessWidget {
  const _LogStat({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 130,
      child: MetricCard(
        icon: Icons.event_note_rounded,
        label: label,
        value: value.toString(),
        detail: '',
        tone: StatusTone.info,
      ),
    );
  }
}

class _ResponsiveTwoColumn extends StatelessWidget {
  const _ResponsiveTwoColumn({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 920) {
          return Column(children: [left, const SizedBox(height: 14), right]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 14),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}

String _tabLabel(AppCopy copy, DiagnosticsTab tab) {
  return switch (tab) {
    DiagnosticsTab.health => copy.diagnostics.health,
    DiagnosticsTab.interfaces => copy.diagnostics.interfaces,
    DiagnosticsTab.raw => copy.diagnostics.rawData,
    DiagnosticsTab.logs => copy.diagnostics.logs,
  };
}

String _connectionStatusLabel(AppCopy copy, ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => copy.online,
    ConnectionOverallStatus.degraded => copy.degraded,
    ConnectionOverallStatus.offline => copy.offline,
    ConnectionOverallStatus.probing => copy.probing,
    ConnectionOverallStatus.recovering => copy.recovering,
    ConnectionOverallStatus.fallback => copy.status.pollingFallback,
    ConnectionOverallStatus.timedOut =>
      copy.language == AppLanguage.zh ? '连接超时' : 'Connection timed out',
  };
}

bool _isBusyStatus(ConnectionOverallStatus status) {
  return status == ConnectionOverallStatus.probing ||
      status == ConnectionOverallStatus.recovering;
}

String _sourceLabel(AppCopy copy, ConnectionSourceId id) {
  return switch (id) {
    ConnectionSourceId.agentApi => copy.status.agentApi,
    ConnectionSourceId.liveStream => copy.status.liveStream,
    ConnectionSourceId.runtime => copy.status.runtime,
  };
}

IconData _sourceIcon(ConnectionSourceId id) {
  return switch (id) {
    ConnectionSourceId.agentApi => Icons.api_rounded,
    ConnectionSourceId.liveStream => Icons.sensors_rounded,
    ConnectionSourceId.runtime => Icons.shield_outlined,
  };
}

String _snapshotDetail(
  MonitoringSnapshot? snapshot,
  ConnectionSourceId id,
  AppCopy copy,
) {
  return switch (id) {
    ConnectionSourceId.agentApi =>
      snapshot?.result('agent.health')?.latencyMs == null
          ? copy.diagnostics.noPayload
          : '${snapshot!.result('agent.health')!.latencyMs}ms',
    ConnectionSourceId.liveStream => copy.liveStateLabel,
    ConnectionSourceId.runtime => copy.safety,
  };
}

String _rowState(AppCopy copy, EndpointChecklistRow row) {
  if (row.ok == null) return copy.diagnostics.noPayload;
  return row.ok! ? copy.online : copy.offline;
}

StatusTone _rowTone(EndpointChecklistRow row) {
  if (row.ok == null) return StatusTone.idle;
  return row.ok! ? StatusTone.good : StatusTone.bad;
}

String _rawState(AppCopy copy, Object? result) {
  if (result == null) return copy.diagnostics.noPayload;
  if (result is ApiResult<Object?>) {
    if (result.ignored) return copy.degraded;
    return result.ok ? copy.online : copy.offline;
  }
  final text = result.toString();
  if (text.contains('ok: false') || text.contains('error')) {
    return copy.degraded;
  }
  return copy.online;
}

StatusTone _rawTone(Object? result) {
  if (result == null) return StatusTone.idle;
  if (result is ApiResult<Object?>) {
    if (result.ignored) return StatusTone.warn;
    return result.ok ? StatusTone.good : StatusTone.bad;
  }
  final text = result.toString();
  if (text.contains('ok: false') || text.contains('error')) {
    return StatusTone.warn;
  }
  return StatusTone.good;
}

StatusTone _eventTone(EventLogLevel level) {
  return switch (level) {
    EventLogLevel.info => StatusTone.info,
    EventLogLevel.warn => StatusTone.warn,
    EventLogLevel.error => StatusTone.bad,
  };
}

String _filterLabel(AppCopy copy, EventLogFilter filter) {
  return switch (filter) {
    EventLogFilter.all => copy.diagnostics.logAll,
    EventLogFilter.info => copy.diagnostics.logInfo,
    EventLogFilter.warn => copy.diagnostics.logWarn,
    EventLogFilter.error => copy.diagnostics.logError,
  };
}

String _actionMessage(AppCopy copy, String value) {
  if (value == 'copied') return copy.diagnostics.copied;
  if (value == 'cleared') return copy.diagnostics.clearLogs;
  return value.startsWith(RegExp(r'[A-Za-z]:')) || value.contains('\\')
      ? '${copy.diagnostics.exported}: $value'
      : value;
}
