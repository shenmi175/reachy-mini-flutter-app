import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../app/connection_summary.dart';
import '../../features/control/command_controller.dart';
import '../../features/control/control_panels.dart';
import '../../services/commands/reachy_command_models.dart';
import '../../services/monitoring/runtime_mode.dart';
import '../../services/monitoring/telemetry_models.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'live_monitoring_controller.dart';

class MotorsPage extends StatelessWidget {
  const MotorsPage({
    super.key,
    required this.agentOnline,
    required this.commandState,
    required this.connectionSummary,
    required this.controlsLocked,
    required this.copy,
    required this.liveState,
    required this.onCommand,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final CommandState commandState;
  final ConnectionSummary connectionSummary;
  final bool controlsLocked;
  final AppCopy copy;
  final LiveMonitoringState liveState;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final motors = liveState.motors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppPanel(
          child: Row(
            children: [
              Expanded(
                child: StatusPill(
                  icon: Icons.monitor_heart_outlined,
                  label: copy.status.connection,
                  value: _connectionStatusLabel(
                    copy,
                    connectionSummary.overall,
                  ),
                  tone: connectionSummary.tone,
                  busy: _isBusyStatus(connectionSummary.overall),
                  expanded: true,
                ),
              ),
              const SizedBox(width: 12),
              ActionButton(
                icon: Icons.stop_circle_outlined,
                label: copy.stopAll,
                destructive: true,
                onPressed:
                    agentOnline &&
                        !controlsLocked &&
                        !commandState.isBusy(ReachyCommandId.stopAll.value)
                    ? () => onCommand(
                        context,
                        buildStopAllCommand(),
                        label: copy.stopAll,
                        requiresConfirmation: false,
                      )
                    : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MotorModeControls(
          agentOnline: agentOnline,
          commandState: commandState,
          controlsLocked: controlsLocked,
          copy: copy,
          onCommand: onCommand,
          runtimeMode: runtimeMode,
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: motors.isEmpty
              ? EmptyState(
                  icon: Icons.precision_manufacturing_outlined,
                  title: copy.control.noMotorTelemetry,
                  description: copy.control.noMotorTelemetryDetail,
                  action: StatusPill(
                    label: copy.control.mode,
                    value: _localizedText(copy, '只读', 'read-only'),
                    tone: StatusTone.idle,
                  ),
                )
              : _MotorTable(copy: copy, motors: motors),
        ),
      ],
    );
  }
}

class _MotorTable extends StatelessWidget {
  const _MotorTable({required this.copy, required this.motors});

  final AppCopy copy;
  final List<MotorRow> motors;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          copy.control.motorRuntime,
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
              DataColumn(label: Text(copy.control.name)),
              DataColumn(label: Text(copy.control.position)),
              DataColumn(label: Text(copy.control.target)),
              DataColumn(label: Text(copy.control.temperature)),
              DataColumn(label: Text(copy.control.voltage)),
              DataColumn(label: Text(copy.control.mode)),
              DataColumn(label: Text(copy.control.stiffness)),
            ],
            rows: [
              for (final motor in motors)
                DataRow(
                  cells: [
                    DataCell(
                      Text(
                        motor.name,
                        style: TextStyle(
                          color: colors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    DataCell(Text(_number(motor.position, suffix: ' deg'))),
                    DataCell(Text(_number(motor.target, suffix: ' deg'))),
                    DataCell(Text(_number(motor.temperatureC, suffix: ' C'))),
                    DataCell(Text(_number(motor.voltage, suffix: ' V'))),
                    DataCell(
                      StatusPill(
                        label: copy.control.state,
                        value: motor.mode ?? 'unknown',
                        tone: _modeTone(motor.mode),
                      ),
                    ),
                    DataCell(Text(_stiffText(copy, motor.stiff))),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

String _number(double? value, {required String suffix}) {
  if (value == null) return '-';
  return '${value.toStringAsFixed(2)}$suffix';
}

String _localizedText(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}

String _connectionStatusLabel(AppCopy copy, ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => copy.online,
    ConnectionOverallStatus.degraded => copy.degraded,
    ConnectionOverallStatus.offline => copy.offline,
    ConnectionOverallStatus.probing => copy.probing,
    ConnectionOverallStatus.recovering => copy.recovering,
    ConnectionOverallStatus.fallback => copy.status.pollingFallback,
  };
}

bool _isBusyStatus(ConnectionOverallStatus status) {
  return status == ConnectionOverallStatus.probing ||
      status == ConnectionOverallStatus.recovering;
}

String _stiffText(AppCopy copy, bool? stiff) {
  if (stiff == null) return '-';
  if (copy.language == AppLanguage.zh) return stiff ? '刚性' : '柔顺';
  return stiff ? 'stiff' : 'compliant';
}

StatusTone _modeTone(String? value) {
  final normalized = value?.toLowerCase() ?? '';
  if (normalized.contains('error') || normalized.contains('fault')) {
    return StatusTone.bad;
  }
  if (normalized.contains('moving') || normalized.contains('active')) {
    return StatusTone.warn;
  }
  if (normalized.contains('ready') ||
      normalized.contains('idle') ||
      normalized.contains('ok')) {
    return StatusTone.good;
  }
  return StatusTone.idle;
}
