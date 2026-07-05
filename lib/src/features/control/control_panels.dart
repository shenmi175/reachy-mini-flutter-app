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
    required this.controlsLocked,
    required this.copy,
    required this.daemonStartAvailable,
    required this.onCommand,
    required this.runtimeMode,
    this.title,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppConfig config;
  final bool controlsLocked;
  final AppCopy copy;
  final bool daemonStartAvailable;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final reconnectLabel = _commandLabel(copy, ReachyCommandId.daemonStart);
    final restartDaemonLabel = _commandLabel(
      copy,
      ReachyCommandId.daemonRestart,
    );
    final restartAgentLabel = _commandLabel(copy, ReachyCommandId.agentRestart);
    final deepStandbyLabel = _commandLabel(copy, ReachyCommandId.deepStandby);
    final resumeLabel = _commandLabel(copy, ReachyCommandId.resume);
    final enableMotorsLabel = _commandLabel(copy, ReachyCommandId.motorsEnable);
    final disableMotorsLabel = _commandLabel(
      copy,
      ReachyCommandId.motorsDisable,
    );
    final showDaemonStart = daemonStartAvailable;
    final showResume = runtimeMode == RuntimeMode.deepStandby;
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title ?? copy.safety,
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
              if (showDaemonStart)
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
                buttonKey: const ValueKey('command-daemon-restart'),
                icon: Icons.restart_alt_rounded,
                label: restartDaemonLabel,
                destructive: true,
                enabled: _canExecute(ReachyCommandId.daemonRestart),
                busy: commandState.isBusy(ReachyCommandId.daemonRestart.value),
                onPressed: () => onCommand(
                  context,
                  buildDaemonRestartCommand(),
                  label: restartDaemonLabel,
                  requiresConfirmation: true,
                ),
              ),
              _CommandButton(
                buttonKey: const ValueKey('command-agent-restart'),
                icon: Icons.sync_problem_rounded,
                label: restartAgentLabel,
                destructive: true,
                enabled: _canExecute(ReachyCommandId.agentRestart),
                busy: commandState.isBusy(ReachyCommandId.agentRestart.value),
                onPressed: () => onCommand(
                  context,
                  buildAgentRestartCommand(),
                  label: restartAgentLabel,
                  requiresConfirmation: true,
                ),
              ),
              if (!showResume)
                _CommandButton(
                  buttonKey: const ValueKey('command-deep-standby'),
                  icon: Icons.pause_circle_outline_rounded,
                  label: deepStandbyLabel,
                  destructive: true,
                  enabled: _canExecute(ReachyCommandId.deepStandby),
                  busy: commandState.isBusy(ReachyCommandId.deepStandby.value),
                  onPressed: () => onCommand(
                    context,
                    buildDeepStandbyCommand(buildSleepPolicyParams(config)),
                    label: deepStandbyLabel,
                    requiresConfirmation: true,
                  ),
                ),
              if (showResume)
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
              if (!showResume)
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
              if (!showResume)
                _CommandButton(
                  buttonKey: const ValueKey('command-motors-disable'),
                  icon: Icons.power_settings_new_rounded,
                  label: disableMotorsLabel,
                  enabled: _canExecute(ReachyCommandId.motorsDisable),
                  busy: commandState.isBusy(
                    ReachyCommandId.motorsDisable.value,
                  ),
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
            controlsLocked: controlsLocked,
          ),
        ],
      ),
    );
  }

  bool _canExecute(ReachyCommandId commandId) {
    if (controlsLocked) return false;
    if (!agentOnline) return false;
    if (commandState.isBusy(commandId.value)) return false;
    if (commandId == ReachyCommandId.stopAll) return true;
    if (commandState.busy) return false;
    if (commandId == ReachyCommandId.daemonStart) {
      return daemonStartAvailable;
    }
    if (commandId == ReachyCommandId.daemonRestart) {
      return runtimeMode != RuntimeMode.deepStandby;
    }
    if (commandId == ReachyCommandId.agentRestart) {
      return true;
    }
    if (commandId == ReachyCommandId.resume) {
      return runtimeMode == RuntimeMode.deepStandby;
    }
    if (runtimeMode == RuntimeMode.deepStandby) {
      return false;
    }
    return true;
  }
}

