import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../services/commands/reachy_command_models.dart';
import '../../services/monitoring/runtime_mode.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'command_controller.dart';

typedef CommandIntentHandler =
    Future<void> Function(
      BuildContext context,
      ReachyCommandRequest request, {
      required String label,
      required bool requiresConfirmation,
    });

class SafetyControlsPanel extends StatelessWidget {
  const SafetyControlsPanel({
    super.key,
    required this.agentOnline,
    required this.commandState,
    required this.config,
    required this.copy,
    required this.onCommand,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppConfig config;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final reconnectLabel = _commandLabel(copy, ReachyCommandId.daemonStart);
    final deepStandbyLabel = _commandLabel(copy, ReachyCommandId.deepStandby);
    final resumeLabel = _commandLabel(copy, ReachyCommandId.resume);
    final enableMotorsLabel = _commandLabel(copy, ReachyCommandId.motorsEnable);
    final gravityLabel = _commandLabel(
      copy,
      ReachyCommandId.motorsGravityCompensation,
    );
    final disableMotorsLabel = _commandLabel(
      copy,
      ReachyCommandId.motorsDisable,
    );
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            copy.safety,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            copy.control.commandPath,
            style: TextStyle(color: context.consoleColors.textMuted),
          ),
          const SizedBox(height: 14),
          StatusPill(
            icon: Icons.shield_outlined,
            label: copy.status.runtime,
            value: _runtimeLabel(copy, runtimeMode),
            tone: _runtimeTone(runtimeMode),
            expanded: true,
          ),
          const SizedBox(height: 10),
          StatusPill(
            icon: Icons.lock_outline_rounded,
            label: 'LAN/VPN',
            value: copy.privateNote,
            tone: StatusTone.warn,
            expanded: true,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _CommandButton(
                buttonKey: const ValueKey('command-stop-all'),
                icon: Icons.stop_circle_outlined,
                label: copy.stopAll,
                destructive: true,
                enabled: _canExecute(ReachyCommandId.stopAll),
                busy: commandState.isBusy(ReachyCommandId.stopAll.value),
                onPressed: () => onCommand(
                  context,
                  buildStopAllCommand(),
                  label: copy.stopAll,
                  requiresConfirmation: false,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('command-daemon-start'),
                icon: Icons.wifi_tethering_rounded,
                label: reconnectLabel,
                enabled: _canExecute(ReachyCommandId.daemonStart),
                busy: commandState.isBusy(ReachyCommandId.daemonStart.value),
                onPressed: () => onCommand(
                  context,
                  buildDaemonStartCommand(),
                  label: reconnectLabel,
                  requiresConfirmation: false,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('command-deep-standby'),
                icon: Icons.pause_circle_outline_rounded,
                label: deepStandbyLabel,
                enabled:
                    runtimeMode != RuntimeMode.deepStandby &&
                    _canExecute(ReachyCommandId.deepStandby),
                busy: commandState.isBusy(ReachyCommandId.deepStandby.value),
                onPressed: () => onCommand(
                  context,
                  buildDeepStandbyCommand(buildSleepPolicyParams(config)),
                  label: deepStandbyLabel,
                  requiresConfirmation: true,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('command-resume'),
                icon: Icons.play_circle_outline_rounded,
                label: resumeLabel,
                enabled: _canExecute(ReachyCommandId.resume),
                busy: commandState.isBusy(ReachyCommandId.resume.value),
                onPressed: () => onCommand(
                  context,
                  buildResumeCommand(config.resumeOutputVolume),
                  label: resumeLabel,
                  requiresConfirmation: true,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('command-motors-enable'),
                icon: Icons.bolt_rounded,
                label: enableMotorsLabel,
                enabled: _canExecute(ReachyCommandId.motorsEnable),
                busy: commandState.isBusy(ReachyCommandId.motorsEnable.value),
                onPressed: () => onCommand(
                  context,
                  buildMotorModeCommand(ReachyMotorMode.enabled),
                  label: enableMotorsLabel,
                  requiresConfirmation: true,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('command-motors-gravity'),
                icon: Icons.balance_rounded,
                label: copy.control.gravityCompensation,
                enabled: _canExecute(ReachyCommandId.motorsGravityCompensation),
                busy: commandState.isBusy(
                  ReachyCommandId.motorsGravityCompensation.value,
                ),
                onPressed: () => onCommand(
                  context,
                  buildMotorModeCommand(ReachyMotorMode.gravityCompensation),
                  label: gravityLabel,
                  requiresConfirmation: true,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('command-motors-disable'),
                icon: Icons.power_settings_new_rounded,
                label: disableMotorsLabel,
                enabled: _canExecute(ReachyCommandId.motorsDisable),
                busy: commandState.isBusy(ReachyCommandId.motorsDisable.value),
                onPressed: () => onCommand(
                  context,
                  buildMotorModeCommand(ReachyMotorMode.disabled),
                  label: disableMotorsLabel,
                  requiresConfirmation: false,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _CommandStatus(
            copy: copy,
            state: commandState,
            agentOnline: agentOnline,
          ),
        ],
      ),
    );
  }

  bool _canExecute(ReachyCommandId commandId) {
    if (!agentOnline) return false;
    if (commandState.isBusy(commandId.value)) return false;
    if (commandId == ReachyCommandId.stopAll) return true;
    if (commandState.busy) return false;
    if (runtimeMode == RuntimeMode.deepStandby) {
      return commandId == ReachyCommandId.resume ||
          commandId == ReachyCommandId.daemonStart;
    }
    return true;
  }
}

class MotorModeControls extends StatelessWidget {
  const MotorModeControls({
    super.key,
    required this.agentOnline,
    required this.commandState,
    required this.copy,
    required this.onCommand,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final blocked = runtimeMode == RuntimeMode.deepStandby;
    final enableLabel = _commandLabel(copy, ReachyCommandId.motorsEnable);
    final gravityLabel = _commandLabel(
      copy,
      ReachyCommandId.motorsGravityCompensation,
    );
    final disableLabel = _commandLabel(copy, ReachyCommandId.motorsDisable);
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            copy.control.motorControls,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _CommandButton(
                buttonKey: const ValueKey('motors-enable'),
                icon: Icons.bolt_rounded,
                label: copy.control.enableMotors,
                enabled: !blocked && _canExecute(ReachyCommandId.motorsEnable),
                busy: commandState.isBusy(ReachyCommandId.motorsEnable.value),
                onPressed: () => onCommand(
                  context,
                  buildMotorModeCommand(ReachyMotorMode.enabled),
                  label: enableLabel,
                  requiresConfirmation: true,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('motors-gravity'),
                icon: Icons.balance_rounded,
                label: copy.control.gravityCompensation,
                enabled:
                    !blocked &&
                    _canExecute(ReachyCommandId.motorsGravityCompensation),
                busy: commandState.isBusy(
                  ReachyCommandId.motorsGravityCompensation.value,
                ),
                onPressed: () => onCommand(
                  context,
                  buildMotorModeCommand(ReachyMotorMode.gravityCompensation),
                  label: gravityLabel,
                  requiresConfirmation: true,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('motors-disable'),
                icon: Icons.power_settings_new_rounded,
                label: copy.control.disableMotors,
                enabled: !blocked && _canExecute(ReachyCommandId.motorsDisable),
                busy: commandState.isBusy(ReachyCommandId.motorsDisable.value),
                onPressed: () => onCommand(
                  context,
                  buildMotorModeCommand(ReachyMotorMode.disabled),
                  label: disableLabel,
                  requiresConfirmation: false,
                ),
              ),
            ],
          ),
          if (blocked) ...[
            const SizedBox(height: 10),
            StatusPill(
              icon: Icons.lock_outline_rounded,
              label: copy.control.blocked,
              value: copy.control.resumeBeforeMotorMode,
              tone: StatusTone.warn,
              expanded: true,
            ),
          ],
        ],
      ),
    );
  }

  bool _canExecute(ReachyCommandId commandId) {
    if (!agentOnline) return false;
    if (commandState.isBusy(commandId.value)) return false;
    return !commandState.busy;
  }
}

class _CommandButton extends StatelessWidget {
  const _CommandButton({
    this.buttonKey,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.busy,
    required this.onPressed,
    this.destructive = false,
  });

  final Key? buttonKey;
  final IconData icon;
  final String label;
  final bool enabled;
  final bool busy;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return ActionButton(
      key: buttonKey,
      icon: busy ? Icons.hourglass_top_rounded : icon,
      label: busy ? '$label...' : label,
      destructive: destructive,
      onPressed: enabled && !busy ? onPressed : null,
    );
  }
}

class _CommandStatus extends StatelessWidget {
  const _CommandStatus({
    required this.copy,
    required this.state,
    required this.agentOnline,
  });

  final AppCopy copy;
  final CommandState state;
  final bool agentOnline;

  @override
  Widget build(BuildContext context) {
    if (!agentOnline) {
      return StatusPill(
        icon: Icons.cloud_off_outlined,
        label: _localizedText(copy, '命令', 'Commands'),
        value: copy.status.apiOffline,
        tone: StatusTone.bad,
        expanded: true,
      );
    }
    if (state.busyCommandId != null) {
      return StatusPill(
        icon: Icons.hourglass_top_rounded,
        label: _localizedText(copy, '执行中', 'Running'),
        value: state.busyCommandId!,
        tone: StatusTone.info,
        expanded: true,
      );
    }
    if (state.lastError != null) {
      return StatusPill(
        icon: Icons.error_outline_rounded,
        label: _localizedText(copy, '上次命令', 'Last command'),
        value: state.lastError!,
        tone: StatusTone.bad,
        expanded: true,
      );
    }
    if (state.lastSuccessAt != null) {
      return StatusPill(
        icon: Icons.check_circle_outline_rounded,
        label: _localizedText(copy, '上次命令', 'Last command'),
        value: copy.status.completed,
        tone: StatusTone.good,
        expanded: true,
      );
    }
    return StatusPill(
      icon: Icons.lock_open_rounded,
      label: _localizedText(copy, '命令', 'Commands'),
      value: copy.status.ready,
      tone: StatusTone.idle,
      expanded: true,
    );
  }
}

String _runtimeLabel(AppCopy copy, RuntimeMode mode) {
  return switch (mode) {
    RuntimeMode.active => _localizedText(copy, '运行中', 'active'),
    RuntimeMode.deepStandby => _localizedText(copy, '深度待机', 'deep standby'),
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

String _commandLabel(AppCopy copy, ReachyCommandId commandId) {
  return switch (commandId) {
    ReachyCommandId.stopAll => copy.stopAll,
    ReachyCommandId.daemonStart => copy.control.reconnectDaemon,
    ReachyCommandId.deepStandby => copy.control.deepStandby,
    ReachyCommandId.resume => copy.control.resume,
    ReachyCommandId.motorsEnable => copy.control.enableMotors,
    ReachyCommandId.motorsGravityCompensation =>
      copy.control.gravityCompensation,
    ReachyCommandId.motorsDisable => copy.control.disableMotors,
  };
}

String _localizedText(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}

StatusTone _runtimeTone(RuntimeMode mode) {
  return switch (mode) {
    RuntimeMode.active => StatusTone.good,
    RuntimeMode.deepStandby => StatusTone.warn,
    RuntimeMode.daemonUnreachable => StatusTone.bad,
    RuntimeMode.testbenchOffline => StatusTone.warn,
  };
}
