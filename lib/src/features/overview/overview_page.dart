import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../app/connection_summary.dart';
import '../../app/route_registry.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../features/control/command_controller.dart';
import '../../features/control/control_panels.dart';
import '../../services/monitoring/monitoring_snapshot.dart';
import '../../services/monitoring/runtime_mode.dart';
import '../../services/runtime/connection_attempt_controller.dart';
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
    required this.connectionAttempt,
    required this.controlsLocked,
    required this.copy,
    required this.daemonStartAvailable,
    required this.eventLog,
    required this.machineLog,
    required this.onCommand,
    required this.onNavigate,
    required this.onRetryConnection,
    required this.onViewLogs,
    required this.runtimeMode,
    required this.state,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppConfig config;
  final ConnectionSummary connectionSummary;
  final ConnectionAttemptSnapshot connectionAttempt;
  final bool controlsLocked;
  final AppCopy copy;
  final bool daemonStartAvailable;
  final List<EventLogEntry> eventLog;
  final List<EventLogEntry> machineLog;
  final CommandIntentHandler onCommand;
  final ValueChanged<DesktopRouteId> onNavigate;
  final VoidCallback onRetryConnection;
  final VoidCallback onViewLogs;
  final RuntimeMode runtimeMode;
  final OverviewState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _OverviewStatusDeck(
          connectionSummary: connectionSummary,
          copy: copy,
          onNavigate: onNavigate,
          state: state,
        ),
        const SizedBox(height: 14),
        ConnectionProgressTimeline(
          attempt: connectionAttempt,
          copy: copy,
          onRetry: onRetryConnection,
        ),
        const SizedBox(height: 14),
        SafetyControlsPanel(
          agentOnline: agentOnline,
          commandState: commandState,
          config: config,
          controlsLocked: controlsLocked,
          copy: copy,
          daemonStartAvailable: daemonStartAvailable,
          onCommand: onCommand,
          runtimeMode: runtimeMode,
          title: _localizedText(copy, '安全 / 快捷控制', 'Safety / quick controls'),
        ),
        const SizedBox(height: 14),
        _EventLogSplitPanel(
          copy: copy,
          appEvents: eventLog,
          machineEvents: machineLog,
          onViewLogs: onViewLogs,
        ),
      ],
    );
  }
}

class ConnectionProgressTimeline extends StatefulWidget {
  const ConnectionProgressTimeline({
    super.key,
    required this.attempt,
    required this.copy,
    required this.onRetry,
  });

  final ConnectionAttemptSnapshot attempt;
  final AppCopy copy;
  final VoidCallback onRetry;

  @override
  State<ConnectionProgressTimeline> createState() =>
      _ConnectionProgressTimelineState();
}

