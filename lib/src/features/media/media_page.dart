import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../features/control/command_controller.dart';
import '../../features/control/control_panels.dart';
import '../../features/overview/overview_controller.dart';
import '../../services/commands/reachy_command_models.dart';
import '../../services/monitoring/monitoring_snapshot.dart';
import '../../services/monitoring/runtime_mode.dart';
import '../../services/webrtc/reachy_webrtc_runtime.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'media_controller.dart';
import 'media_models.dart';

class MediaPage extends StatelessWidget {
  const MediaPage({
    super.key,
    required this.agentOnline,
    required this.commandState,
    required this.config,
    required this.controller,
    required this.copy,
    required this.onCommand,
    required this.overviewState,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final OverviewState overviewState;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppPanel(
          child: SegmentedTabs<MediaTab>(
            selected: state.tab,
            values: MediaTab.values,
            labelBuilder: (tab) => _tabLabel(copy, tab),
            onChanged: (tab) => controller.setTab(tab, copy.media),
          ),
        ),
        const SizedBox(height: 14),
        switch (state.tab) {
          MediaTab.camera => _CameraTab(
            config: config,
            controller: controller,
            copy: copy,
            snapshot: overviewState.snapshot,
            state: state,
          ),
          MediaTab.library => _LibraryTab(
            config: config,
            controller: controller,
            copy: copy,
            state: state,
          ),
          MediaTab.audio => _AudioTab(
            agentOnline: agentOnline,
            commandState: commandState,
            config: config,
            controller: controller,
            copy: copy,
            onCommand: onCommand,
            snapshot: overviewState.snapshot,
            runtimeMode: runtimeMode,
          ),
          MediaTab.bluetooth => _BluetoothTab(
            agentOnline: agentOnline,
            commandState: commandState,
            copy: copy,
            onCommand: onCommand,
            snapshot: overviewState.snapshot,
            runtimeMode: runtimeMode,
          ),
        },
      ],
    );
  }
}

class _CameraTab extends StatelessWidget {
  const _CameraTab({
    required this.config,
    required this.controller,
    required this.copy,
    required this.snapshot,
    required this.state,
  });

  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final MonitoringSnapshot? snapshot;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final media = normalizeMediaSnapshot(
      mediaSnapshotValue(snapshot, 'daemon.media'),
    );
    final sources = normalizeCameraSources(
      mediaSnapshotValue(snapshot, 'daemon.camera'),
    );
    final mixer = normalizeAudioMixer(
      mediaSnapshotValue(snapshot, 'daemon.audio_mixer') ??
          mediaSnapshotValue(snapshot, 'audio.routes'),
    );
    final webRtc = state.webRtc;
    return Column(
      children: [
        _MetricGrid(
          children: [
            MetricCard(
              icon: Icons.photo_camera_outlined,
              label: copy.media.daemonMediaStatus,
              value: media.state,
              detail: media.detail,
              tone: media.available ? StatusTone.good : StatusTone.warn,
            ),
            MetricCard(
              icon: Icons.videocam_outlined,
              label: 'WebRTC',
              value: _webRtcLabel(copy, webRtc.status),
              detail: webRtc.detail.isEmpty
                  ? copy.media.webRtcDeferred
                  : webRtc.detail,
              tone: _webRtcTone(webRtc.status),
            ),
            MetricCard(
              icon: Icons.memory_outlined,
              label: copy.media.webRtcRuntimeStatus,
              value: _runtimeStatusLabel(copy, webRtc.capabilities.status),
              detail: webRtc.capabilities.detail.isEmpty
                  ? copy.media.webRtcDeferred
                  : webRtc.capabilities.detail,
              tone: _runtimeTone(webRtc.capabilities.status),
            ),
            MetricCard(
              icon: Icons.settings_input_component_outlined,
              label: copy.media.cameraSources,
              value: '${sources.length}',
              detail: sources.isEmpty
                  ? copy.media.noPayload
                  : sources.map((source) => source.name).join(', '),
              tone: sources.isEmpty ? StatusTone.idle : StatusTone.good,
            ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 1080;
            final children = [
              _CameraPanel(
                config: config,
                controller: controller,
                copy: copy,
                mixer: mixer,
                state: state,
              ),
              _CameraSourcesPanel(copy: copy, sources: sources),
            ];
            if (!wide) {
              return Column(
                children: [
                  children[0],
                  const SizedBox(height: 14),
                  children[1],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: children[0]),
                const SizedBox(width: 14),
                Expanded(flex: 2, child: children[1]),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        _RawGrid(
          copy: copy,
          rows: [
            _RawPayload(
              title: copy.media.daemonMediaStatus,
              value: mediaSnapshotValue(snapshot, 'daemon.media'),
            ),
            _RawPayload(
              title: copy.media.daemonCameraSpecs,
              value: mediaSnapshotValue(snapshot, 'daemon.camera'),
            ),
          ],
        ),
      ],
    );
  }
}

class _CameraPanel extends StatelessWidget {
  const _CameraPanel({
    required this.config,
    required this.controller,
    required this.copy,
    required this.mixer,
    required this.state,
  });

  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final AudioMixerSummary mixer;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final webRtc = state.webRtc;
    final bluetoothPriority = mixer.bluetoothRunning;
    final placeholder = EmptyState(
      icon: Icons.videocam_off_outlined,
      title: webRtc.status == DaemonWebRtcSessionStatus.error
          ? copy.media.webRtcError
          : copy.media.camera,
      description: webRtc.status == DaemonWebRtcSessionStatus.error
          ? webRtc.detail
          : webRtc.capabilities.available
          ? copy.media.webRtcDeferred
          : copy.media.webRtcRuntimeUnavailable,
    );
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.videocam_outlined,
            title: copy.media.camera,
            subtitle: copy.media.manualTraffic,
          ),
          const SizedBox(height: 16),
          AspectRatio(
            aspectRatio: 16 / 9,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceAlt,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.border),
              ),
              child: Center(
                child:
                    webRtc.surface?.buildView(placeholder: placeholder) ??
                    placeholder,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusPill(
                icon: Icons.cable_outlined,
                label: copy.media.signalUrl,
                value: webRtc.signalUrl.isEmpty
                    ? config.agentBaseUrl
                    : webRtc.signalUrl,
                tone: _webRtcTone(webRtc.status),
              ),
              if (webRtc.stats.isNotEmpty)
                StatusPill(
                  icon: Icons.query_stats_outlined,
                  label: copy.media.stats,
                  value: webRtc.stats,
                  tone: StatusTone.info,
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ActionButton(
                icon: Icons.play_circle_outline_rounded,
                label: copy.media.startCameraLive,
                onPressed:
                    webRtc.running ||
                        !webRtc.capabilities.available ||
                        bluetoothPriority
                    ? null
                    : () => unawaited(
                        controller.startDaemonWebRtc(config, copy.media),
                      ),
              ),
              ActionButton(
                icon: Icons.stop_circle_outlined,
                label: copy.media.stopCameraLive,
                onPressed: webRtc.status == DaemonWebRtcSessionStatus.idle
                    ? null
                    : () => unawaited(controller.stopDaemonWebRtc(copy.media)),
              ),
            ],
          ),
          if (bluetoothPriority) ...[
            const SizedBox(height: 10),
            StatusPill(
              icon: Icons.settings_input_antenna_outlined,
              label: 'WebRTC',
              value: _localizedText(
                copy,
                '蓝牙音乐优先，停止蓝牙音乐后再启动实时画面',
                'Bluetooth music has priority; stop Bluetooth audio before live video',
              ),
              tone: StatusTone.warn,
              expanded: true,
            ),
          ],
          const SizedBox(height: 16),
          _VoiceControlPanel(
            config: config,
            controller: controller,
            copy: copy,
            webRtc: webRtc,
          ),
        ],
      ),
    );
  }
}

