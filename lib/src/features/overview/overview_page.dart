import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../app/connection_summary.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../features/control/command_controller.dart';
import '../../features/control/control_panels.dart';
import '../../services/monitoring/runtime_mode.dart';
import '../../services/monitoring/telemetry_models.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'overview_controller.dart';
import 'overview_summary.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({
    super.key,
    required this.agentOnline,
    required this.commandState,
    required this.config,
    required this.connectionSummary,
    required this.copy,
    required this.eventLog,
    required this.onCommand,
    required this.runtimeMode,
    required this.state,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppConfig config;
  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final List<EventLogEntry> eventLog;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;
  final OverviewState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 980
                ? 4
                : constraints.maxWidth > 640
                ? 2
                : 1;
            return GridView.count(
              crossAxisCount: columns,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              childAspectRatio: columns == 1
                  ? 2.8
                  : columns == 2
                  ? 1.7
                  : 1.5,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final item in state.summaries)
                  MetricCard(
                    icon: _summaryIcon(item.id),
                    label: _localizedSummaryLabel(copy, item),
                    value: _localizedValue(copy, item),
                    detail: _localizedDetail(copy, item.detail),
                    tone: _statusTone(item.tone),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: _OverviewDetailPanel(
                connectionSummary: connectionSummary,
                copy: copy,
                runtimeMode: runtimeMode,
                state: state,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                children: [
                  SafetyControlsPanel(
                    agentOnline: agentOnline,
                    commandState: commandState,
                    config: config,
                    copy: copy,
                    onCommand: onCommand,
                    runtimeMode: runtimeMode,
                  ),
                  const SizedBox(height: 14),
                  _ConnectionStatusPanel(
                    connectionSummary: connectionSummary,
                    copy: copy,
                    state: state,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _EventLogPanel(copy: copy, events: eventLog),
      ],
    );
  }
}

class _OverviewDetailPanel extends StatelessWidget {
  const _OverviewDetailPanel({
    required this.connectionSummary,
    required this.copy,
    required this.runtimeMode,
    required this.state,
  });

  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final RuntimeMode runtimeMode;
  final OverviewState state;