class _ConnectionProgressTimelineState
    extends State<ConnectionProgressTimeline> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(ConnectionProgressTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    _ticker?.cancel();
    if (widget.attempt.active) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final attempt = widget.attempt;
    final zh = widget.copy.language == AppLanguage.zh;
    final headline = switch (attempt.status) {
      ConnectionAttemptStatus.idle =>
        zh ? '等待手动启动' : 'Waiting for manual start',
      ConnectionAttemptStatus.active || ConnectionAttemptStatus.recovering =>
        '${zh ? '连接中' : 'Connecting'} ${attempt.completedStages}/5',
      ConnectionAttemptStatus.succeeded =>
        zh ? '控制链路在线' : 'Control connection online',
      ConnectionAttemptStatus.timedOut =>
        '${zh ? '连接超时' : 'Connection timed out'}：${_stageLabel(attempt.failedStage, zh)}',
      ConnectionAttemptStatus.blocked =>
        zh ? '等待选择机器人' : 'Robot selection required',
      ConnectionAttemptStatus.failed =>
        '${zh ? '连接失败' : 'Connection failed'}：${_stageLabel(attempt.failedStage, zh)}',
    };
    final deadline = attempt.recoveryDeadlineAt ?? attempt.deadlineAt;
    final remaining = deadline?.difference(DateTime.now());
    final seconds = remaining == null || remaining.isNegative
        ? 0
        : remaining.inSeconds;
    final subtitle = attempt.active
        ? '${zh ? '剩余' : 'Remaining'} ${seconds}s · ${zh ? '总上限 90 秒；在线断线恢复上限 30 秒' : '90s total; 30s online recovery limit'}'
        : attempt.manualRetryRequired
        ? '${attempt.errorCode ?? 'connection_manual_retry_required'} · ${zh ? '刷新不会重连' : 'Refresh will not reconnect'}'
        : zh
        ? '视频发布为非阻塞能力，不影响控制链路判定。'
        : 'Video publishing is non-blocking and does not affect control readiness.';

    return AppPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: context.consoleColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (attempt.manualRetryRequired)
                FilledButton.icon(
                  key: const ValueKey('connection-manual-retry'),
                  onPressed: widget.onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(_retryLabel(attempt.failedStage, zh)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 720;
              final nodes = [
                for (final stage in attempt.stages)
                  _ConnectionStageNode(stage: stage, zh: zh),
              ];
              return compact
                  ? Column(
                      children: [
                        for (var index = 0; index < nodes.length; index++) ...[
                          nodes[index],
                          if (index != nodes.length - 1)
                            const SizedBox(height: 8),
                        ],
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var index = 0; index < nodes.length; index++) ...[
                          Expanded(child: nodes[index]),
                          if (index != nodes.length - 1)
                            Padding(
                              padding: const EdgeInsets.only(top: 17),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                color: context.consoleColors.textDim,
                              ),
                            ),
                        ],
                      ],
                    );
            },
          ),
        ],
      ),
    );
  }
}

class _ConnectionStageNode extends StatelessWidget {
  const _ConnectionStageNode({required this.stage, required this.zh});

  final ConnectionStageSnapshot stage;
  final bool zh;