class MotorModeControls extends StatelessWidget {
  const MotorModeControls({
    super.key,
    required this.agentOnline,
    required this.commandState,
    required this.controlsLocked,
    required this.copy,
    required this.onCommand,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final CommandState commandState;
  final bool controlsLocked;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final blocked = runtimeMode == RuntimeMode.deepStandby || controlsLocked;
    final enableLabel = _commandLabel(copy, ReachyCommandId.motorsEnable);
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
              label: controlsLocked ? copy.recovering : copy.control.blocked,
              value: controlsLocked
                  ? copy.controlsLockedDetail
                  : copy.control.resumeBeforeMotorMode,
              tone: StatusTone.warn,
              busy: controlsLocked,
              expanded: true,
            ),
          ],
        ],
      ),
    );
  }

  bool _canExecute(ReachyCommandId commandId) {
    if (controlsLocked) return false;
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
    required this.controlsLocked,
  });

  final AppCopy copy;
  final CommandState state;
  final bool agentOnline;
  final bool controlsLocked;

  @override
  Widget build(BuildContext context) {
    if (controlsLocked) {
      return StatusPill(
        icon: Icons.lock_clock_outlined,
        label: _localizedText(copy, '鍛戒护', 'Commands'),
        value: copy.controlsLockedDetail,
        tone: StatusTone.warn,
        busy: true,
        expanded: true,
      );
    }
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
        busy: true,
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
      final message = state.lastResult?.message;
      return StatusPill(
        icon: Icons.check_circle_outline_rounded,
        label: _localizedText(copy, '上次命令', 'Last command'),
        value: message == null || message == 'ok'
            ? copy.status.completed
            : message,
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

String _commandLabel(AppCopy copy, ReachyCommandId commandId) {
  return switch (commandId) {
    ReachyCommandId.stopAll => copy.stopAll,
    ReachyCommandId.daemonStart => copy.control.reconnectDaemon,
    ReachyCommandId.daemonRestart => copy.control.restartDaemon,
    ReachyCommandId.agentRestart => copy.control.restartAgent,
    ReachyCommandId.deepStandby => copy.control.deepStandby,
    ReachyCommandId.resume => copy.control.resume,
    ReachyCommandId.motorsEnable => copy.control.enableMotors,
    ReachyCommandId.motorsDisable => copy.control.disableMotors,
    ReachyCommandId.audioReadOutputVolume => copy.media.outputVolume,
    ReachyCommandId.audioSetOutputVolume => copy.media.outputVolume,
    ReachyCommandId.audioSetMicrophoneVolume => copy.media.microphoneVolume,
    ReachyCommandId.audioRouteDefault => copy.media.setDefaultRoute,
    ReachyCommandId.audioRepairRestartUserAudio => copy.media.repairAudio,
    ReachyCommandId.bluetoothPairingStart => copy.media.startPairing,
    ReachyCommandId.bluetoothPairingStop => copy.media.stopPairing,
    ReachyCommandId.bluetoothDeviceTrust => copy.media.trustDevice,
    ReachyCommandId.bluetoothDeviceConnect => copy.media.connectDevice,
    ReachyCommandId.bluetoothDeviceDisconnect => copy.media.disconnectDevice,
    ReachyCommandId.bluetoothDeviceForget => copy.media.forgetDevice,
    ReachyCommandId.mediaBluetoothAudioStart => copy.media.startBluetoothAudio,
    ReachyCommandId.mediaBluetoothAudioStop => copy.media.stopBluetoothAudio,
    ReachyCommandId.mediaBluetoothAudioStatus => copy.media.daemonAudioMixer,
    ReachyCommandId.mediaCameraRuntimeStart => copy.media.startCameraLive,
    ReachyCommandId.mediaCameraRuntimeStop => copy.media.stopCameraLive,
    ReachyCommandId.mediaCameraRuntimeStatus => copy.media.camera,
    ReachyCommandId.mediaWebRtcPttStart => copy.media.holdToTalk,
    ReachyCommandId.mediaWebRtcPttStop => copy.media.holdToTalk,
    ReachyCommandId.mediaClearIncomingAudio => copy.media.webRtcAudio,
    ReachyCommandId.mediaAudioMixerClear => copy.media.clearAudioMixer,
  };
}

String _localizedText(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}