  @override
  Widget build(BuildContext context) {
    final snapshot = state.snapshot;
    final pose = extractPose(
      snapshot?.result('agent.robot')?.data ??
          snapshot?.result('agent.snapshot')?.data,
    );
    final point = snapshot == null ? null : snapshotToTrendPoint(snapshot);
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.precision_manufacturing_outlined,
                color: context.consoleColors.accentText,
                size: 34,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      copy.dashboardReadyTitle,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      copy.dashboardReadyDetail,
                      style: TextStyle(color: context.consoleColors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              StatusPill(
                icon: Icons.monitor_heart_outlined,
                label: copy.status.connection,
                value: _connectionStatusLabel(copy, connectionSummary.overall),
                tone: connectionSummary.tone,
              ),
              StatusPill(
                icon: Icons.shield_outlined,
                label: copy.status.runtime,
                value: _runtimeLabel(copy, runtimeMode),
                tone: connectionSummary.source(ConnectionSourceId.runtime).tone,
              ),
              StatusPill(
                icon: Icons.schedule_rounded,
                label: copy.lastUpdated,
                value: state.lastUpdated == null
                    ? copy.unavailable
                    : TimeOfDay.fromDateTime(
                        state.lastUpdated!,
                      ).format(context),
                tone: state.lastUpdated == null
                    ? StatusTone.idle
                    : StatusTone.info,
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth > 760 ? 3 : 1;
              return GridView.count(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: columns == 1 ? 4.2 : 1.8,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  MetricCard(
                    icon: Icons.threesixty_rounded,
                    label: 'Yaw',
                    value: _angle(pose.yaw),
                    detail: 'Head pose',
                    tone: pose.yaw == null ? StatusTone.idle : StatusTone.info,
                  ),
                  MetricCard(
                    icon: Icons.swap_vert_rounded,
                    label: 'Pitch',
                    value: _angle(pose.pitch),
                    detail: 'Head pose',
                    tone: pose.pitch == null
                        ? StatusTone.idle
                        : StatusTone.info,
                  ),
                  MetricCard(
                    icon: Icons.network_ping_rounded,
                    label: copy.monitoring.latency,
                    value: point?.pollLatencyMs == null
                        ? copy.unavailable
                        : '${point!.pollLatencyMs}ms',
                    detail: connectionSummary.detail ?? copy.status.agentApi,
                    tone: point?.pollLatencyMs == null
                        ? StatusTone.idle
                        : StatusTone.good,
                  ),
                ],
              );
            },
          ),
          if (state.errorMessage != null) ...[
            const SizedBox(height: 12),
            StatusPill(
              icon: Icons.warning_amber_rounded,
              label: copy.degraded,
              value: state.errorMessage!,
              tone: StatusTone.warn,
              expanded: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _ConnectionStatusPanel extends StatelessWidget {
  const _ConnectionStatusPanel({
    required this.connectionSummary,
    required this.copy,
    required this.state,
  });

  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final OverviewState state;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      child: Column(
        children: [
          StatusPill(
            icon: Icons.monitor_heart_outlined,
            label: copy.status.agentApi,
            value: _connectionStatusLabel(
              copy,
              connectionSummary.source(ConnectionSourceId.agentApi).status,
            ),
            tone: connectionSummary.source(ConnectionSourceId.agentApi).tone,
            expanded: true,
          ),
          const SizedBox(height: 10),
          StatusPill(
            icon: Icons.sensors_rounded,
            label: copy.status.liveStream,
            value: _connectionStatusLabel(
              copy,
              connectionSummary.source(ConnectionSourceId.liveStream).status,
            ),
            tone: connectionSummary.source(ConnectionSourceId.liveStream).tone,
            expanded: true,
          ),
          const SizedBox(height: 10),
          StatusPill(
            icon: Icons.shield_outlined,
            label: copy.status.runtime,
            value: _connectionStatusLabel(
              copy,
              connectionSummary.source(ConnectionSourceId.runtime).status,
            ),
            tone: connectionSummary.source(ConnectionSourceId.runtime).tone,
            expanded: true,
          ),
          if (state.lastUpdated != null) ...[
            const SizedBox(height: 10),
            StatusPill(
              icon: Icons.schedule_rounded,
              label: copy.lastUpdated,
              value: TimeOfDay.fromDateTime(state.lastUpdated!).format(context),
              tone: connectionSummary.source(ConnectionSourceId.agentApi).tone,
              expanded: true,
            ),
          ],
          if (state.errorMessage != null) ...[
            const SizedBox(height: 10),
            StatusPill(
              icon: Icons.error_outline_rounded,
              label: _localizedText(copy, '快照', 'Snapshot'),
              value: state.errorMessage!,
              tone: StatusTone.bad,
              expanded: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _EventLogPanel extends StatelessWidget {
  const _EventLogPanel({required this.copy, required this.events});

  final AppCopy copy;
  final List<EventLogEntry> events;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final visibleEvents = events.take(5).toList(growable: false);

    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            copy.eventLogTitle,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (visibleEvents.isEmpty)
            Text(copy.eventLogEmpty, style: TextStyle(color: colors.textMuted))
          else
            for (final event in visibleEvents)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 74,
                      child: Text(
                        TimeOfDay.fromDateTime(event.timestamp).format(context),
                        style: TextStyle(color: colors.textDim, fontSize: 12),
                      ),
                    ),
                    StatusPill(
                      label: _eventLevelLabel(event.level),
                      value: event.tags.join(', '),
                      tone: _eventLevelTone(event.level),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        event.message,
                        style: TextStyle(color: colors.textMuted),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

IconData _summaryIcon(String id) {
  return switch (id) {
    'summary.agent' => Icons.hub_outlined,
    'summary.daemon' => Icons.memory_rounded,
    'summary.media' => Icons.photo_camera_outlined,
    'summary.safety' => Icons.shield_outlined,
    _ => Icons.monitor_heart_outlined,
  };
}

String _localizedSummaryLabel(AppCopy copy, OverviewSummaryItem item) {
  return switch (item.id) {
    'summary.agent' => _localizedText(copy, '智能体', 'Agent'),
    'summary.daemon' => _localizedText(copy, 'Daemon', 'Daemon'),
    'summary.media' => _localizedText(copy, '媒体', 'Media'),
    'summary.safety' => _localizedText(copy, '安全', 'Safety'),
    _ => item.label,
  };
}

String _localizedValue(AppCopy copy, OverviewSummaryItem item) {
  return switch (item.value) {
    'Connected' => copy.online,
    'Offline' => copy.offline,
    'Waiting' => copy.probing,
    'No response' => copy.offline,
    'Unknown' => copy.unknown,
    'Idle' => _localizedText(copy, '空闲', 'Idle'),
    'Running' => _localizedText(copy, '运行中', 'Running'),
    'Reported' => _localizedText(copy, '已上报', 'Reported'),
    'Ready' => _localizedText(copy, '就绪', 'Ready'),
    'Motion active' => _localizedText(copy, '有动作运行', 'Motion active'),
    'No active move' => _localizedText(copy, '无活动动作', 'No active move'),
    _ => item.value,
  };
}

String _localizedDetail(AppCopy copy, String detail) {
  if (copy.language == AppLanguage.en) return detail;
  if (detail == 'waiting for snapshot') return '等待快照';
  if (detail == 'no command service in Phase 3') return '命令服务已在 Phase 5 接入';
  if (detail == 'not requested') return '未请求';
  if (detail == 'ok') return '正常';
  if (detail == 'request failed') return '请求失败';

  final fieldMatch = RegExp(r'^(\d+) field\(s\)$').firstMatch(detail);
  if (fieldMatch != null) return '${fieldMatch.group(1)} 个字段';

  final itemMatch = RegExp(r'^(\d+) item\(s\)$').firstMatch(detail);
  if (itemMatch != null) return '${itemMatch.group(1)} 项';

  final moveMatch = RegExp(r'^(\d+) daemon move\(s\)$').firstMatch(detail);
  if (moveMatch != null) return '${moveMatch.group(1)} 个 daemon 动作';

  return detail
      .replaceAll('state:', '状态:')
      .replaceAll('status:', '状态:')
      .replaceAll('connected:', '连接:')
      .replaceAll('running:', '运行:')
      .replaceAll('mode:', '模式:')
      .replaceAll('name:', '名称:');
}

StatusTone _statusTone(OverviewSummaryTone tone) {
  return switch (tone) {
    OverviewSummaryTone.good => StatusTone.good,
    OverviewSummaryTone.warn => StatusTone.warn,
    OverviewSummaryTone.bad => StatusTone.bad,
    OverviewSummaryTone.idle => StatusTone.idle,
    OverviewSummaryTone.info => StatusTone.info,
  };
}

String _eventLevelLabel(EventLogLevel level) {
  return switch (level) {
    EventLogLevel.info => 'INFO',
    EventLogLevel.warn => 'WARN',
    EventLogLevel.error => 'ERROR',
  };
}

StatusTone _eventLevelTone(EventLogLevel level) {
  return switch (level) {
    EventLogLevel.info => StatusTone.info,
    EventLogLevel.warn => StatusTone.warn,
    EventLogLevel.error => StatusTone.bad,
  };
}

String _localizedText(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}

String _runtimeLabel(AppCopy copy, RuntimeMode mode) {
  return switch (mode) {
    RuntimeMode.active => _localizedText(copy, '运行中', 'active'),
    RuntimeMode.deepStandby => copy.control.deepStandby,
    RuntimeMode.daemonUnreachable => _localizedText(
      copy,
      'daemon 不可达',
      'daemon unreachable',
    ),
    RuntimeMode.testbenchOffline => _localizedText(
      copy,
      'testbench 离线',
      'testbench offline',
    ),
  };
}

String _angle(double? value) {
  if (value == null) return '-';
  return '${value.toStringAsFixed(1)} deg';
}

String _connectionStatusLabel(AppCopy copy, ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => copy.online,
    ConnectionOverallStatus.degraded => copy.degraded,
    ConnectionOverallStatus.offline => copy.offline,
    ConnectionOverallStatus.probing => copy.probing,
    ConnectionOverallStatus.fallback => copy.status.pollingFallback,
  };
}