  @override
  Widget build(BuildContext context) {
    final color = switch (stage.status) {
      ConnectionStageStatus.succeeded => const Color(0xFF35D98B),
      ConnectionStageStatus.active => const Color(0xFF6F78FF),
      ConnectionStageStatus.timedOut ||
      ConnectionStageStatus.failed => const Color(0xFFFF5470),
      ConnectionStageStatus.blocked => const Color(0xFF8D96AA),
      ConnectionStageStatus.pending => context.consoleColors.textDim,
    };
    final icon = switch (stage.status) {
      ConnectionStageStatus.succeeded => Icons.check_rounded,
      ConnectionStageStatus.timedOut => Icons.timer_off_rounded,
      ConnectionStageStatus.failed => Icons.close_rounded,
      ConnectionStageStatus.blocked => Icons.lock_rounded,
      ConnectionStageStatus.pending => Icons.circle_outlined,
      ConnectionStageStatus.active => null,
    };
    return Semantics(
      label: '${_stageLabel(stage.id, zh)} ${stage.status.name}',
      readOnly: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          border: Border.all(color: color.withValues(alpha: 0.45)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon == null)
              SizedBox(
                width: 17,
                height: 17,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else
              Icon(icon, size: 18, color: color),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                _stageLabel(stage.id, zh),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _stageLabel(ConnectionStageId? stage, bool zh) => switch (stage) {
  ConnectionStageId.livekit => 'LiveKit',
  ConnectionStageId.edge => 'Edge',
  ConnectionStageId.robotDiscovery => zh ? '机器人发现' : 'Robot discovery',
  ConnectionStageId.agent => 'Agent',
  ConnectionStageId.daemon => 'Daemon',
  null => zh ? '未知阶段' : 'Unknown stage',
};

String _retryLabel(ConnectionStageId? stage, bool zh) => switch (stage) {
  ConnectionStageId.edge => zh ? '重试 Edge' : 'Retry Edge',
  ConnectionStageId.robotDiscovery => zh ? '重新发现机器人' : 'Rediscover robot',
  ConnectionStageId.agent => zh ? '重试 Agent' : 'Retry Agent',
  ConnectionStageId.daemon => zh ? '启动 Daemon' : 'Start Daemon',
  _ => zh ? '重试 LiveKit' : 'Retry LiveKit',
};

class _OverviewStatusDeck extends StatelessWidget {
  const _OverviewStatusDeck({
    required this.connectionSummary,
    required this.copy,
    required this.onNavigate,
    required this.state,
  });

  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final ValueChanged<DesktopRouteId> onNavigate;
  final OverviewState state;

  @override
  Widget build(BuildContext context) {
    final control = _summaryById(state, 'summary.control_link');
    final media = _summaryById(state, 'summary.media');
    final safety = _summaryById(state, 'summary.safety');

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 900;
        final businessCards = compact
            ? Column(
                children: [
                  _OverviewBusinessCard(
                    icon: Icons.photo_camera_outlined,
                    item: media,
                    copy: copy,
                    onPressed: () => onNavigate(DesktopRouteId.media),
                    linkLabel: _localizedText(copy, '进入媒体', 'Open media'),
                    rows: _mediaRows(copy, state.snapshot),
                  ),
                  const SizedBox(height: 14),
                  _OverviewBusinessCard(
                    icon: Icons.shield_outlined,
                    item: safety,
                    copy: copy,
                    onPressed: null,
                    linkLabel: null,
                    rows: _safetyRows(copy, state.snapshot),
                  ),
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _OverviewBusinessCard(
                        icon: Icons.photo_camera_outlined,
                        item: media,
                        copy: copy,
                        onPressed: () => onNavigate(DesktopRouteId.media),
                        linkLabel: _localizedText(copy, '进入媒体', 'Open media'),
                        rows: _mediaRows(copy, state.snapshot),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: _OverviewBusinessCard(
                        icon: Icons.shield_outlined,
                        item: safety,
                        copy: copy,
                        onPressed: null,
                        linkLabel: null,
                        rows: _safetyRows(copy, state.snapshot),
                      ),
                    ),
                  ],
                ),
              );

        if (compact) {
          return Column(
            children: [
              _OverviewHeroCard(
                copy: copy,
                connectionSummary: connectionSummary,
                item: control,
                onDetails: () => onNavigate(DesktopRouteId.diagnostics),
                state: state,
              ),
              const SizedBox(height: 14),
              businessCards,
            ],
          );
        }

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 2,
                child: _OverviewHeroCard(
                  copy: copy,
                  connectionSummary: connectionSummary,
                  item: control,
                  onDetails: () => onNavigate(DesktopRouteId.diagnostics),
                  state: state,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(flex: 2, child: businessCards),
            ],
          ),
        );
      },
    );
  }
}

class _OverviewHeroCard extends StatelessWidget {
  const _OverviewHeroCard({
    required this.copy,
    required this.connectionSummary,
    required this.item,
    required this.onDetails,
    required this.state,
  });

  final AppCopy copy;
  final ConnectionSummary connectionSummary;
  final OverviewSummaryItem item;
  final VoidCallback onDetails;
  final OverviewState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final tone = _statusToneForConnection(connectionSummary.overall);
    final toneColor = tone.color(colors);
    final busy = connectionSummary.display.busy;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
        gradient: LinearGradient(
          colors: [
            toneColor.withValues(alpha: 0.18),
            colors.surface.withValues(alpha: 0.96),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _HeroStatusMark(tone: tone, busy: busy),
            const SizedBox(width: 26),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          _localizedText(copy, '系统状态', 'System status'),
                          style: TextStyle(
                            color: colors.textDim,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _OverviewLinkButton(
                        label: _localizedText(copy, '查看详情', 'View details'),
                        onPressed: onDetails,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _localizedConnectionValue(copy, connectionSummary.overall),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 42,
                    child: Text(
                      _connectionDetail(copy, connectionSummary, item),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.textMuted, height: 1.4),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      StatusPill(
                        label: 'Agent',
                        value: _agentStatusText(copy, state.snapshot),
                        tone: _agentStatusTone(state.snapshot),
                      ),
                      StatusPill(
                        label: 'Daemon',
                        value: _daemonStatusText(copy, state.snapshot),
                        tone: _daemonStatusTone(state.snapshot),
                      ),
                      StatusPill(
                        label: _localizedText(copy, '运行时间', 'Runtime'),
                        value: _runtimeText(copy, state),
                        tone: StatusTone.idle,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroStatusMark extends StatelessWidget {
  const _HeroStatusMark({required this.tone, required this.busy});

  final bool busy;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final color = tone.color(colors);
    return SizedBox.square(
      dimension: 128,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color.withValues(alpha: 0.75), width: 5),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.32),
              blurRadius: 28,
              spreadRadius: 4,
            ),
          ],
        ),
        child: Center(
          child: busy
              ? SizedBox.square(
                  dimension: 54,
                  child: CircularProgressIndicator(
                    strokeWidth: 4,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                )
              : Icon(Icons.check_rounded, size: 54, color: colors.text),
        ),
      ),
    );
  }
}