class _VoiceControlPanel extends StatelessWidget {
  const _VoiceControlPanel({
    required this.config,
    required this.controller,
    required this.copy,
    required this.webRtc,
  });

  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final DaemonWebRtcSessionState webRtc;

  @override
  Widget build(BuildContext context) {
    final audio = webRtc.audio;
    final upstreamBlocked = audio.upstreamNegotiated == false;
    final canTalk =
        webRtc.running &&
        audio.mode == WebRtcAudioMode.pushToTalk &&
        !upstreamBlocked;
    final remoteMuteControlEnabled =
        webRtc.running && audio.mode != WebRtcAudioMode.pushToTalk;
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.record_voice_over_outlined,
            title: copy.media.webRtcAudio,
            subtitle: copy.media.pushToTalkHint,
          ),
          const SizedBox(height: 12),
          SegmentedTabs<WebRtcAudioMode>(
            selected: audio.mode,
            values: WebRtcAudioMode.values,
            labelBuilder: (mode) => _audioModeLabel(copy, mode),
            onChanged: (mode) => unawaited(
              controller.setWebRtcAudioMode(config, mode, copy.media),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              StatusPill(
                icon: audio.localMicEnabled
                    ? Icons.mic_outlined
                    : Icons.mic_off_outlined,
                label: copy.media.audioMode,
                value: audio.localMicEnabled
                    ? copy.media.micLive
                    : copy.media.micMuted,
                tone: audio.localMicEnabled ? StatusTone.warn : StatusTone.idle,
              ),
              StatusPill(
                icon: audio.remoteAudioMuted
                    ? Icons.volume_off_outlined
                    : Icons.volume_up_outlined,
                label: copy.media.remoteAudio,
                value: audio.remoteAudioMuted
                    ? copy.media.muteRemoteAudio
                    : audio.remoteAudioActive
                    ? copy.online
                    : copy.media.volumeNotReported,
                tone: audio.remoteAudioMuted
                    ? StatusTone.idle
                    : audio.remoteAudioActive
                    ? StatusTone.good
                    : StatusTone.idle,
              ),
              StatusPill(
                icon: Icons.hearing_outlined,
                label: 'AEC / NS / AGC',
                value: [
                  if (audio.echoCancellation) copy.media.echoCancellation,
                  if (audio.noiseSuppression) copy.media.noiseSuppression,
                  if (audio.autoGainControl) copy.media.autoGain,
                ].join(' · '),
                tone: StatusTone.info,
              ),
            ],
          ),
          if (audio.detail.isNotEmpty) ...[
            const SizedBox(height: 10),
            StatusPill(
              icon: Icons.info_outline_rounded,
              label: copy.media.webRtcAudio,
              value: audio.detail,
              tone: upstreamBlocked
                  ? StatusTone.bad
                  : audio.localCaptureReady
                  ? StatusTone.good
                  : StatusTone.warn,
              expanded: true,
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              Listener(
                onPointerDown: canTalk
                    ? (_) => unawaited(
                        controller.setPushToTalkActive(
                          config,
                          true,
                          copy.media,
                        ),
                      )
                    : null,
                onPointerUp: canTalk
                    ? (_) => unawaited(
                        controller.setPushToTalkActive(
                          config,
                          false,
                          copy.media,
                        ),
                      )
                    : null,
                onPointerCancel: canTalk
                    ? (_) => unawaited(
                        controller.setPushToTalkActive(
                          config,
                          false,
                          copy.media,
                        ),
                      )
                    : null,
                child: ActionButton(
                  icon: audio.localMicEnabled
                      ? Icons.mic_outlined
                      : Icons.mic_none_outlined,
                  label: copy.media.holdToTalk,
                  onPressed: canTalk ? () {} : null,
                ),
              ),
              ActionButton(
                icon: audio.remoteAudioMuted
                    ? Icons.volume_up_outlined
                    : Icons.volume_off_outlined,
                label: audio.remoteAudioMuted
                    ? copy.media.unmuteRemoteAudio
                    : copy.media.muteRemoteAudio,
                onPressed: remoteMuteControlEnabled
                    ? () => unawaited(
                        controller.setRemoteAudioMuted(
                          !audio.remoteAudioMuted,
                          copy.media,
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CameraSourcesPanel extends StatelessWidget {
  const _CameraSourcesPanel({required this.copy, required this.sources});

  final AppCopy copy;
  final List<CameraSourceSummary> sources;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.settings_input_component_outlined,
            title: copy.media.cameraSources,
            subtitle: copy.media.webRtcPath,
          ),
          const SizedBox(height: 12),
          if (sources.isEmpty)
            EmptyState(
              icon: Icons.photo_camera_back_outlined,
              title: copy.media.cameraSources,
              description: copy.media.noPayload,
            )
          else
            for (final source in sources) ...[
              _InfoRow(
                title: source.name,
                subtitle: [
                  source.kind,
                  source.detail,
                ].where((item) => item.isNotEmpty && item != '--').join(' / '),
                trailing: StatusPill(
                  label: source.id,
                  value: source.status,
                  tone: source.status.toLowerCase().contains('ready')
                      ? StatusTone.good
                      : StatusTone.idle,
                ),
              ),
              const Divider(height: 18),
            ],
        ],
      ),
    );
  }
}

class _LibraryTab extends StatelessWidget {
  const _LibraryTab({
    required this.config,
    required this.controller,
    required this.copy,
    required this.state,
  });

  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final status = normalizeMediaLibraryStatus(state.libraryStatus);
    final items = normalizeMediaLibraryItems(state.libraryFiles);
    return Column(
      children: [
        _MetricGrid(
          children: [
            MetricCard(
              icon: Icons.folder_open_outlined,
              label: copy.media.libraryStatus,
              value: status.ready ? copy.online : copy.degraded,
              detail: status.detail,
              tone: status.ready ? StatusTone.good : StatusTone.warn,
            ),
            MetricCard(
              icon: Icons.perm_media_outlined,
              label: copy.media.libraryFiles,
              value: '${items.length}',
              detail: status.rootPath,
              tone: items.isEmpty ? StatusTone.idle : StatusTone.good,
            ),
            MetricCard(
              icon: Icons.download_for_offline_outlined,
              label: _localizedText(copy, '第 8 阶段', 'Phase 8'),
              value: copy.unavailable,
              detail: copy.media.libraryDownloadDeferred,
              tone: StatusTone.idle,
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _SectionTitle(
                      icon: Icons.folder_open_outlined,
                      title: copy.media.library,
                      subtitle: copy.media.libraryDownloadDeferred,
                    ),
                  ),
                  ActionButton(
                    icon: Icons.refresh_rounded,
                    label: copy.media.refreshMedia,
                    onPressed: state.refreshing
                        ? null
                        : () => controller.refresh(config),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (state.refreshing) const LinearProgressIndicator(),
              if (items.isEmpty)
                EmptyState(
                  icon: Icons.perm_media_outlined,
                  title: copy.media.libraryEmpty,
                  description: copy.media.libraryEmptyDetail,
                )
              else
                for (final item in items) ...[
                  _InfoRow(
                    title: item.name,
                    subtitle:
                        [
                              item.category,
                              item.mediaType,
                              item.sizeLabel,
                              item.modifiedLabel,
                            ]
                            .where((part) => part != '--' && part.isNotEmpty)
                            .join(' / '),
                    trailing: StatusPill(
                      label: _pathLabel(copy),
                      value: item.relativePath,
                      tone: StatusTone.info,
                    ),
                  ),
                  const Divider(height: 18),
                ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _RawGrid(
          copy: copy,
          rows: [
            _RawPayload(
              title: copy.media.libraryStatus,
              value: unwrapEnvelope(state.libraryStatus?.data),
            ),
            _RawPayload(
              title: copy.media.libraryFiles,
              value: unwrapEnvelope(state.libraryFiles?.data),
            ),
          ],
        ),
      ],
    );
  }
}

class _AudioTab extends StatelessWidget {
  const _AudioTab({
    required this.agentOnline,
    required this.commandState,
    required this.config,
    required this.controller,
    required this.copy,
    required this.onCommand,
    required this.snapshot,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final MonitoringSnapshot? snapshot;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final audioRaw = _firstSnapshotValue(snapshot, const [
      'agent.audio_routes',
      'agent.audio',
    ]);
    final outputVolumeRaw = _firstSnapshotValue(snapshot, const [
      'daemon.output_volume',
    ]);
    final microphoneVolumeRaw = _firstSnapshotValue(snapshot, const [
      'daemon.microphone_volume',
    ]);
    final mixerRaw = _firstSnapshotValue(snapshot, const [
      'daemon.audio_mixer',
    ]);
    final bluetoothRaw = _firstSnapshotValue(snapshot, const [
      'agent.bluetooth_status',
      'agent.bluetooth',
    ]);
    final routes = normalizeAudioRoutes(audioRaw);
    final mixer = normalizeAudioMixer(mixerRaw);
    final bluetoothStatus = normalizeBluetoothStatus(bluetoothRaw);
    final bluetoothAudioAddress = _selectedBluetoothAudioAddress(
      bluetoothStatus,
    );
    final bluetoothStartDisabledReason = _bluetoothAudioStartDisabledReason(
      copy,
      agentOnline: agentOnline,
      commandState: commandState,
      runtimeMode: runtimeMode,
      mixer: mixer,
      bluetoothAudioAddress: bluetoothAudioAddress,
    );
    final bluetoothStopDisabledReason = _bluetoothAudioStopDisabledReason(
      copy,
      agentOnline: agentOnline,
      commandState: commandState,
      runtimeMode: runtimeMode,
      mixer: mixer,
    );
    final clearMixerDisabledReason = _mediaCommandDisabledReason(
      copy,
      ReachyCommandId.mediaAudioMixerClear,
      agentOnline: agentOnline,
      commandState: commandState,
      runtimeMode: runtimeMode,
      allowInDeepStandby: true,
    );
    final outputVolume = _readVolume(
      outputVolumeRaw,
      audioRaw,
      AudioVolumeTarget.output,
    );
    final microphoneVolume = _readVolume(
      microphoneVolumeRaw,
      audioRaw,
      AudioVolumeTarget.microphone,
    );

    return Column(
      children: [
        _MetricGrid(
          children: [
            MetricCard(
              icon: Icons.route_outlined,
              label: copy.media.audioRoutes,
              value: '${routes.length}',
              detail: routes.isEmpty
                  ? copy.media.noPayload
                  : routes.map((route) => route.name).join(', '),
              tone: routes.isEmpty ? StatusTone.idle : StatusTone.good,
            ),
            MetricCard(
              icon: Icons.volume_up_outlined,
              label: copy.media.outputVolume,
              value: _volumeLabel(copy, outputVolume),
              detail: copy.media.currentVolume,
              tone: outputVolume == null ? StatusTone.idle : StatusTone.good,
            ),
            MetricCard(
              icon: Icons.settings_voice_outlined,
              label: copy.media.microphoneVolume,
              value: _volumeLabel(copy, microphoneVolume),
              detail: _readAudioBackend(audioRaw),
              tone: microphoneVolume == null
                  ? StatusTone.idle
                  : StatusTone.good,
            ),
            MetricCard(
              icon: Icons.graphic_eq_outlined,
              label: copy.media.playback,
              value: _readAudioSummary(audioRaw, copy),
              detail: _readAudioBackend(audioRaw),
              tone: StatusTone.info,
            ),
            MetricCard(
              icon: Icons.settings_input_antenna_outlined,
              label: copy.media.daemonAudioMixer,
              value: mixer.running
                  ? copy.media.mixerRunning
                  : mixer.available
                  ? copy.media.mixerReady
                  : copy.media.mixerUnavailable,
              detail: _mixerDetail(copy, mixer),
              tone: mixer.errors.isNotEmpty || mixer.stutterLevel == 'bad'
                  ? StatusTone.bad
                  : mixer.stutterRisk
                  ? StatusTone.warn
                  : mixer.running
                  ? StatusTone.good
                  : mixer.available
                  ? StatusTone.info
                  : StatusTone.warn,
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionTitle(
                icon: Icons.volume_up_outlined,
                title: copy.media.audio,
                subtitle: copy.media.controlNotice,
              ),
              const SizedBox(height: 12),
              _CommandAvailabilityPill(
                agentOnline: agentOnline,
                copy: copy,
                runtimeMode: runtimeMode,
              ),
              const SizedBox(height: 10),
              _BluetoothAudioCommandStatus(
                copy: copy,
                startDisabledReason: bluetoothStartDisabledReason,
                stopDisabledReason: bluetoothStopDisabledReason,
                clearDisabledReason: clearMixerDisabledReason,
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 860;
                  final controls = [
                    _VolumeControl(
                      copy: copy,
                      icon: Icons.volume_up_outlined,
                      label: copy.media.outputVolume,
                      reportedValue: outputVolume,
                      enabled: _canRunMediaCommand(
                        ReachyCommandId.audioSetOutputVolume,
                      ),
                      busy: commandState.isBusy(
                        ReachyCommandId.audioSetOutputVolume.value,
                      ),
                      onApply: (value) => onCommand(
                        context,
                        buildAudioVolumeCommand(
                          AudioVolumeTarget.output,
                          value,
                        ),
                        label: copy.media.outputVolume,
                        requiresConfirmation: false,
                      ),
                    ),
                    _VolumeControl(
                      copy: copy,
                      icon: Icons.mic_none_outlined,
                      label: copy.media.microphoneVolume,
                      reportedValue: microphoneVolume,
                      enabled: _canRunMediaCommand(
                        ReachyCommandId.audioSetMicrophoneVolume,
                      ),
                      busy: commandState.isBusy(
                        ReachyCommandId.audioSetMicrophoneVolume.value,
                      ),
                      onApply: (value) => onCommand(
                        context,
                        buildAudioVolumeCommand(
                          AudioVolumeTarget.microphone,
                          value,
                        ),
                        label: copy.media.microphoneVolume,
                        requiresConfirmation: false,
                      ),
                    ),
                  ];
                  if (!wide) {
                    return Column(
                      children: [
                        for (final control in controls) ...[
                          control,
                          const SizedBox(height: 12),
                        ],
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: controls[0]),
                      const SizedBox(width: 12),
                      Expanded(child: controls[1]),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ActionButton(
                    icon:
                        commandState.isBusy(
                          ReachyCommandId.audioRepairRestartUserAudio.value,
                        )
                        ? Icons.hourglass_top_rounded
                        : Icons.healing_outlined,
                    label: copy.media.repairAudio,
                    onPressed:
                        _canRunMediaCommand(
                          ReachyCommandId.audioRepairRestartUserAudio,
                        )
                        ? () => onCommand(
                            context,
                            buildAudioRepairCommand(
                              ReachyCommandId.audioRepairRestartUserAudio,
                            ),
                            label: copy.media.repairAudio,
                            requiresConfirmation: true,
                          )
                        : null,
                  ),
                  ActionButton(
                    icon:
                        commandState.isBusy(
                          ReachyCommandId.mediaBluetoothAudioStart.value,
                        )
                        ? Icons.hourglass_top_rounded
                        : Icons.settings_input_antenna_outlined,
                    label: copy.media.startBluetoothAudio,
                    onPressed: bluetoothStartDisabledReason == null
                        ? () async {
                            await controller.prepareBluetoothAudioPlayback(
                              config,
                              copy.media,
                            );
                            if (!context.mounted) return;
                            await onCommand(
                              context,
                              buildBluetoothAudioSourceCommand(
                                BluetoothAudioSourceAction.start,
                                address: bluetoothAudioAddress,
                              ),
                              label: copy.media.startBluetoothAudio,
                              requiresConfirmation: false,
                            );
                          }
                        : null,
                  ),
                  ActionButton(
                    icon:
                        commandState.isBusy(
                          ReachyCommandId.mediaBluetoothAudioStop.value,
                        )
                        ? Icons.hourglass_top_rounded
                        : Icons.stop_circle_outlined,
                    label: copy.media.stopBluetoothAudio,
                    onPressed: bluetoothStopDisabledReason == null
                        ? () => onCommand(
                            context,
                            buildBluetoothAudioSourceCommand(
                              BluetoothAudioSourceAction.stop,
                            ),
                            label: copy.media.stopBluetoothAudio,
                            requiresConfirmation: false,
                          )
                        : null,
                  ),
                  ActionButton(
                    icon:
                        commandState.isBusy(
                          ReachyCommandId.mediaAudioMixerClear.value,
                        )
                        ? Icons.hourglass_top_rounded
                        : Icons.cleaning_services_outlined,
                    label: copy.media.clearAudioMixer,
                    onPressed: clearMixerDisabledReason == null
                        ? () => onCommand(
                            context,
                            buildClearAudioMixerCommand(),
                            label: copy.media.clearAudioMixer,
                            requiresConfirmation: false,
                          )
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  StatusPill(
                    icon: Icons.phone_android_outlined,
                    label: copy.media.bluetoothAudioSource,
                    value: mixer.bluetoothSource,
                    tone: mixer.bluetoothRunning
                        ? StatusTone.good
                        : StatusTone.idle,
                  ),
                  StatusPill(
                    icon: Icons.speaker_outlined,
                    label: copy.media.speakerSink,
                    value: mixer.speakerSink,
                    tone: mixer.speakerSink == '--'
                        ? StatusTone.idle
                        : StatusTone.info,
                  ),
                  StatusPill(
                    icon: mixer.stutterRisk
                        ? Icons.warning_amber_rounded
                        : mixer.overloaded
                        ? Icons.report_problem_outlined
                        : Icons.speed_outlined,
                    label: copy.media.stats,
                    value: _mixerRealtimeStats(mixer),
                    tone: _mixerStatsTone(mixer),
                  ),
                  if (mixer.ducking)
                    StatusPill(
                      icon: Icons.low_priority_outlined,
                      label: copy.media.speakerPriority,
                      value: copy.media.ducking,
                      tone: StatusTone.warn,
                    ),
                  if (mixer.errors.isNotEmpty)
                    StatusPill(
                      icon: Icons.warning_amber_rounded,
                      label: copy.media.issues,
                      value: mixer.errors.join(', '),
                      tone: StatusTone.bad,
                      expanded: true,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (routes.isEmpty)
                EmptyState(
                  icon: Icons.volume_off_outlined,
                  title: copy.media.audioRoutes,
                  description: copy.media.noPayload,
                )
              else
                for (final route in routes) ...[
                  _InfoRow(
                    title: route.name,
                    subtitle: [route.kind, route.detail]
                        .where((part) => part != '--' && part.isNotEmpty)
                        .join(' / '),
                    trailing: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        StatusPill(
                          label: route.id,
                          value: route.isDefault ? copy.status.ready : '--',
                          tone: route.isDefault
                              ? StatusTone.good
                              : StatusTone.idle,
                        ),
                        ActionButton(
                          icon:
                              commandState.isBusy(
                                ReachyCommandId.audioRouteDefault.value,
                              )
                              ? Icons.hourglass_top_rounded
                              : Icons.check_circle_outline_rounded,
                          label: copy.media.setDefaultRoute,
                          onPressed:
                              route.isDefault ||
                                  !_canRunMediaCommand(
                                    ReachyCommandId.audioRouteDefault,
                                  )
                              ? null
                              : () => onCommand(
                                  context,
                                  buildAudioRouteCommand(route.id),
                                  label: copy.media.setDefaultRoute,
                                  requiresConfirmation: false,
                                ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 18),
                ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _RawGrid(
          copy: copy,
          rows: [
            _RawPayload(title: copy.media.audioRoutes, value: audioRaw),
            _RawPayload(title: copy.media.outputVolume, value: outputVolumeRaw),
            _RawPayload(
              title: copy.media.microphoneVolume,
              value: microphoneVolumeRaw,
            ),
            _RawPayload(title: copy.media.daemonAudioMixer, value: mixerRaw),
          ],
        ),
      ],
    );
  }

  bool _canRunMediaCommand(ReachyCommandId commandId) {
    if (!agentOnline) return false;
    if (commandState.isBusy(commandId.value)) return false;
    if (commandState.busy) return false;
    if (runtimeMode == RuntimeMode.deepStandby &&
        commandId != ReachyCommandId.mediaBluetoothAudioStop &&
        commandId != ReachyCommandId.mediaAudioMixerClear) {
      return false;
    }
    return true;
  }
}

class _BluetoothTab extends StatelessWidget {
  const _BluetoothTab({
    required this.agentOnline,
    required this.commandState,
    required this.copy,
    required this.onCommand,
    required this.snapshot,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final MonitoringSnapshot? snapshot;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final bluetoothRaw = _firstSnapshotValue(snapshot, const [
      'agent.bluetooth_status',
      'agent.bluetooth',
    ]);
    final mixerRaw = _firstSnapshotValue(snapshot, const [
      'daemon.audio_mixer',
    ]);
    final status = normalizeBluetoothStatus(bluetoothRaw);
    final mixer = normalizeAudioMixer(mixerRaw);
    return Column(
      children: [
        _MetricGrid(
          children: [
            MetricCard(
              icon: Icons.bluetooth_connected_outlined,
              label: copy.media.bluetoothController,
              value: status.powered ? copy.media.powered : copy.media.off,
              detail: status.available ? copy.online : copy.unavailable,
              tone: status.available && status.powered
                  ? StatusTone.good
                  : StatusTone.warn,
            ),
            MetricCard(
              icon: Icons.speaker_group_outlined,
              label: copy.media.connectedDevices,
              value: '${status.connectedDevices.length}',
              detail: status.compatibility,
              tone: status.connectedDevices.isEmpty
                  ? StatusTone.idle
                  : StatusTone.good,
            ),
            MetricCard(
              icon: Icons.bluetooth_searching_outlined,
              label: copy.media.pairing,
              value: status.pairing
                  ? copy.media.pairingActive
                  : copy.media.pairingIdle,
              detail: _pairingDetail(copy, status),
              tone: status.pairing ? StatusTone.warn : StatusTone.idle,
            ),
            MetricCard(
              icon: Icons.settings_input_antenna_outlined,
              label: copy.media.daemonAudioMixer,
              value: mixer.bluetoothRunning
                  ? copy.media.mixerRunning
                  : mixer.available
                  ? copy.media.mixerReady
                  : copy.media.mixerUnavailable,
              detail: _mixerDetail(copy, mixer),
              tone: mixer.errors.isNotEmpty || mixer.stutterLevel == 'bad'
                  ? StatusTone.bad
                  : mixer.stutterRisk
                  ? StatusTone.warn
                  : mixer.bluetoothRunning
                  ? StatusTone.good
                  : mixer.available
                  ? StatusTone.info
                  : StatusTone.warn,
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionTitle(
                icon: Icons.bluetooth_audio_outlined,
                title: copy.media.bluetooth,
                subtitle: copy.media.controlNotice,
              ),
              const SizedBox(height: 12),
              _CommandAvailabilityPill(
                agentOnline: agentOnline,
                copy: copy,
                runtimeMode: runtimeMode,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ActionButton(
                    icon:
                        commandState.isBusy(
                          ReachyCommandId.bluetoothPairingStart.value,
                        )
                        ? Icons.hourglass_top_rounded
                        : Icons.bluetooth_searching_outlined,
                    label: copy.media.startPairing,
                    onPressed:
                        _canRunBluetoothCommand(
                          ReachyCommandId.bluetoothPairingStart,
                        )
                        ? () => onCommand(
                            context,
                            buildBluetoothPairingCommand(active: true),
                            label: copy.media.startPairing,
                            requiresConfirmation: false,
                          )
                        : null,
                  ),
                  ActionButton(
                    icon:
                        commandState.isBusy(
                          ReachyCommandId.bluetoothPairingStop.value,
                        )
                        ? Icons.hourglass_top_rounded
                        : Icons.bluetooth_disabled_outlined,
                    label: copy.media.stopPairing,
                    onPressed:
                        status.pairing &&
                            _canRunBluetoothCommand(
                              ReachyCommandId.bluetoothPairingStop,
                            )
                        ? () => onCommand(
                            context,
                            buildBluetoothPairingCommand(active: false),
                            label: copy.media.stopPairing,
                            requiresConfirmation: false,
                          )
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  StatusPill(
                    icon: Icons.phone_android_outlined,
                    label: copy.media.bluetoothAudioSource,
                    value: mixer.bluetoothSource,
                    tone: mixer.bluetoothRunning
                        ? StatusTone.good
                        : StatusTone.idle,
                  ),
                  StatusPill(
                    icon: Icons.speaker_outlined,
                    label: copy.media.speakerSink,
                    value: mixer.speakerSink,
                    tone: mixer.speakerSink == '--'
                        ? StatusTone.idle
                        : StatusTone.info,
                  ),
                  StatusPill(
                    icon: mixer.stutterRisk
                        ? Icons.warning_amber_rounded
                        : mixer.overloaded
                        ? Icons.report_problem_outlined
                        : Icons.speed_outlined,
                    label: copy.media.stats,
                    value: _mixerRealtimeStats(mixer),
                    tone: _mixerStatsTone(mixer),
                  ),
                ],
              ),
              if (status.errors.isNotEmpty) ...[
                const SizedBox(height: 14),
                StatusPill(
                  icon: Icons.warning_amber_rounded,
                  label: copy.media.issues,
                  value: status.errors.join(', '),
                  tone: StatusTone.warn,
                  expanded: true,
                ),
              ],
              const SizedBox(height: 16),
              if (status.knownDevices.isEmpty)
                EmptyState(
                  icon: Icons.bluetooth_disabled_outlined,
                  title: copy.media.noKnownDevices,
                  description: status.errors.isEmpty
                      ? copy.media.noPayload
                      : status.errors.join(', '),
                )
              else
                for (final device in status.knownDevices) ...[
                  _InfoRow(
                    title: device.name,
                    subtitle: [device.address, device.detail]
                        .where((part) => part.isNotEmpty && part != '--')
                        .join(' / '),
                    trailing: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        StatusPill(
                          label: copy.media.bluetooth,
                          value: _deviceStateLabel(copy, device),
                          tone: device.connected
                              ? StatusTone.good
                              : StatusTone.idle,
                        ),
                        _BluetoothDeviceActionButton(
                          action: BluetoothDeviceAction.trust,
                          commandState: commandState,
                          copy: copy,
                          device: device,
                          enabled: _canRunDeviceCommand(
                            BluetoothDeviceAction.trust,
                          ),
                          onCommand: onCommand,
                        ),
                        _BluetoothDeviceActionButton(
                          action: BluetoothDeviceAction.connect,
                          commandState: commandState,
                          copy: copy,
                          device: device,
                          enabled:
                              !device.connected &&
                              _canRunDeviceCommand(
                                BluetoothDeviceAction.connect,
                              ),
                          onCommand: onCommand,
                        ),
                        _BluetoothDeviceActionButton(
                          action: BluetoothDeviceAction.disconnect,
                          commandState: commandState,
                          copy: copy,
                          device: device,
                          enabled:
                              device.connected &&
                              _canRunDeviceCommand(
                                BluetoothDeviceAction.disconnect,
                              ),
                          onCommand: onCommand,
                        ),
                        _BluetoothDeviceActionButton(
                          action: BluetoothDeviceAction.forget,
                          commandState: commandState,
                          copy: copy,
                          device: device,
                          enabled: _canRunDeviceCommand(
                            BluetoothDeviceAction.forget,
                          ),
                          onCommand: onCommand,
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 18),
                ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _RawGrid(
          copy: copy,
          rows: [
            _RawPayload(
              title: copy.media.bluetoothController,
              value: bluetoothRaw,
            ),
            _RawPayload(title: copy.media.daemonAudioMixer, value: mixerRaw),
          ],
        ),
      ],
    );
  }

  bool _canRunBluetoothCommand(ReachyCommandId commandId) {
    if (!agentOnline) return false;
    if (commandState.isBusy(commandId.value)) return false;
    if (commandState.busy) return false;
    if (runtimeMode == RuntimeMode.deepStandby &&
        commandId != ReachyCommandId.bluetoothPairingStop) {
      return false;
    }
    return true;
  }

  bool _canRunDeviceCommand(BluetoothDeviceAction action) {
    if (!agentOnline) return false;
    if (commandState.isBusy(action.commandId.value)) return false;
    if (commandState.busy) return false;
    if (runtimeMode == RuntimeMode.deepStandby &&
        action != BluetoothDeviceAction.disconnect) {
      return false;
    }
    return true;
  }
}

class _VolumeControl extends StatefulWidget {
  const _VolumeControl({
    required this.copy,
    required this.enabled,
    required this.icon,
    required this.label,
    required this.onApply,
    required this.reportedValue,
    required this.busy,
  });

  final AppCopy copy;
  final bool enabled;
  final IconData icon;
  final String label;
  final ValueChanged<int> onApply;
  final num? reportedValue;
  final bool busy;

  @override
  State<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<_VolumeControl> {
  late double _value;
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _value = _initialValue();
    _controller = TextEditingController(text: _value.round().toString());
  }

  @override
  void didUpdateWidget(_VolumeControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reportedValue != widget.reportedValue) {
      _value = _initialValue();
      _controller.text = _value.round().toString();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final enabled = widget.enabled && !widget.busy;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(widget.icon, color: colors.accent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  widget.reportedValue == null
                      ? widget.copy.media.volumeNotReported
                      : '${widget.reportedValue!.round()}%',
                  style: TextStyle(color: colors.textMuted, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Slider(
              min: 0,
              max: 100,
              divisions: 100,
              value: _value,
              label: '${_value.round()}%',
              onChanged: enabled
                  ? (value) => setState(() {
                      _value = value;
                      _controller.text = value.round().toString();
                    })
                  : null,
            ),
            Row(
              children: [
                SizedBox(
                  width: 84,
                  child: TextFormField(
                    controller: _controller,
                    enabled: enabled,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      isDense: true,
                      suffixText: '%',
                    ),
                    onChanged: (text) {
                      final value = int.tryParse(text);
                      if (value == null) return;
                      setState(() => _value = value.clamp(0, 100).toDouble());
                    },
                  ),
                ),
                const Spacer(),
                ActionButton(
                  icon: widget.busy
                      ? Icons.hourglass_top_rounded
                      : Icons.check_rounded,
                  label: widget.copy.media.apply,
                  onPressed: enabled
                      ? () => widget.onApply(_value.round())
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  double _initialValue() {
    final value = widget.reportedValue;
    if (value == null) return 60;
    return value.clamp(0, 100).toDouble();
  }
}

class _CommandAvailabilityPill extends StatelessWidget {
  const _CommandAvailabilityPill({
    required this.agentOnline,
    required this.copy,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final AppCopy copy;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    if (!agentOnline) {
      return StatusPill(
        icon: Icons.cloud_off_outlined,
        label: copy.status.agentApi,
        value: copy.media.commandUnavailable,
        tone: StatusTone.bad,
        expanded: true,
      );
    }
    if (runtimeMode == RuntimeMode.deepStandby) {
      return StatusPill(
        icon: Icons.lock_outline_rounded,
        label: copy.status.runtime,
        value: copy.media.blockedDeepStandby,
        tone: StatusTone.warn,
        expanded: true,
      );
    }
    return StatusPill(
      icon: Icons.lock_open_rounded,
      label: copy.status.commandReady,
      value: copy.status.ready,
      tone: StatusTone.good,
      expanded: true,
    );
  }
}

class _BluetoothAudioCommandStatus extends StatelessWidget {
  const _BluetoothAudioCommandStatus({
    required this.copy,
    required this.startDisabledReason,
    required this.stopDisabledReason,
    required this.clearDisabledReason,
  });

  final AppCopy copy;
  final String? startDisabledReason;
  final String? stopDisabledReason;
  final String? clearDisabledReason;

  @override
  Widget build(BuildContext context) {
    final blocked = [
      if (startDisabledReason != null)
        '${copy.media.startBluetoothAudio}: $startDisabledReason',
      if (stopDisabledReason != null)
        '${copy.media.stopBluetoothAudio}: $stopDisabledReason',
      if (clearDisabledReason != null)
        '${copy.media.clearAudioMixer}: $clearDisabledReason',
    ];
    return StatusPill(
      icon: blocked.isEmpty
          ? Icons.lock_open_rounded
          : Icons.info_outline_rounded,
      label: copy.media.bluetoothAudioSource,
      value: blocked.isEmpty ? copy.status.ready : blocked.take(2).join(' / '),
      tone: blocked.isEmpty ? StatusTone.good : StatusTone.warn,
      expanded: true,
    );
  }
}

class _BluetoothDeviceActionButton extends StatelessWidget {
  const _BluetoothDeviceActionButton({
    required this.action,
    required this.commandState,
    required this.copy,
    required this.device,
    required this.enabled,
    required this.onCommand,
  });

  final BluetoothDeviceAction action;
  final CommandState commandState;
  final AppCopy copy;
  final BluetoothDeviceSummary device;
  final bool enabled;
  final CommandIntentHandler onCommand;

  @override
  Widget build(BuildContext context) {
    final commandId = action.commandId;
    final busy = commandState.isBusy(commandId.value);
    final label = _bluetoothActionLabel(copy, action);
    return ActionButton(
      icon: busy ? Icons.hourglass_top_rounded : _bluetoothActionIcon(action),
      label: label,
      destructive: action == BluetoothDeviceAction.forget,
      onPressed: enabled && !busy
          ? () => onCommand(
              context,
              buildBluetoothDeviceCommand(action, device.address),
              label: '$label ${device.name}',
              requiresConfirmation: action != BluetoothDeviceAction.disconnect,
            )
          : null,
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 1180
            ? 3
            : width >= 780
            ? 2
            : 1;
        final gap = 14.0;
        final itemWidth = (width - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

class _RawGrid extends StatelessWidget {
  const _RawGrid({required this.copy, required this.rows});

  final AppCopy copy;
  final List<_RawPayload> rows;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 960;
        final panels = rows
            .map((row) => _RawPanel(copy: copy, payload: row))
            .toList(growable: false);
        if (!wide) {
          return Column(
            children: [
              for (final panel in panels) ...[
                panel,
                const SizedBox(height: 14),
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < panels.length; i += 1) ...[
              Expanded(child: panels[i]),
              if (i != panels.length - 1) const SizedBox(width: 14),
            ],
          ],
        );
      },
    );
  }
}

class _RawPanel extends StatelessWidget {
  const _RawPanel({required this.copy, required this.payload});

  final AppCopy copy;
  final _RawPayload payload;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.data_object_outlined,
            title: payload.title,
            subtitle: copy.diagnostics.rawPayload,
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SelectableText(
                  payload.value == null
                      ? copy.media.noPayload
                      : formatRaw(payload.value),
                  style: TextStyle(
                    color: colors.textMuted,
                    fontFamily: 'monospace',
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RawPayload {
  const _RawPayload({required this.title, required this.value});

  final String title;
  final Object? value;
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: colors.accent, size: 24),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: colors.text,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(color: colors.textMuted, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: colors.text,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle.isEmpty ? '--' : subtitle,
                style: TextStyle(color: colors.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Flexible(child: trailing),
      ],
    );
  }
}

String _tabLabel(AppCopy copy, MediaTab tab) {
  return switch (tab) {
    MediaTab.camera => copy.media.camera,
    MediaTab.library => copy.media.library,
    MediaTab.audio => copy.media.audio,
    MediaTab.bluetooth => copy.media.bluetooth,
  };
}

String _audioModeLabel(AppCopy copy, WebRtcAudioMode mode) {
  return switch (mode) {
    WebRtcAudioMode.listenOnly => copy.media.listenOnly,
    WebRtcAudioMode.pushToTalk => copy.media.pushToTalk,
    WebRtcAudioMode.headsetConversation => copy.media.headsetConversation,
  };
}

String _webRtcLabel(AppCopy copy, DaemonWebRtcStatus status) {
  return switch (status) {
    DaemonWebRtcStatus.idle => copy.pollingPaused,
    DaemonWebRtcStatus.deferred => copy.unavailable,
    DaemonWebRtcStatus.error => copy.unavailable,
    DaemonWebRtcStatus.live => copy.status.live,
    DaemonWebRtcStatus.closed => copy.media.webRtcClosed,
    DaemonWebRtcStatus.connecting => copy.media.webRtcConnecting,
    DaemonWebRtcStatus.signalling => copy.media.webRtcSignalling,
    DaemonWebRtcStatus.session => copy.media.webRtcSession,
  };
}

StatusTone _webRtcTone(DaemonWebRtcStatus status) {
  return switch (status) {
    DaemonWebRtcStatus.live => StatusTone.good,
    DaemonWebRtcStatus.error || DaemonWebRtcStatus.deferred => StatusTone.warn,
    DaemonWebRtcStatus.idle || DaemonWebRtcStatus.closed => StatusTone.idle,
    _ => StatusTone.info,
  };
}

String _runtimeStatusLabel(AppCopy copy, WebRtcRuntimeStatus status) {
  return switch (status) {
    WebRtcRuntimeStatus.unknown => copy.unknown,
    WebRtcRuntimeStatus.checking => copy.probing,
    WebRtcRuntimeStatus.available => copy.status.ready,
    WebRtcRuntimeStatus.unavailable => copy.unavailable,
  };
}

StatusTone _runtimeTone(WebRtcRuntimeStatus status) {
  return switch (status) {
    WebRtcRuntimeStatus.available => StatusTone.good,
    WebRtcRuntimeStatus.unavailable => StatusTone.warn,
    WebRtcRuntimeStatus.checking => StatusTone.info,
    WebRtcRuntimeStatus.unknown => StatusTone.idle,
  };
}

String _readAudioSummary(Object? audioRaw, AppCopy copy) {
  final payload = unwrapEnvelope(audioRaw);
  if (payload is Map) {
    final playback = payload['playback'];
    if (playback is Map && playback['streamActive'] == true) {
      return copy.online;
    }
  }
  return copy.unknown;
}

String _readAudioBackend(Object? audioRaw) {
  final payload = unwrapEnvelope(audioRaw);
  if (payload is Map) {
    final backend = payload['backend'];
    if (backend is Map && backend['mode'] != null) {
      return backend['mode'].toString();
    }
    if (payload['backend'] is String) return payload['backend'].toString();
  }
  return '--';
}

String _mixerDetail(AppCopy copy, AudioMixerSummary mixer) {
  if (mixer.errors.isNotEmpty) return mixer.errors.first;
  if (mixer.stutterRisk) {
    final reason = mixer.stutterReasons.isEmpty
        ? 'stutter risk'
        : mixer.stutterReasons.first;
    return 'stutter risk: $reason';
  }
  if (mixer.bufferGapCount > 0) {
    return 'buffer gaps ${mixer.bufferGapCount}, max ${mixer.maxBufferGapMs}ms';
  }
  if (mixer.overloaded) return 'latency ${mixer.latencyMs}ms';
  if (mixer.ducking) return copy.media.ducking;
  if (mixer.bluetoothRunning) return copy.media.bluetoothAudioSource;
  if (mixer.running || mixer.available) return copy.media.mixerReady;
  return copy.media.mixerUnavailable;
}

String _mixerRealtimeStats(AudioMixerSummary mixer) {
  return [
    'latency ${mixer.latencyMs}ms',
    'queue ${mixer.queueLevel}ms',
    'drop ${mixer.droppedBuffers}',
    if (mixer.queueUnderrunCount > 0) 'underrun ${mixer.queueUnderrunCount}',
    if (mixer.queueOverrunCount > 0) 'overrun ${mixer.queueOverrunCount}',
    if (mixer.bufferGapCount > 0) 'gaps ${mixer.bufferGapCount}',
    if (mixer.lastBufferGapMs > 0) 'last gap ${mixer.lastBufferGapMs}ms',
    if (mixer.maxBufferGapMs > 0) 'max gap ${mixer.maxBufferGapMs}ms',
    'sources ${mixer.activeSources}',
    if (mixer.pttActive) 'PTT',
    if (mixer.overloaded) 'overloaded',
  ].join(' / ');
}

StatusTone _mixerStatsTone(AudioMixerSummary mixer) {
  if (mixer.errors.isNotEmpty || mixer.stutterLevel == 'bad') {
    return StatusTone.bad;
  }
  if (mixer.stutterRisk || mixer.overloaded) {
    return StatusTone.warn;
  }
  return StatusTone.info;
}

String? _selectedBluetoothAudioAddress(BluetoothStatusSummary status) {
  BluetoothDeviceSummary? fallback;
  for (final device in status.connectedDevices) {
    final address = device.address.trim();
    if (!device.connected || address.isEmpty || address == '--') continue;
    fallback ??= device;
    if (_bluetoothDeviceLooksA2dp(device)) return address;
  }
  return fallback?.address.trim();
}

bool _bluetoothDeviceLooksA2dp(BluetoothDeviceSummary device) {
  final detail = '${device.detail} ${device.raw}'.toLowerCase();
  return detail.contains('a2dp');
}

bool _mixerBluetoothSourceMatchesAddress(
  AudioMixerSummary mixer,
  String? address,
) {
  final normalized = address?.trim().toUpperCase();
  if (normalized == null || normalized.isEmpty || normalized == '--') {
    return true;
  }
  return mixer.bluetoothSource.toUpperCase().contains(normalized);
}

String? _bluetoothAudioStartDisabledReason(
  AppCopy copy, {
  required bool agentOnline,
  required CommandState commandState,
  required RuntimeMode runtimeMode,
  required AudioMixerSummary mixer,
  required String? bluetoothAudioAddress,
}) {
  final base = _mediaCommandDisabledReason(
    copy,
    ReachyCommandId.mediaBluetoothAudioStart,
    agentOnline: agentOnline,
    commandState: commandState,
    runtimeMode: runtimeMode,
  );
  if (base != null) return base;
  if (mixer.bluetoothRunning) {
    if (mixer.stutterRisk ||
        !_mixerBluetoothSourceMatchesAddress(mixer, bluetoothAudioAddress)) {
      return null;
    }
    return _localizedText(copy, '蓝牙源已激活', 'Source already active');
  }
  if (mixer.bluetoothFailed) {
    final detail = mixer.errors.isEmpty ? '' : ': ${mixer.errors.first}';
    return _localizedText(
      copy,
      '蓝牙源失败，先清空混音器$detail',
      'Source failed; clear mixer first$detail',
    );
  }
  return null;
}

String? _bluetoothAudioStopDisabledReason(
  AppCopy copy, {
  required bool agentOnline,
  required CommandState commandState,
  required RuntimeMode runtimeMode,
  required AudioMixerSummary mixer,
}) {
  final base = _mediaCommandDisabledReason(
    copy,
    ReachyCommandId.mediaBluetoothAudioStop,
    agentOnline: agentOnline,
    commandState: commandState,
    runtimeMode: runtimeMode,
    allowInDeepStandby: true,
  );
  if (base != null) return base;
  if (!mixer.bluetoothRunning) {
    return _localizedText(copy, '蓝牙源未激活', 'Source is not active');
  }
  return null;
}

String? _mediaCommandDisabledReason(
  AppCopy copy,
  ReachyCommandId commandId, {
  required bool agentOnline,
  required CommandState commandState,
  required RuntimeMode runtimeMode,
  bool allowInDeepStandby = false,
}) {
  if (!agentOnline) return copy.media.commandUnavailable;
  if (commandState.isBusy(commandId.value)) {
    return _localizedText(copy, '命令执行中', 'Command busy');
  }
  if (commandState.busy) {
    return _localizedText(copy, '其他命令执行中', 'Another command is busy');
  }
  if (runtimeMode == RuntimeMode.deepStandby && !allowInDeepStandby) {
    return copy.media.blockedDeepStandby;
  }
  return null;
}

Object? _firstSnapshotValue(MonitoringSnapshot? snapshot, List<String> ids) {
  for (final id in ids) {
    final value = mediaSnapshotValue(snapshot, id);
    if (value != null) return value;
  }
  return null;
}

num? _readVolume(
  Object? directRaw,
  Object? audioRaw,
  AudioVolumeTarget target,
) {
  final direct = _readNumberFromAny(unwrapEnvelope(directRaw), const [
    'volume',
    'value',
    'level',
  ]);
  if (direct != null) return direct;
  final audio = unwrapEnvelope(audioRaw);
  if (audio is! Map) return null;
  final keys = switch (target) {
    AudioVolumeTarget.output => const [
      'outputVolume',
      'output_volume',
      'speakerVolume',
      'volume',
    ],
    AudioVolumeTarget.microphone => const [
      'microphoneVolume',
      'microphone_volume',
      'micVolume',
    ],
  };
  final fromAudio = _readNumberFromAny(audio, keys);
  if (fromAudio != null) return fromAudio;
  final volumes = audio['volumes'];
  if (volumes is Map) return _readNumberFromAny(volumes, keys);
  return null;
}

num? _readNumberFromAny(Object? value, List<String> keys) {
  if (value is num) return value;
  if (value is String) return num.tryParse(value);
  if (value is! Map) return null;
  for (final key in keys) {
    final item = value[key];
    if (item is num) return item;
    if (item is String) {
      final parsed = num.tryParse(item);
      if (parsed != null) return parsed;
    }
  }
  return null;
}

String _volumeLabel(AppCopy copy, num? value) {
  if (value == null) return copy.media.volumeNotReported;
  return '${value.round()}%';
}

String _pairingDetail(AppCopy copy, BluetoothStatusSummary status) {
  final parts = [
    if (status.pairingSecondsRemaining != null)
      '${status.pairingSecondsRemaining}s',
    if (status.pairingRequest.isNotEmpty) status.pairingRequest,
  ];
  return parts.isEmpty ? copy.media.controlNotice : parts.join(' / ');
}

String _deviceStateLabel(AppCopy copy, BluetoothDeviceSummary device) {
  final states = [
    if (device.connected) copy.media.connected,
    if (device.paired) copy.media.paired,
    if (device.trusted) copy.media.trusted,
  ];
  return states.isEmpty ? '--' : states.join(', ');
}

String _bluetoothActionLabel(AppCopy copy, BluetoothDeviceAction action) {
  return switch (action) {
    BluetoothDeviceAction.trust => copy.media.trustDevice,
    BluetoothDeviceAction.connect => copy.media.connectDevice,
    BluetoothDeviceAction.disconnect => copy.media.disconnectDevice,
    BluetoothDeviceAction.forget => copy.media.forgetDevice,
  };
}

IconData _bluetoothActionIcon(BluetoothDeviceAction action) {
  return switch (action) {
    BluetoothDeviceAction.trust => Icons.verified_user_outlined,
    BluetoothDeviceAction.connect => Icons.link_rounded,
    BluetoothDeviceAction.disconnect => Icons.link_off_rounded,
    BluetoothDeviceAction.forget => Icons.delete_outline_rounded,
  };
}

String _pathLabel(AppCopy copy) {
  return copy.language == AppLanguage.zh ? '路径' : 'Path';
}

String _localizedText(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}
