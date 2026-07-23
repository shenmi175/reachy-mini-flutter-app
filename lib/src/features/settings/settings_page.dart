import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../app/connection_summary.dart';
import '../../core/config/app_config.dart';
import '../../features/control/command_controller.dart';
import '../../features/control/control_panels.dart';
import '../../features/overview/overview_controller.dart';
import '../../services/commands/reachy_command_models.dart';
import '../../services/monitoring/runtime_mode.dart';
import '../../services/runtime/edge_runtime_controller.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'settings_controller.dart';
import 'settings_models.dart';

enum SettingsSection { backend, device, audio, motors }

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.commandState,
    required this.config,
    required this.connectionSummary,
    required this.controller,
    required this.copy,
    required this.onCommand,
    required this.overviewState,
    required this.runtimeMode,
    required this.edgeRuntimeState,
    required this.edgeRecoverySupported,
    required this.onBackendToggle,
    required this.onBackendRestart,
    required this.onRepairStartupPolicy,
  });

  final CommandState commandState;
  final AppConfig config;
  final ConnectionSummary connectionSummary;
  final SettingsController controller;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final OverviewState overviewState;
  final RuntimeMode runtimeMode;
  final EdgeRuntimeState edgeRuntimeState;
  final bool edgeRecoverySupported;
  final VoidCallback onBackendToggle;
  final VoidCallback onBackendRestart;
  final VoidCallback onRepairStartupPolicy;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  SettingsSection _section = SettingsSection.backend;
  double? _outputVolume;
  double? _microphoneVolume;
  bool _editingOutput = false;
  bool _editingMicrophone = false;

  SettingsViewData get _data => SettingsViewData.fromSources(
    snapshot: widget.overviewState.snapshot,
    latestEdgeResult: widget.overviewState.latestProbeSnapshot?.result(
      'edge.status',
    ),
    edgeStale: widget.overviewState.staleEndpointIds.contains('edge.status'),
    runtime: widget.edgeRuntimeState,
  );

  bool get _edgeAvailable => _data.edgeConnection.usable;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _edgeAvailable) {
        unawaited(
          widget.controller.discoverRobots(widget.config, force: false),
        );
      }
    });
    _syncVolumes();
  }

  void _handleControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasAvailable = SettingsViewData.fromSources(
      snapshot: oldWidget.overviewState.snapshot,
      latestEdgeResult: oldWidget.overviewState.latestProbeSnapshot?.result(
        'edge.status',
      ),
      edgeStale: oldWidget.overviewState.staleEndpointIds.contains(
        'edge.status',
      ),
      runtime: oldWidget.edgeRuntimeState,
    ).edgeConnection.usable;
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      widget.controller.addListener(_handleControllerChanged);
    }
    if (!wasAvailable && _edgeAvailable && !widget.controller.robots.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _edgeAvailable && !widget.controller.robots.busy) {
          unawaited(
            widget.controller.discoverRobots(widget.config, force: false),
          );
        }
      });
    }
    _syncVolumes();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    super.dispose();
  }

  void _syncVolumes() {
    final data = _data;
    if (!_editingOutput) {
      _outputVolume = data.outputVolume?.toDouble();
    }
    if (!_editingMicrophone) {
      _microphoneVolume = data.microphoneVolume?.toDouble();
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 900;
    final content = switch (_section) {
      SettingsSection.backend => _BackendSection(
        copy: widget.copy,
        state: widget.edgeRuntimeState,
        recoverySupported: widget.edgeRecoverySupported,
        onToggle: widget.onBackendToggle,
        onRestart: widget.onBackendRestart,
        onRepairStartupPolicy: widget.onRepairStartupPolicy,
      ),
      SettingsSection.device => _DeviceSection(
        copy: widget.copy,
        data: _data,
        config: widget.config,
        controller: widget.controller,
        edgeAvailable: _edgeAvailable,
      ),
      SettingsSection.audio => _buildAudioSection(context),
      SettingsSection.motors => _buildMotorSection(context),
    };
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTabs(
            copy: widget.copy,
            selected: _section,
            onSelected: (value) => setState(() => _section = value),
          ),
          const SizedBox(height: 14),
          content,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 230,
          child: _SectionNavigation(
            copy: widget.copy,
            selected: _section,
            onSelected: (value) => setState(() => _section = value),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(child: content),
      ],
    );
  }

  Widget _buildAudioSection(BuildContext context) {
    final copy = widget.copy.settings;
    final agentReady = widget.connectionSummary.authority.commandReady;
    final blocked =
        !agentReady ||
        widget.connectionSummary.authority.controlsLocked ||
        widget.runtimeMode == RuntimeMode.deepStandby;
    final outputBusy = widget.commandState.isBusy(
      ReachyCommandId.audioSetOutputVolume.value,
    );
    final microphoneBusy = widget.commandState.isBusy(
      ReachyCommandId.audioSetMicrophoneVolume.value,
    );
    final testState = widget.controller.testSound;
    final testAvailable =
        !blocked &&
        _data.daemonConnection.usable &&
        !testState.busy &&
        !widget.commandState.busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionTitle(
                icon: Icons.volume_up_rounded,
                title: copy.audio,
                badge: copy.liveData,
              ),
              const SizedBox(height: 20),
              _VolumeSetting(
                key: const ValueKey('settings-output-volume'),
                icon: Icons.speaker_rounded,
                label: copy.outputVolume,
                value: _outputVolume,
                enabled: !blocked && !outputBusy && _outputVolume != null,
                busy: outputBusy,
                hint: copy.volumeApplyHint,
                onChanged: (value) => setState(() {
                  _editingOutput = true;
                  _outputVolume = value;
                }),
                onChangeEnd: (value) async {
                  await widget.onCommand(
                    context,
                    buildAudioVolumeCommand(
                      AudioVolumeTarget.output,
                      value.round(),
                    ),
                    label: copy.outputVolume,
                    requiresConfirmation: false,
                  );
                  if (!mounted) return;
                  setState(() {
                    _editingOutput = false;
                    _syncVolumes();
                  });
                },
              ),
              const Divider(height: 32),
              _VolumeSetting(
                key: const ValueKey('settings-microphone-volume'),
                icon: Icons.mic_rounded,
                label: copy.microphoneVolume,
                value: _microphoneVolume,
                enabled:
                    !blocked && !microphoneBusy && _microphoneVolume != null,
                busy: microphoneBusy,
                hint: copy.volumeApplyHint,
                onChanged: (value) => setState(() {
                  _editingMicrophone = true;
                  _microphoneVolume = value;
                }),
                onChangeEnd: (value) async {
                  await widget.onCommand(
                    context,
                    buildAudioVolumeCommand(
                      AudioVolumeTarget.microphone,
                      value.round(),
                    ),
                    label: copy.microphoneVolume,
                    requiresConfirmation: false,
                  );
                  if (!mounted) return;
                  setState(() {
                    _editingMicrophone = false;
                    _syncVolumes();
                  });
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                copy.testSound,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(copy.testSoundHint),
              const SizedBox(height: 14),
              ActionButton(
                key: const ValueKey('settings-test-sound'),
                icon: testState.busy
                    ? Icons.hourglass_top_rounded
                    : Icons.play_arrow_rounded,
                label: testState.busy ? copy.testingSound : copy.testSound,
                onPressed: testAvailable
                    ? () => widget.controller.playTestSound(widget.config)
                    : null,
              ),
              if (testState.status == SettingsActionStatus.success) ...[
                const SizedBox(height: 12),
                StatusPill(
                  label: copy.testSound,
                  value: testState.message ?? copy.testSoundSuccess,
                  tone: StatusTone.good,
                ),
              ],
              if (testState.status == SettingsActionStatus.failed) ...[
                const SizedBox(height: 12),
                StatusPill(
                  label: copy.testSound,
                  value: testState.error ?? widget.copy.unavailable,
                  tone: StatusTone.bad,
                ),
              ],
              if (blocked) ...[
                const SizedBox(height: 12),
                _BlockedStatus(widget: widget),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMotorSection(BuildContext context) {
    final copy = widget.copy.settings;
    final appOccupied = _data.activeAppName != null;
    final moveOccupied = _data.runningMoveCount > 0;
    final controlLockOccupied =
        _data.controlLockState != null &&
        _data.controlLockState!.toLowerCase() != 'free';
    final blocked =
        !widget.connectionSummary.authority.commandReady ||
        widget.connectionSummary.authority.controlsLocked ||
        widget.runtimeMode == RuntimeMode.deepStandby ||
        appOccupied ||
        moveOccupied ||
        controlLockOccupied;
    final enableBusy = widget.commandState.isBusy(
      ReachyCommandId.motorsEnable.value,
    );
    final disableBusy = widget.commandState.isBusy(
      ReachyCommandId.motorsDisable.value,
    );
    final selfTestBusy = widget.commandState.isBusy(
      ReachyCommandId.motorsSelfTest.value,
    );
    final motorModeKnown = {'enabled', 'disabled'}.contains(_data.motorMode);
    final canExecute =
        !blocked &&
        _data.daemonConnection.usable &&
        motorModeKnown &&
        !widget.commandState.busy;
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.precision_manufacturing_rounded,
            title: copy.motors,
            badge: copy.liveData,
          ),
          const SizedBox(height: 20),
          StatusPill(
            icon: Icons.bolt_rounded,
            label: copy.motorMode,
            value: _data.motorMode ?? widget.copy.unknown,
            tone: _data.motorMode == 'enabled'
                ? StatusTone.good
                : _data.motorMode == 'disabled'
                ? StatusTone.idle
                : StatusTone.warn,
            expanded: true,
          ),
          const SizedBox(height: 14),
          Text(copy.motorSafetyHint),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ActionButton(
                key: const ValueKey('settings-motors-enable'),
                icon: enableBusy
                    ? Icons.hourglass_top_rounded
                    : Icons.bolt_rounded,
                label: copy.enableMotors,
                onPressed: canExecute
                    ? () => widget.onCommand(
                        context,
                        buildMotorModeCommand(ReachyMotorMode.enabled),
                        label: copy.enableMotors,
                        requiresConfirmation: true,
                      )
                    : null,
              ),
              ActionButton(
                key: const ValueKey('settings-motors-disable'),
                icon: disableBusy
                    ? Icons.hourglass_top_rounded
                    : Icons.power_settings_new_rounded,
                label: copy.disableMotors,
                destructive: true,
                onPressed: canExecute
                    ? () => widget.onCommand(
                        context,
                        buildMotorModeCommand(ReachyMotorMode.disabled),
                        label: copy.disableMotors,
                        requiresConfirmation: false,
                      )
                    : null,
              ),
            ],
          ),
          const Divider(height: 32),
          Text(
            copy.motorSelfTest,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(copy.motorSelfTestHint),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ActionButton(
                key: const ValueKey('settings-motors-self-test'),
                icon: selfTestBusy
                    ? Icons.hourglass_top_rounded
                    : Icons.health_and_safety_rounded,
                label: selfTestBusy
                    ? copy.motorSelfTesting
                    : copy.motorSelfTest,
                onPressed: canExecute
                    ? () => widget.onCommand(
                        context,
                        buildMotorSelfTestCommand(),
                        label: copy.motorSelfTest,
                        requiresConfirmation: true,
                      )
                    : null,
              ),
              if (selfTestBusy)
                ActionButton(
                  key: const ValueKey('settings-motors-self-test-stop'),
                  icon: Icons.stop_circle_outlined,
                  label: copy.stopMotorSelfTest,
                  destructive: true,
                  onPressed: () => widget.onCommand(
                    context,
                    buildStopAllCommand(),
                    label: copy.stopMotorSelfTest,
                    requiresConfirmation: false,
                  ),
                ),
            ],
          ),
          if (blocked || widget.commandState.busy) ...[
            const SizedBox(height: 14),
            _BlockedStatus(
              widget: widget,
              activeAppName: _data.activeAppName,
              explicitReason: moveOccupied
                  ? copy.runningMove
                  : controlLockOccupied
                  ? '${copy.controlLock}${_data.controlLockHolder == null ? '' : ': ${_data.controlLockHolder}'}'
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _DeviceSection extends StatelessWidget {
  const _DeviceSection({
    required this.copy,
    required this.data,
    required this.config,
    required this.controller,
    required this.edgeAvailable,
  });

  final AppCopy copy;
  final SettingsViewData data;
  final AppConfig config;
  final SettingsController controller;
  final bool edgeAvailable;

  @override
  Widget build(BuildContext context) {
    final settings = copy.settings;
    final zh = copy.language == AppLanguage.zh;
    final discovery = controller.robots;
    final hasLastKnownRobot =
        data.robotName != null ||
        data.hardwareId != null ||
        data.wlanIp != null ||
        data.observedAt != null;
    final discoveryMessage =
        !edgeAvailable || discovery.errorCode == 'edge_unreachable'
        ? settings.backendDisconnectedDiscovery
        : discovery.error ??
              (zh
                  ? '自动按 hardware_id 识别机器人；本机 IP 由实际路由选择。'
                  : 'Robots are identified by hardware_id; the local IP follows the active route.');
    final discoveryBadge = !edgeAvailable
        ? discovery.candidates.isEmpty
              ? settings.connectionDisconnected
              : settings.lastResult
        : discovery.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _SectionTitle(
                      icon: Icons.radar_rounded,
                      title: zh ? '机器人自动发现' : 'Robot discovery',
                      badge: discoveryBadge,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('settings-robot-discover'),
                    onPressed: discovery.busy || !edgeAvailable
                        ? null
                        : () => unawaited(controller.discoverRobots(config)),
                    icon: discovery.busy
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(zh ? '重新扫描' : 'Scan again'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                discovery.busy && edgeAvailable
                    ? (zh ? '正在扫描机器人…' : 'Scanning for robots…')
                    : discoveryMessage,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (discovery.localIpv4 != null) ...[
                const SizedBox(height: 8),
                Text(
                  '${zh ? '本机路由地址' : 'Local route'}: ${discovery.localIpv4}',
                ),
              ],
              if (discovery.candidates.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final robot in discovery.candidates)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      key: ValueKey('settings-robot-${robot.hardwareId}'),
                      leading: Icon(
                        robot.selected
                            ? Icons.check_circle_rounded
                            : Icons.smart_toy_outlined,
                        color: robot.selected
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      title: Text(robot.name),
                      subtitle: Text(
                        '${robot.ipv4} · ${robot.hardwareId}'
                        '${edgeAvailable ? '' : ' · ${settings.lastResult}'}',
                      ),
                      trailing: !edgeAvailable
                          ? Text(settings.lastResult)
                          : robot.selected
                          ? Text(zh ? '已选择' : 'Selected')
                          : OutlinedButton(
                              onPressed:
                                  discovery.busy ||
                                      !edgeAvailable ||
                                      !robot.reachable
                                  ? null
                                  : () => unawaited(
                                      controller.selectRobot(
                                        config,
                                        robot.hardwareId,
                                      ),
                                    ),
                              child: Text(zh ? '选择' : 'Select'),
                            ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionTitle(
                icon: Icons.smart_toy_outlined,
                title: settings.deviceInfo,
                badge: data.lastKnown && hasLastKnownRobot
                    ? settings.lastConfirmed
                    : settings.readOnly,
              ),
              const SizedBox(height: 16),
              _InfoGrid(
                rows: [
                  (settings.robotName, data.robotName),
                  (settings.hardwareId, data.hardwareId),
                  (settings.wlanIp, data.wlanIp),
                  (settings.observedAt, _formatDate(data.observedAt)),
                ],
                unknown: copy.unknown,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionTitle(
                icon: Icons.hub_outlined,
                title: settings.serviceStatus,
                badge: settings.liveData,
              ),
              const SizedBox(height: 16),
              _ServiceRow(
                label: settings.edge,
                state: data.edgeConnection,
                version: data.edgeVersion,
                copy: copy,
                lastKnown: data.lastKnown,
              ),
              const Divider(height: 24),
              _ServiceRow(
                label: settings.agent,
                state: data.agentConnection,
                version: data.agentVersion,
                endpoint: data.agentUrl,
                latencyMs: data.agentLatencyMs,
                copy: copy,
                lastKnown: data.lastKnown,
              ),
              const Divider(height: 24),
              _ServiceRow(
                label: settings.daemon,
                state: data.daemonConnection,
                version: data.daemonVersion,
                endpoint: data.daemonUrl,
                latencyMs: data.daemonLatencyMs,
                copy: copy,
                lastKnown: data.lastKnown,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BackendSection extends StatelessWidget {
  const _BackendSection({
    required this.copy,
    required this.state,
    required this.recoverySupported,
    required this.onToggle,
    required this.onRestart,
    required this.onRepairStartupPolicy,
  });

  final AppCopy copy;
  final EdgeRuntimeState state;
  final bool recoverySupported;
  final VoidCallback onToggle;
  final VoidCallback onRestart;
  final VoidCallback onRepairStartupPolicy;

  bool get _zh => copy.language == AppLanguage.zh;

  @override
  Widget build(BuildContext context) {
    final policyCompliant = state.startupPolicy['compliant'] == true;
    final processes = state.processes;
    final managedProcesses = processes
        .where((process) => process['ownedByReachy'] == true)
        .toList(growable: false);
    final developmentProcesses = processes
        .where((process) => process['role'] == 'development_toolchain')
        .toList(growable: false);
    final externalProcesses = processes
        .where(
          (process) =>
              process['ownedByReachy'] != true &&
              process['role'] != 'development_toolchain',
        )
        .toList(growable: false);
    final runtimeTone = switch (state.status) {
      EdgeRuntimeStatus.online => StatusTone.good,
      EdgeRuntimeStatus.degraded ||
      EdgeRuntimeStatus.partial => StatusTone.warn,
      EdgeRuntimeStatus.checking ||
      EdgeRuntimeStatus.startingRuntime ||
      EdgeRuntimeStatus.startingLiveKit ||
      EdgeRuntimeStatus.startingEdge ||
      EdgeRuntimeStatus.stopping => StatusTone.info,
      EdgeRuntimeStatus.offline => StatusTone.warn,
      EdgeRuntimeStatus.faulted => StatusTone.bad,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionTitle(
                icon: Icons.dns_outlined,
                title: _zh ? '电脑后端' : 'Computer backend',
                badge: state.runtimeProvider,
              ),
              const SizedBox(height: 14),
              StatusPill(
                label: _zh ? '运行状态' : 'Runtime state',
                value: _backendRuntimeLabel(copy, state.status),
                tone: runtimeTone,
                expanded: true,
              ),
              const SizedBox(height: 10),
              StatusPill(
                label: _zh ? '启动策略' : 'Startup policy',
                value: policyCompliant
                    ? (_zh ? '永久手动启动' : 'Permanent manual start')
                    : (_zh ? '策略已漂移' : 'Policy drift detected'),
                tone: policyCompliant ? StatusTone.good : StatusTone.warn,
                expanded: true,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ActionButton(
                    key: const ValueKey('settings-backend-toggle'),
                    icon: state.online
                        ? Icons.stop_circle_outlined
                        : Icons.play_arrow_rounded,
                    label: state.online
                        ? (_zh ? '停止电脑后端' : 'Stop backend')
                        : (_zh ? '启动电脑后端' : 'Start backend'),
                    destructive: state.online,
                    onPressed: recoverySupported && !state.busy
                        ? onToggle
                        : null,
                  ),
                  ActionButton(
                    key: const ValueKey('settings-backend-restart'),
                    icon: Icons.restart_alt_rounded,
                    label: _zh ? '重启电脑后端' : 'Restart backend',
                    onPressed: recoverySupported && state.online && !state.busy
                        ? onRestart
                        : null,
                  ),
                  if (!policyCompliant)
                    ActionButton(
                      key: const ValueKey('settings-backend-repair-policy'),
                      icon: Icons.build_circle_outlined,
                      label: _zh ? '修复手动启动策略' : 'Repair manual policy',
                      onPressed: recoverySupported && !state.busy
                          ? onRepairStartupPolicy
                          : null,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _zh
                    ? '打开应用、刷新页面和状态检查不会自动启动后端。Docker、WSL 和 Dart 调试工具均不受 Reachy 控制。'
                    : 'Opening or refreshing the app never starts the backend. Docker, WSL, and Dart development tools are never controlled by Reachy.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _zh ? '本机进程检查' : 'Host process inspection',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              _ProcessGroup(
                key: const ValueKey('settings-process-group-managed'),
                copy: copy,
                title: copy.settings.reachyBackendProcesses,
                hint: copy.settings.backendProcessesHint,
                processes: managedProcesses,
                emptyLabel: state.status == EdgeRuntimeStatus.offline
                    ? copy.settings.backendProcessesStopped
                    : copy.settings.noProcesses,
                emptyTone: state.status == EdgeRuntimeStatus.offline
                    ? StatusTone.good
                    : StatusTone.info,
              ),
              const SizedBox(height: 18),
              _ProcessGroup(
                key: const ValueKey('settings-process-group-external'),
                copy: copy,
                title: copy.settings.externalRuntimeProcesses,
                hint: copy.settings.externalProcessesHint,
                processes: externalProcesses,
              ),
              const SizedBox(height: 18),
              _ProcessGroup(
                key: const ValueKey('settings-process-group-development'),
                copy: copy,
                title: copy.settings.developmentProcesses,
                hint: copy.settings.developmentProcessesHint,
                processes: developmentProcesses,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProcessGroup extends StatelessWidget {
  const _ProcessGroup({
    super.key,
    required this.copy,
    required this.title,
    required this.hint,
    required this.processes,
    this.emptyLabel,
    this.emptyTone = StatusTone.info,
  });

  final AppCopy copy;
  final String title;
  final String hint;
  final List<Map<String, Object?>> processes;
  final String? emptyLabel;
  final StatusTone emptyTone;

  bool get _zh => copy.language == AppLanguage.zh;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${processes.length})',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          hint,
          style: TextStyle(
            color: context.consoleColors.textMuted,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 10),
        if (processes.isEmpty)
          StatusPill(
            label: _zh ? '进程检查' : 'Process inspection',
            value: emptyLabel ?? copy.settings.noProcesses,
            tone: emptyTone,
            expanded: true,
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                DataColumn(label: Text(_zh ? '角色' : 'Role')),
                const DataColumn(label: Text('PID')),
                const DataColumn(label: Text('Parent')),
                DataColumn(label: Text(_zh ? '进程' : 'Process')),
                DataColumn(label: Text(_zh ? '内存' : 'Memory')),
                DataColumn(label: Text(_zh ? '结论' : 'Conclusion')),
              ],
              rows: [
                for (final process in processes)
                  DataRow(
                    cells: [
                      DataCell(Text(_processRole(process))),
                      DataCell(Text('${process['pid'] ?? '-'}')),
                      DataCell(Text('${process['parentPid'] ?? '-'}')),
                      DataCell(Text('${process['name'] ?? '-'}')),
                      DataCell(Text(_memoryLabel(process['workingSetBytes']))),
                      DataCell(Text(_processConclusion(process))),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }

  String _processRole(Map<String, Object?> process) {
    return switch (process['role']) {
      'livekit_service' => copy.settings.liveKitServiceRole,
      'livekit_runtime' => copy.settings.liveKitRuntimeRole,
      'edge_service' => copy.settings.edgeServiceRole,
      'edge_runtime' => copy.settings.edgeRuntimeRole,
      'development_toolchain' => copy.settings.developmentToolRole,
      'external_runtime' => copy.settings.externalRuntimeRole,
      _ => '${process['role'] ?? '-'}',
    };
  }

  String _processConclusion(Map<String, Object?> process) {
    return switch (process['health']) {
      'development_only' => copy.settings.developmentOnly,
      'external_not_managed' => copy.settings.notManagedByReachy,
      'observed' => copy.settings.managedByReachy,
      _ => '${process['health'] ?? '-'}',
    };
  }

  String _memoryLabel(Object? value) {
    final bytes = value is num ? value.toDouble() : double.tryParse('$value');
    if (bytes == null) return '-';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MiB';
  }
}

class _SectionNavigation extends StatelessWidget {
  const _SectionNavigation({
    required this.copy,
    required this.selected,
    required this.onSelected,
  });

  final AppCopy copy;
  final SettingsSection selected;
  final ValueChanged<SettingsSection> onSelected;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          for (final section in SettingsSection.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Material(
                color: Colors.transparent,
                child: ListTile(
                  key: ValueKey('settings-section-${section.name}'),
                  selected: selected == section,
                  selectedTileColor: context.consoleColors.accentSoft,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  leading: Icon(_sectionIcon(section)),
                  title: Text(_sectionLabel(copy, section)),
                  onTap: () => onSelected(section),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionTabs extends StatelessWidget {
  const _SectionTabs({
    required this.copy,
    required this.selected,
    required this.onSelected,
  });

  final AppCopy copy;
  final SettingsSection selected;
  final ValueChanged<SettingsSection> onSelected;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<SettingsSection>(
      key: const ValueKey('settings-section-tabs'),
      segments: [
        for (final section in SettingsSection.values)
          ButtonSegment(
            value: section,
            icon: Icon(_sectionIcon(section)),
            label: Text(_sectionLabel(copy, section)),
          ),
      ],
      selected: {selected},
      onSelectionChanged: (values) => onSelected(values.first),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.icon,
    required this.title,
    required this.badge,
  });

  final IconData icon;
  final String title;
  final String badge;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        Text(
          badge,
          style: TextStyle(color: context.consoleColors.textDim, fontSize: 12),
        ),
      ],
    );
  }
}

class _VolumeSetting extends StatelessWidget {
  const _VolumeSetting({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.enabled,
    required this.busy,
    required this.hint,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final IconData icon;
  final String label;
  final double? value;
  final bool enabled;
  final bool busy;
  final String hint;
  final ValueChanged<double> onChanged;
  final Future<void> Function(double) onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final shown = value ?? 0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 5), child: Icon(icon)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(busy ? '…' : '${shown.round()}%'),
                ],
              ),
              Slider(
                value: shown,
                min: 0,
                max: 100,
                divisions: 100,
                onChanged: enabled ? onChanged : null,
                onChangeEnd: enabled ? onChangeEnd : null,
              ),
              Text(
                hint,
                style: TextStyle(
                  color: context.consoleColors.textDim,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoGrid extends StatelessWidget {
  const _InfoGrid({required this.rows, required this.unknown});

  final List<(String, String?)> rows;
  final String unknown;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final row in rows)
          SizedBox(
            width: 250,
            child: _InfoValue(label: row.$1, value: row.$2 ?? unknown),
          ),
      ],
    );
  }
}

class _InfoValue extends StatelessWidget {
  const _InfoValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.consoleColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.consoleColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: context.consoleColors.textDim,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 4),
            SelectableText(
              value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    required this.label,
    required this.state,
    required this.version,
    required this.copy,
    this.endpoint,
    this.latencyMs,
    this.lastKnown = false,
  });

  final String label;
  final SettingsConnectionStatus state;
  final String? version;
  final String? endpoint;
  final int? latencyMs;
  final AppCopy copy;
  final bool lastKnown;

  @override
  Widget build(BuildContext context) {
    final tone = switch (state) {
      SettingsConnectionStatus.connected => StatusTone.good,
      SettingsConnectionStatus.degraded => StatusTone.warn,
      SettingsConnectionStatus.checking => StatusTone.info,
      SettingsConnectionStatus.disconnected ||
      SettingsConnectionStatus.faulted => StatusTone.bad,
      SettingsConnectionStatus.unknown => StatusTone.warn,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            StatusPill(
              label: copy.settings.state,
              value: _connectionStateLabel(copy, state),
              tone: tone,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 18,
          runSpacing: 6,
          children: [
            if (lastKnown && (version != null || endpoint != null))
              Text(copy.settings.lastConfirmed),
            Text('${copy.settings.version}: ${version ?? copy.unknown}'),
            if (state.usable && latencyMs != null)
              Text('${copy.settings.latency}: $latencyMs ms'),
            if (endpoint != null) Text('${copy.settings.endpoint}: $endpoint'),
          ],
        ),
      ],
    );
  }
}

class _BlockedStatus extends StatelessWidget {
  const _BlockedStatus({
    required this.widget,
    this.activeAppName,
    this.explicitReason,
  });

  final SettingsPage widget;
  final String? activeAppName;
  final String? explicitReason;

  @override
  Widget build(BuildContext context) {
    final reason = widget.commandState.busy
        ? widget.copy.status.commandRunning
        : explicitReason != null
        ? explicitReason!
        : activeAppName != null
        ? '${widget.copy.settings.activeApp}: $activeAppName'
        : widget.runtimeMode == RuntimeMode.deepStandby
        ? widget.copy.control.resumeBeforeMotorMode
        : widget.connectionSummary.detail ??
              widget.copy.settings.commandBlocked;
    return StatusPill(
      icon: Icons.lock_outline_rounded,
      label: widget.copy.control.blocked,
      value: reason,
      tone: StatusTone.warn,
      expanded: true,
    );
  }
}

String _connectionStateLabel(AppCopy copy, SettingsConnectionStatus state) =>
    switch (state) {
      SettingsConnectionStatus.connected => copy.settings.connectionConnected,
      SettingsConnectionStatus.degraded => copy.settings.connectionDegraded,
      SettingsConnectionStatus.checking => copy.settings.connectionChecking,
      SettingsConnectionStatus.disconnected =>
        copy.settings.connectionDisconnected,
      SettingsConnectionStatus.faulted => copy.settings.connectionFaulted,
      SettingsConnectionStatus.unknown => copy.unknown,
    };

String _backendRuntimeLabel(AppCopy copy, EdgeRuntimeStatus status) {
  final zh = copy.language == AppLanguage.zh;
  return switch (status) {
    EdgeRuntimeStatus.checking => zh ? '检查中' : 'Checking',
    EdgeRuntimeStatus.startingRuntime ||
    EdgeRuntimeStatus.startingLiveKit ||
    EdgeRuntimeStatus.startingEdge => zh ? '启动中' : 'Starting',
    EdgeRuntimeStatus.online => zh ? '运行中' : 'Running',
    EdgeRuntimeStatus.degraded => zh ? '降级运行' : 'Running degraded',
    EdgeRuntimeStatus.stopping => zh ? '关闭中' : 'Stopping',
    EdgeRuntimeStatus.offline => zh ? '已关闭' : 'Stopped',
    EdgeRuntimeStatus.partial ||
    EdgeRuntimeStatus.faulted => zh ? '运行异常' : 'Faulted',
  };
}

IconData _sectionIcon(SettingsSection section) => switch (section) {
  SettingsSection.backend => Icons.dns_outlined,
  SettingsSection.device => Icons.hub_outlined,
  SettingsSection.audio => Icons.volume_up_rounded,
  SettingsSection.motors => Icons.precision_manufacturing_rounded,
};

String _sectionLabel(AppCopy copy, SettingsSection section) =>
    switch (section) {
      SettingsSection.backend =>
        copy.language == AppLanguage.zh ? '电脑后端' : 'Computer backend',
      SettingsSection.device => copy.settings.deviceAndConnection,
      SettingsSection.audio => copy.settings.audio,
      SettingsSection.motors => copy.settings.motors,
    };

String? _formatDate(DateTime? value) {
  if (value == null) return null;
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}