class _OverviewBusinessCard extends StatelessWidget {
  const _OverviewBusinessCard({
    required this.copy,
    required this.icon,
    required this.item,
    required this.linkLabel,
    required this.onPressed,
    required this.rows,
  });

  final AppCopy copy;
  final IconData icon;
  final OverviewSummaryItem item;
  final String? linkLabel;
  final VoidCallback? onPressed;
  final List<_InfoRowData> rows;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final tone = _statusTone(item.tone);
    final toneColor = tone.color(colors);
    return AppPanel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: toneColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: toneColor.withValues(alpha: 0.35)),
                ),
                child: SizedBox.square(
                  dimension: 42,
                  child: Icon(icon, color: toneColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _localizedSummaryLabel(copy, item),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              StatusIndicator(tone: tone, busy: item.recovering, size: 16),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            _localizedValue(copy, item),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _InfoRow(row: row),
            ),
          if (onPressed != null) ...[
            const SizedBox(height: 8),
            Divider(color: colors.border),
            _OverviewLinkButton(label: linkLabel!, onPressed: onPressed!),
          ],
        ],
      ),
    );
  }
}

class _OverviewLinkButton extends StatelessWidget {
  const _OverviewLinkButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      iconAlignment: IconAlignment.end,
      icon: const Icon(Icons.chevron_right_rounded, size: 18),
      label: Text(label),
    );
  }
}

class _InfoRowData {
  const _InfoRowData(this.label, this.value, {this.tone});

  final String label;
  final StatusTone? tone;
  final String value;
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.row});

  final _InfoRowData row;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Row(
      children: [
        Expanded(
          child: Text(row.label, style: TextStyle(color: colors.textMuted)),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  row.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (row.tone != null) ...[
                const SizedBox(width: 6),
                StatusIndicator(tone: row.tone!, size: 14),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _EventLogSplitPanel extends StatelessWidget {
  const _EventLogSplitPanel({
    required this.copy,
    required this.appEvents,
    required this.machineEvents,
    required this.onViewLogs,
  });

  final AppCopy copy;
  final List<EventLogEntry> appEvents;
  final List<EventLogEntry> machineEvents;
  final VoidCallback onViewLogs;

  @override
  Widget build(BuildContext context) {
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
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 980;
              final panels = [
                _EventLogList(
                  copy: copy,
                  title: _localizedText(copy, '应用日志', 'Application logs'),
                  events: appEvents,
                  onViewLogs: onViewLogs,
                ),
                _EventLogList(
                  copy: copy,
                  title: _localizedText(copy, '机器日志', 'Machine logs'),
                  events: machineEvents,
                  onViewLogs: onViewLogs,
                ),
              ];
              if (compact) {
                return Column(
                  children: [panels[0], const SizedBox(height: 12), panels[1]],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: panels[0]),
                  const SizedBox(width: 14),
                  Expanded(child: panels[1]),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _EventLogList extends StatelessWidget {
  const _EventLogList({
    required this.copy,
    required this.title,
    required this.events,
    required this.onViewLogs,
  });

  final AppCopy copy;
  final String title;
  final List<EventLogEntry> events;
  final VoidCallback onViewLogs;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final visibleEvents = events.take(5).toList(growable: false);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceAlt.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _OverviewLinkButton(
                  label: _localizedText(copy, '查看更多', 'View more'),
                  onPressed: onViewLogs,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.border),
          if (visibleEvents.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                copy.eventLogEmpty,
                style: TextStyle(color: colors.textMuted),
              ),
            )
          else
            for (final event in visibleEvents)
              _EventLogRow(copy: copy, event: event),
        ],
      ),
    );
  }
}

class _EventLogRow extends StatelessWidget {
  const _EventLogRow({required this.copy, required this.event});

  final AppCopy copy;
  final EventLogEntry event;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 64,
              child: Text(
                TimeOfDay.fromDateTime(event.timestamp).format(context),
                style: TextStyle(color: colors.textDim, fontSize: 12),
              ),
            ),
            StatusPill(
              label: _eventLevelLabel(event.level),
              value: _eventSourceLabel(event),
              tone: _eventLevelTone(event.level),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                event.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.textMuted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

OverviewSummaryItem _summaryById(OverviewState state, String id) {
  return state.summaries.firstWhere(
    (summary) => summary.id == id,
    orElse: () => OverviewSummaryItem(
      id: id,
      label: id,
      value: 'Unknown',
      detail: 'not requested',
      tone: OverviewSummaryTone.idle,
    ),
  );
}

String _heroDetail(AppCopy copy, OverviewSummaryItem item) {
  if (item.value == 'Ready') {
    return _localizedText(
      copy,
      'Reachy mini 准备就绪，所有系统运行正常。',
      'Reachy mini is ready and core systems are operating normally.',
    );
  }
  return _summaryDetail(copy, item);
}

String _localizedConnectionValue(AppCopy copy, ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => _localizedText(copy, '就绪', 'Ready'),
    ConnectionOverallStatus.degraded => copy.degraded,
    ConnectionOverallStatus.offline => copy.offline,
    ConnectionOverallStatus.probing => copy.probing,
    ConnectionOverallStatus.recovering => copy.recovering,
    ConnectionOverallStatus.fallback => copy.status.pollingFallback,
    ConnectionOverallStatus.timedOut => _localizedText(
      copy,
      '连接超时',
      'Connection timed out',
    ),
  };
}

String _connectionDetail(
  AppCopy copy,
  ConnectionSummary summary,
  OverviewSummaryItem fallback,
) {
  return switch (summary.overall) {
    ConnectionOverallStatus.online => _heroDetail(copy, fallback),
    ConnectionOverallStatus.degraded =>
      'Core services online; non-critical data degraded.',
    ConnectionOverallStatus.fallback =>
      'Live channel degraded; polling remains active.',
    ConnectionOverallStatus.recovering => 'Recovering core services.',
    ConnectionOverallStatus.probing => 'Confirming Agent and daemon status.',
    ConnectionOverallStatus.offline => copy.status.apiOffline,
    ConnectionOverallStatus.timedOut =>
      'Connection timed out; manual stage retry is required.',
  };
}

List<_InfoRowData> _mediaRows(AppCopy copy, MonitoringSnapshot? snapshot) {
  final media = _resultRecord(snapshot, 'daemon.media');
  final mixer = _resultRecord(snapshot, 'daemon.audio_mixer');
  final released = _boolText(
    copy,
    _boolValue(media, const ['released', 'media_released']),
  );
  final available = _boolText(copy, _boolValue(media, const ['available']));
  final activeSources =
      mixer?['activeSources'] ?? mixer?['active_sources'] ?? '-';
  final serviceOk = snapshot?.result('daemon.media')?.ok == true;
  return [
    _InfoRowData(_localizedText(copy, '已释放', 'Released'), released),
    _InfoRowData(_localizedText(copy, '可用', 'Available'), available),
    _InfoRowData(
      _localizedText(copy, '活动音源', 'Active sources'),
      activeSources.toString(),
    ),
    _InfoRowData(
      _localizedText(copy, '媒体服务', 'Media service'),
      serviceOk ? _localizedText(copy, '正常', 'Normal') : copy.unavailable,
      tone: serviceOk ? StatusTone.good : StatusTone.warn,
    ),
  ];
}

List<_InfoRowData> _safetyRows(AppCopy copy, MonitoringSnapshot? snapshot) {
  final runningMoves = snapshot?.result('daemon.running_moves')?.data;
  final runningMoveCount = runningMoves is List ? runningMoves.length : 0;
  final safe = runningMoveCount == 0;
  return [
    _InfoRowData(
      _localizedText(copy, 'daemon 动作', 'Daemon moves'),
      '$runningMoveCount',
    ),
    _InfoRowData(
      _localizedText(copy, '安全等级', 'Safety level'),
      safe ? copy.safety : _localizedText(copy, '注意', 'Attention'),
      tone: safe ? StatusTone.good : StatusTone.warn,
    ),
  ];
}

String _agentStatusText(AppCopy copy, MonitoringSnapshot? snapshot) {
  final result = snapshot?.result('agent.health');
  if (result == null) return '-';
  if (!result.ok) return copy.offline;
  final record = _recordFrom(result.data);
  if (record == null || record.isEmpty) return copy.online;
  return '${record.length}';
}

StatusTone _agentStatusTone(MonitoringSnapshot? snapshot) {
  final result = snapshot?.result('agent.health');
  if (result == null) return StatusTone.idle;
  return result.ok ? StatusTone.good : StatusTone.bad;
}

String _daemonStatusText(AppCopy copy, MonitoringSnapshot? snapshot) {
  final result = snapshot?.result('daemon.status');
  final record = _recordFrom(result?.data);
  if (result == null) return '-';
  if (!result.ok) return copy.offline;
  if (_boolValue(record, const ['running', 'started', 'is_running']) == true) {
    return _localizedText(copy, '运行中', 'Running');
  }
  final state = record?['state'] ?? record?['status'];
  if (state != null && state.toString().trim().isNotEmpty) {
    return state.toString();
  }
  return copy.online;
}

StatusTone _daemonStatusTone(MonitoringSnapshot? snapshot) {
  final result = snapshot?.result('daemon.status');
  if (result == null) return StatusTone.idle;
  return result.ok ? StatusTone.good : StatusTone.bad;
}

String _runtimeText(AppCopy copy, OverviewState state) {
  final record = _resultRecord(state.snapshot, 'daemon.status');
  final seconds = _intValue(
    record?['uptime_seconds'] ?? record?['uptimeSeconds'] ?? record?['uptime'],
  );
  if (seconds != null && seconds >= 0) return _formatDuration(seconds);
  return '-';
}

Map<String, Object?>? _resultRecord(MonitoringSnapshot? snapshot, String id) {
  return _recordFrom(snapshot?.result(id)?.data);
}

Map<String, Object?>? _recordFrom(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

String _boolText(AppCopy copy, bool? value) {
  return switch (value) {
    true => _localizedText(copy, 'true', 'true'),
    false => _localizedText(copy, 'false', 'false'),
    null => '-',
  };
}

bool? _boolValue(Map<String, Object?>? record, List<String> keys) {
  if (record == null) return null;
  for (final key in keys) {
    final value = record[key];
    if (value is bool) return value;
    if (value is num) return value > 0;
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if (['true', 'yes', 'ok', 'running', 'ready'].contains(normalized)) {
        return true;
      }
      if (['false', 'no', 'offline', 'stopped', 'error'].contains(normalized)) {
        return false;
      }
    }
  }
  return null;
}

int? _intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

String _formatDuration(int seconds) {
  final duration = Duration(seconds: seconds);
  final days = duration.inDays;
  final hours = duration.inHours.remainder(24).toString().padLeft(2, '0');
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final secs = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (days > 0) return '${days}d $hours:$minutes:$secs';
  return '$hours:$minutes:$secs';
}

String _localizedSummaryLabel(AppCopy copy, OverviewSummaryItem item) {
  return switch (item.id) {
    'summary.control_link' => _localizedText(copy, '控制链路', 'Control link'),
    'summary.media' => _localizedText(copy, '媒体', 'Media'),
    'summary.safety' => _localizedText(copy, '安全', 'Safety'),
    _ => item.label,
  };
}

String _localizedValue(AppCopy copy, OverviewSummaryItem item) {
  return switch (item.value) {
    'Connected' => copy.online,
    'Connecting' => _localizedText(copy, '连接中', 'Connecting'),
    'Confirming' => _localizedText(copy, '正在确认', 'Confirming'),
    'Recovering' => copy.recovering,
    'Offline' => copy.offline,
    'Waiting' => copy.probing,
    'No response' => copy.offline,
    'Unknown' => copy.unknown,
    'Idle' => _localizedText(copy, '空闲', 'Idle'),
    'Running' => _localizedText(copy, '运行中', 'Running'),
    'Reported' => _localizedText(copy, '已上报', 'Reported'),
    'Ready' => _localizedText(copy, '就绪', 'Ready'),
    'Released' => _localizedText(copy, '已释放', 'Released'),
    'Unavailable' => copy.unavailable,
    'Motion active' => _localizedText(copy, '有动作运行', 'Motion active'),
    'No active move' => _localizedText(copy, '无活动动作', 'No active move'),
    _ => item.value,
  };
}

String _summaryDetail(AppCopy copy, OverviewSummaryItem item) {
  final detail = _localizedDetail(copy, item.detail);
  if (item.recovering) return detail;
  if (!item.stale) return detail;
  return '${_localizedText(copy, '上次稳定读数', 'Last stable reading')} · $detail';
}

String _localizedDetail(AppCopy copy, String detail) {
  if (copy.language == AppLanguage.en) return detail;
  if (detail == 'attempting to reconnect') return '正在尝试连接';
  if (detail == 'confirming daemon status') return '正在确认 daemon 状态';
  if (detail == 'confirming media status') return '正在确认媒体状态';
  if (detail == 'confirming safety status') return '正在确认安全状态';
  if (detail == 'waiting for snapshot') return '等待快照';
  if (detail == 'no command service in Phase 3') return '命令服务已在第 5 阶段接入';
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
      .replaceAll('last stable:', '上次稳定读数:')
      .replaceAll('status:', '状态:')
      .replaceAll('connected:', '连接:')
      .replaceAll('running:', '运行:')
      .replaceAll('mode:', '模式:')
      .replaceAll('name:', '名称:')
      .replaceAll('released:', '已释放:')
      .replaceAll('available:', '可用:')
      .replaceAll('audiblePathReady:', '可发声路径:')
      .replaceAll('activeSources:', '活动音源:')
      .replaceAll('lastError:', '最后错误:');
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

StatusTone _statusToneForConnection(ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => StatusTone.good,
    ConnectionOverallStatus.degraded => StatusTone.warn,
    ConnectionOverallStatus.offline => StatusTone.bad,
    ConnectionOverallStatus.probing => StatusTone.info,
    ConnectionOverallStatus.recovering => StatusTone.info,
    ConnectionOverallStatus.fallback => StatusTone.warn,
    ConnectionOverallStatus.timedOut => StatusTone.bad,
  };
}

String _eventLevelLabel(EventLogLevel level) {
  return switch (level) {
    EventLogLevel.info => 'INFO',
    EventLogLevel.warn => 'WARN',
    EventLogLevel.error => 'ERROR',
  };
}

String _eventSourceLabel(EventLogEntry event) {
  if (event.source != null && event.category != null) {
    return '${event.source} · ${event.category}';
  }
  if (event.source != null) return event.source!;
  if (event.commandId != null) return event.commandId!;
  if (event.tags.isNotEmpty) return event.tags.join(', ');
  return event.domain.name;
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
