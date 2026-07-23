import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../features/control/command_controller.dart';
import '../../features/control/control_panels.dart';
import '../../services/commands/reachy_command_models.dart';
import '../../services/endpoints/edge_catalog.dart';
import '../../services/http/url_builder.dart';
import '../../services/monitoring/runtime_mode.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'media_controller.dart';
import 'media_models.dart';

class MediaPage extends StatefulWidget {
  const MediaPage({
    super.key,
    required this.commandState,
    required this.config,
    required this.controller,
    required this.copy,
    required this.events,
    required this.onCommand,
    required this.runtimeMode,
  });

  final CommandState commandState;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final List<EventLogEntry> events;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;

  @override
  State<MediaPage> createState() => _MediaPageState();
}

class _MediaPageState extends State<MediaPage> {
  int _lastNoticeSequence = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleControllerNotice);
  }

  @override
  void didUpdateWidget(covariant MediaPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_handleControllerNotice);
      widget.controller.addListener(_handleControllerNotice);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerNotice);
    super.dispose();
  }

  void _handleControllerNotice() {
    final notice = widget.controller.state.operationNotice;
    if (notice == null || notice.sequence <= _lastNoticeSequence || !mounted) {
      return;
    }
    _lastNoticeSequence = notice.sequence;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(notice.message),
          duration: const Duration(seconds: 2),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppPanel(
          child: SegmentedTabs<MediaTab>(
            selected: state.tab,
            values: MediaTab.values,
            labelBuilder: (tab) => _tabLabel(widget.copy, tab),
            onChanged: (tab) {
              widget.controller.setTab(tab, widget.copy.media);
            },
          ),
        ),
        const SizedBox(height: 14),
        switch (state.tab) {
          MediaTab.camera => _CameraTab(
            config: widget.config,
            controller: widget.controller,
            copy: widget.copy,
            events: widget.events,
            state: state,
          ),
          MediaTab.audio => _AudioTab(
            commandState: widget.commandState,
            config: widget.config,
            controller: widget.controller,
            copy: widget.copy,
            onCommand: widget.onCommand,
            runtimeMode: widget.runtimeMode,
          ),
          MediaTab.bluetooth => _BluetoothTab(
            commandState: widget.commandState,
            config: widget.config,
            controller: widget.controller,
            copy: widget.copy,
            onCommand: widget.onCommand,
            runtimeMode: widget.runtimeMode,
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
    required this.events,
    required this.state,
  });

  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final List<EventLogEntry> events;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final edge = state.runtime;
    final cameraDiagnostic = !edge.available
        ? copy.media.edgeServiceOffline
        : !edge.daemonAvailable
        ? copy.media.daemonCameraOffline
        : edge.errorMessage.isNotEmpty
        ? edge.errorMessage
        : _edgeVideoStateLabel(copy, edge);
    final livePreviewAvailable =
        edge.available && edge.daemonAvailable && edge.videoState != 'faulted';
    final liveKit = state.liveKit;
    final recording = normalizeRecordingStatus(state.recordingStatus);
    final recordingBlockedReason = _edgeRecordingBlockedReason(
      copy: copy,
      runtime: edge,
    );
    final fpsLabel = edge.videoFps <= 0
        ? _liveKitStatsLabel(liveKit)
        : '${edge.videoFps.toStringAsFixed(1)} FPS';
    final sourceName = _localizedText(
      copy,
      'Reachy daemon 摄像头 / Edge 原生 LiveKit',
      'Reachy daemon camera / Edge native LiveKit',
    );
    final resolution = edge.videoWidth > 0 && edge.videoHeight > 0
        ? '${edge.videoWidth} x ${edge.videoHeight}'
        : '--';
    return Column(
      children: [
        _MetricGrid(
          children: [
            MetricCard(
              icon: Icons.dns_outlined,
              label: copy.media.edgeMediaRuntime,
              value: _edgeVideoStateLabel(copy, edge),
              detail: edge.available
                  ? 'revision ${edge.revision} / ${edge.observedAt}'
                  : _localizedText(
                      copy,
                      'Edge 服务未运行',
                      'Edge service is not running',
                    ),
              tone: edge.videoLive
                  ? StatusTone.good
                  : edge.available
                  ? StatusTone.idle
                  : StatusTone.bad,
            ),
            MetricCard(
              icon: Icons.videocam_outlined,
              label: 'LiveKit',
              value: _liveKitLabel(copy, liveKit.status),
              detail: liveKit.detail.isEmpty
                  ? 'LiveKit video starts after you click Start live video'
                  : liveKit.detail,
              tone: _liveKitTone(liveKit.status),
            ),
            MetricCard(
              icon: Icons.photo_camera_outlined,
              label: copy.media.cameraSources,
              value: edge.daemonAvailable ? '1' : '0',
              detail: sourceName,
              tone: edge.daemonAvailable ? StatusTone.good : StatusTone.bad,
            ),
            MetricCard(
              icon: Icons.fit_screen_outlined,
              label: copy.media.currentResolution,
              value: resolution,
              detail: fpsLabel,
              tone: resolution == '--' ? StatusTone.idle : StatusTone.info,
            ),
          ],
        ),
        if (state.errorMessage != null && state.errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 12),
          StatusPill(
            icon: Icons.error_outline_rounded,
            label: copy.media.mediaOperationFailed,
            value: _mediaOperationErrorLabel(copy, state.errorMessage!),
            tone: StatusTone.bad,
            expanded: true,
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 1120;
            final preview = _CameraPreviewDashboard(
              cameraDiagnostic: cameraDiagnostic,
              config: config,
              controller: controller,
              copy: copy,
              fpsLabel: fpsLabel,
              recording: recording,
              recordingBlockedReason: recordingBlockedReason,
              state: state,
            );
            final controls = _CameraControlDashboard(
              cameraDiagnostic: cameraDiagnostic,
              config: config,
              controller: controller,
              copy: copy,
              livePreviewAvailable: livePreviewAvailable,
              recording: recording,
              recordingBlockedReason: recordingBlockedReason,
              sourceName: sourceName,
              state: state,
            );
            if (!wide) {
              return Column(
                children: [preview, const SizedBox(height: 14), controls],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 11, child: preview),
                const SizedBox(width: 14),
                Expanded(flex: 12, child: controls),
              ],
            );
          },
        ),
        if (!recording.running &&
            recording.path != '--' &&
            recording.sizeBytes > 0) ...[
          const SizedBox(height: 14),
          StatusPill(
            icon: Icons.movie_creation_outlined,
            label: recording.recoveredFromMediaRoot
                ? copy.media.recoveredRecordingUnverified
                : copy.media.recentRecording,
            value:
                '${_formatDurationMs(recording.durationMs)} · ${_formatMediaBytes(recording.sizeBytes)} · ${recording.videoCodec}${recording.hasAudio ? '/${recording.audioCodec}' : ''}',
            tone: recording.recoveredFromMediaRoot
                ? StatusTone.warn
                : StatusTone.good,
            expanded: true,
          ),
        ],
        const SizedBox(height: 14),
        _RecentMediaEventsPanel(copy: copy, events: _recentMediaEvents(events)),
      ],
    );
  }
}

class _CameraPreviewDashboard extends StatelessWidget {
  const _CameraPreviewDashboard({
    required this.cameraDiagnostic,
    required this.config,
    required this.controller,
    required this.copy,
    required this.fpsLabel,
    required this.recording,
    required this.recordingBlockedReason,
    required this.state,
  });

  final String cameraDiagnostic;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final String fpsLabel;
  final MediaRecordingSummary recording;
  final String? recordingBlockedReason;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final liveKit = state.liveKit;
    final runtime = state.runtime;
    final liveVideo =
        runtime.videoLive &&
        liveKit.status == LiveKitSessionStatus.live &&
        liveKit.surface?.hasVideo == true;
    final placeholder = EmptyState(
      icon: Icons.videocam_off_outlined,
      title: !runtime.available || liveKit.status == LiveKitSessionStatus.error
          ? copy.media.webRtcError
          : copy.media.camera,
      description: !runtime.available
          ? _localizedText(copy, 'Edge 服务未运行', 'Edge service is not running')
          : !runtime.daemonAvailable
          ? copy.media.daemonCameraOffline
          : liveKit.status == LiveKitSessionStatus.error
          ? liveKit.detail
          : liveKit.capabilities.available
          ? copy.media.liveKitReadyHint
          : 'LiveKit runtime is unavailable',
    );
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 22,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child:
                    liveKit.surface?.buildView(placeholder: placeholder) ??
                    placeholder,
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.18),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.34),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if ((liveKit.running || runtime.videoState == 'starting') &&
                  !liveVideo)
                Center(
                  child: _VideoWaitingOverlay(
                    title: 'WAIT',
                    detail: liveKit.detail.isEmpty
                        ? 'LiveKit connected; waiting for robot video track'
                        : liveKit.detail,
                  ),
                ),
              if (!runtime.available || runtime.videoState == 'faulted')
                Center(
                  child: _VideoWaitingOverlay(
                    title: 'ERROR',
                    detail: cameraDiagnostic,
                  ),
                ),
              Positioned(
                top: 14,
                left: 14,
                child: _OverlayBadge(
                  icon: Icons.circle,
                  label: liveVideo
                      ? 'LIVE'
                      : !runtime.available || runtime.videoState == 'faulted'
                      ? 'ERROR'
                      : liveKit.running
                      ? 'WAIT'
                      : copy.status.ready,
                  tone: liveVideo
                      ? StatusTone.good
                      : !runtime.available || runtime.videoState == 'faulted'
                      ? StatusTone.bad
                      : liveKit.running
                      ? StatusTone.warn
                      : StatusTone.idle,
                ),
              ),
              Positioned(
                left: 14,
                bottom: 14,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _OverlayBadge(
                      label: fpsLabel,
                      tone: fpsLabel == '-- FPS'
                          ? StatusTone.idle
                          : StatusTone.info,
                    ),
                    if (recording.running)
                      _OverlayBadge(
                        icon: Icons.fiber_manual_record,
                        label: _localizedText(copy, '录制中', 'REC'),
                        tone: StatusTone.bad,
                      ),
                  ],
                ),
              ),
              Positioned(
                right: 14,
                bottom: 14,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _OverlayIconButton(
                      icon: state.capturing
                          ? Icons.hourglass_top_rounded
                          : Icons.photo_camera_outlined,
                      tooltip: copy.media.captureStill,
                      onPressed:
                          state.capturing || !runtime.canScreenshot.allowed
                          ? null
                          : () => unawaited(
                              controller.captureStill(config, copy.media),
                            ),
                    ),
                    _OverlayIconButton(
                      icon: recording.running
                          ? Icons.stop_circle_outlined
                          : Icons.fiber_manual_record_outlined,
                      tooltip: recording.running
                          ? copy.media.stopRecording
                          : recordingBlockedReason ?? copy.media.startRecording,
                      onPressed:
                          state.recordingBusy ||
                              (recording.running
                                  ? !runtime.canStopRecording.allowed
                                  : !runtime.canStartRecording.allowed)
                          ? null
                          : () => unawaited(
                              recording.running
                                  ? controller.stopRecording(config, copy.media)
                                  : controller.startRecording(
                                      config,
                                      copy.media,
                                    ),
                            ),
                    ),
                    _OverlayIconButton(
                      icon: Icons.fullscreen_outlined,
                      tooltip: _localizedText(copy, '全屏', 'Fullscreen'),
                      onPressed: null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CameraControlDashboard extends StatelessWidget {
  const _CameraControlDashboard({
    required this.cameraDiagnostic,
    required this.config,
    required this.controller,
    required this.copy,
    required this.livePreviewAvailable,
    required this.recording,
    required this.recordingBlockedReason,
    required this.sourceName,
    required this.state,
  });

  final String cameraDiagnostic;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final bool livePreviewAvailable;
  final MediaRecordingSummary recording;
  final String? recordingBlockedReason;
  final String sourceName;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final liveKit = state.liveKit;
    final bluetoothPriority = state.runtime.bluetoothRunning;
    return AppPanel(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 620;
          final controls = _CameraActionsColumn(
            config: config,
            controller: controller,
            copy: copy,
            recording: recording,
            recordingBlockedReason: recordingBlockedReason,
            state: state,
            liveKit: liveKit,
          );
          final status = _StatusOverview(
            copy: copy,
            runtime: state.runtime,
            localVideoVisible:
                liveKit.status == LiveKitSessionStatus.live &&
                liveKit.surface?.hasVideo == true,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionTitle(
                icon: Icons.photo_camera_outlined,
                title: copy.media.cameraControl,
                subtitle: copy.media.manualTraffic,
              ),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: state.runtime.captureEnabled,
                  onChanged: state.runtime.available
                      ? (enabled) => unawaited(
                          controller.setCaptureEnabled(config, enabled),
                        )
                      : null,
                  title: Text(copy.media.captureMaster),
                  subtitle: Text(
                    state.runtime.captureEnabled
                        ? copy.media.captureOnDemand
                        : copy.media.captureDisabled,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _ReadOnlySourceSelector(
                label: copy.media.streamSource,
                value: livePreviewAvailable
                    ? sourceName
                    : '$sourceName / $cameraDiagnostic',
                online: livePreviewAvailable,
              ),
              const SizedBox(height: 14),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: controls),
                    const SizedBox(width: 14),
                    Expanded(flex: 2, child: status),
                  ],
                )
              else ...[
                controls,
                const SizedBox(height: 14),
                status,
              ],
              const SizedBox(height: 14),
              if (bluetoothPriority) ...[
                const SizedBox(height: 12),
                StatusPill(
                  icon: Icons.settings_input_antenna_outlined,
                  label: 'Agent Camera',
                  value: _localizedText(
                    copy,
                    '蓝牙继续播放 · 机器人实时音频与 PTT 已暂停',
                    'Bluetooth continues; robot live audio and PTT are paused',
                  ),
                  tone: StatusTone.warn,
                  expanded: true,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CameraActionsColumn extends StatelessWidget {
  const _CameraActionsColumn({
    required this.config,
    required this.controller,
    required this.copy,
    required this.recording,
    required this.recordingBlockedReason,
    required this.state,
    required this.liveKit,
  });

  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final MediaRecordingSummary recording;
  final String? recordingBlockedReason;
  final MediaState state;
  final LiveKitSessionState liveKit;

  @override
  Widget build(BuildContext context) {
    final runtime = state.runtime;
    final recordingActive =
        recording.running ||
        state.recordingUiPhase == RecordingUiPhase.recording;
    final recordingLabel = switch (state.recordingUiPhase) {
      RecordingUiPhase.starting => copy.media.recordingStarting,
      RecordingUiPhase.finalizing => copy.media.recordingEnding,
      RecordingUiPhase.recording => copy.media.stopRecording,
      RecordingUiPhase.idle =>
        recording.running
            ? copy.media.stopRecording
            : copy.media.startRecording,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: liveKit.desktopListenDesired,
            onChanged: liveKit.live && !runtime.bluetoothRunning
                ? (enabled) => unawaited(
                    controller.setDesktopListenEnabled(config, enabled),
                  )
                : null,
            title: Text(
              _localizedText(
                copy,
                '听取机器人声音（机器人→电脑）',
                'Listen to robot audio (robot → computer)',
              ),
            ),
            subtitle: Text(
              liveKit.desktopListenDesired
                  ? _localizedText(
                      copy,
                      '机器人声音已按需传到电脑',
                      'Robot audio is enabled on demand',
                    )
                  : _localizedText(
                      copy,
                      '默认关闭；视频不会处理或播放机器人音频',
                      'Off by default; video does not process or play robot audio',
                    ),
            ),
          ),
        ),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: liveKit.captureAudioEvidenceArmed,
            onChanged: liveKit.live && !liveKit.voiceDiagnosticsActive
                ? controller.setCaptureAudioEvidenceArmed
                : null,
            title: Text(
              _localizedText(
                copy,
                '下一次真实 PTT 或回声探测保存最多 15 秒音频',
                'Save up to 15 seconds for the next real PTT or echo probe',
              ),
            ),
            subtitle: Text(
              _localizedText(
                copy,
                '一次性本地开关；未开启时只记录指标，完成后自动关闭',
                'One-shot local switch; metrics only by default and resets automatically',
              ),
            ),
          ),
        ),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: liveKit.voiceDiagnosticsActive,
            onChanged: liveKit.live && !runtime.bluetoothRunning
                ? (enabled) => unawaited(
                    controller.setVoiceDiagnosticsEnabled(config, enabled),
                  )
                : null,
            title: Text(_localizedText(copy, '语音诊断', 'Voice diagnostics')),
            subtitle: Text(
              _localizedText(
                copy,
                '仅在诊断期间创建电脑麦克风轨道；通过真实听音前不作为正式通话功能',
                'Creates the computer microphone only for diagnostics; not a released calling feature yet',
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ActionButton(
              icon: liveKit.running
                  ? Icons.play_circle_fill_rounded
                  : Icons.play_circle_outline_rounded,
              label: copy.media.startCameraLive,
              onPressed:
                  liveKit.running ||
                      !liveKit.capabilities.available ||
                      !runtime.canStartLive.allowed
                  ? null
                  : () => unawaited(
                      controller.startLiveKitPreview(config, copy.media),
                    ),
            ),
            ActionButton(
              icon: Icons.stop_circle_outlined,
              label: copy.media.stopCameraLive,
              onPressed: !runtime.canStopLive.allowed && !liveKit.running
                  ? null
                  : () => unawaited(
                      controller.stopLiveKitPreview(config, copy.media),
                    ),
            ),
            if (liveKit.voiceDiagnosticsActive)
              _PushToTalkButton(
                enabled: liveKit.running && liveKit.pttReady,
                active: liveKit.pttActive,
                label: _localizedText(copy, '按住说话', 'Hold to talk'),
                onStart: () => controller.startPushToTalk(config),
                onStop: () => controller.stopPushToTalk(config),
              ),
            if (liveKit.voiceDiagnosticsActive)
              ActionButton(
                icon: Icons.graphic_eq_rounded,
                label: _localizedText(
                  copy,
                  liveKit.echoProbeState == 'running'
                      ? '机器端回声探测中'
                      : '运行机器端回声探测',
                  liveKit.echoProbeState == 'running'
                      ? 'Robot echo probe running'
                      : 'Run robot echo probe',
                ),
                onPressed:
                    liveKit.pttReady &&
                        !liveKit.pttActive &&
                        liveKit.echoProbeState != 'running' &&
                        liveKit.echoProbeState != 'starting'
                    ? () => unawaited(controller.startEchoProbe(config))
                    : null,
              ),
            ActionButton(
              icon: state.capturing
                  ? Icons.hourglass_top_rounded
                  : Icons.photo_camera_outlined,
              label: copy.media.captureStill,
              onPressed: state.capturing || !runtime.canScreenshot.allowed
                  ? null
                  : () =>
                        unawaited(controller.captureStill(config, copy.media)),
            ),
            ActionButton(
              icon: state.recordingBusy
                  ? Icons.hourglass_top_rounded
                  : recordingActive
                  ? Icons.stop_circle_outlined
                  : Icons.fiber_manual_record_outlined,
              label: recordingLabel,
              onPressed:
                  state.recordingBusy ||
                      (recordingActive
                          ? !runtime.canStopRecording.allowed
                          : !runtime.canStartRecording.allowed)
                  ? null
                  : () => unawaited(
                      recordingActive
                          ? controller.stopRecording(config, copy.media)
                          : controller.startRecording(config, copy.media),
                    ),
            ),
          ],
        ),
        if (liveKit.voiceDiagnosticsActive) ...[
          const SizedBox(height: 8),
          Text(
            _localizedText(
              copy,
              '机器端回声探测只测 Reachy 扬声器 → XMOS 麦克风的声学残留；不覆盖电脑麦克风、LiveKit 或 Edge 的真实 PTT 重复传输。PTT 是否通过仍以链路计数和现场听感为准。',
              'The robot echo probe only measures acoustic leakage from the Reachy speaker into the XMOS microphone. It does not validate the computer microphone, LiveKit, or Edge PTT transport.',
            ),
          ),
        ],
        if (liveKit.echoProbeDetail.isNotEmpty)
          Text(
            liveKit.echoEvidencePath.isEmpty
                ? liveKit.echoProbeDetail
                : '${liveKit.echoProbeDetail}\n${liveKit.echoEvidencePath}',
          ),
        if (!recording.running && recordingBlockedReason != null) ...[
          const SizedBox(height: 10),
          StatusPill(
            icon: Icons.info_outline_rounded,
            label: copy.media.recording,
            value: recordingBlockedReason!,
            tone: StatusTone.warn,
            expanded: true,
          ),
        ],
      ],
    );
  }
}

String? _edgeRecordingBlockedReason({
  required AppCopy copy,
  required EdgeMediaRuntimeState runtime,
}) {
  if (runtime.recordingRunning || runtime.canStartRecording.allowed) {
    return null;
  }
  return _mediaAbilityReason(copy, runtime.canStartRecording.reasonCode);
}

String _mediaOperationErrorLabel(AppCopy copy, String error) {
  final normalized = error.toLowerCase();
  if (normalized.contains('edge_service_unavailable') ||
      normalized.contains('edge_not_checked')) {
    return copy.media.edgeServiceOffline;
  }
  if (normalized.contains('media_recording_empty_file')) {
    return _localizedText(
      copy,
      'media_recording_empty_file: 录像文件为空，本次录制没有有效视频帧',
      'media_recording_empty_file: Recording file is empty; no valid video or audio was captured; file deleted',
    );
  }
  if (normalized.contains('media_recording_no_video_frame')) {
    return _localizedText(
      copy,
      'media_recording_no_video_frame: 摄像头没有输出有效画面，未开始录像',
      'media_recording_no_video_frame: Camera has no valid video frame; recording was not started',
    );
  }
  if (normalized.contains('media_recording_missing_audio')) {
    return _localizedText(
      copy,
      'media_recording_missing_audio: 录像缺少机器人麦克风音轨，文件已删除',
      'media_recording_missing_audio: Recording has no robot microphone audio track; file deleted',
    );
  }
  if (normalized.contains('media_recording_audio_unavailable')) {
    return _localizedText(
      copy,
      'media_recording_audio_unavailable: Robot microphone audio is unavailable; no recording file was created',
      'media_recording_audio_unavailable: Robot microphone audio is unavailable; no recording file was created',
    );
  }
  if (normalized.contains('media_recording_audio_encoder_missing')) {
    return _localizedText(
      copy,
      'media_recording_audio_encoder_missing: AAC audio encoder is missing; no recording file was created',
      'media_recording_audio_encoder_missing: AAC audio encoder is missing; no recording file was created',
    );
  }
  if (normalized.contains('media_recording_missing_video')) {
    return _localizedText(
      copy,
      'media_recording_missing_video: 录像缺少有效视频轨，文件已删除',
      'media_recording_missing_video: Recording has no valid video track; file deleted',
    );
  }
  if (normalized.contains('bluealsa_player_version_unsupported')) {
    return _localizedText(
      copy,
      'bluealsa_player_version_unsupported: 当前 bluealsa-aplay 缺少独占单流播放所需参数',
      'bluealsa_player_version_unsupported: bluealsa-aplay lacks the required exclusive single-stream options',
    );
  }
  return error;
}

class _ReadOnlySourceSelector extends StatelessWidget {
  const _ReadOnlySourceSelector({
    required this.label,
    required this.online,
    required this.value,
  });

  final String label;
  final bool online;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(
              Icons.circle,
              color: (online ? StatusTone.good : StatusTone.idle).color(colors),
              size: 13,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: colors.textDim,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.expand_more_rounded, color: colors.textMuted, size: 20),
          ],
        ),
      ),
    );
  }
}

class _StatusOverview extends StatelessWidget {
  const _StatusOverview({
    required this.copy,
    required this.runtime,
    required this.localVideoVisible,
  });

  final AppCopy copy;
  final EdgeMediaRuntimeState runtime;
  final bool localVideoVisible;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              copy.media.statusOverview,
              style: TextStyle(color: colors.text, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            _StatusCheckRow(
              label: copy.media.edgeServiceOnline,
              ok: runtime.available,
              detail: runtime.available
                  ? null
                  : _localizedText(
                      copy,
                      'Edge 服务未运行',
                      'Edge service is not running',
                    ),
            ),
            _StatusCheckRow(
              label: copy.media.liveVideoVisible,
              ok: runtime.videoLive,
              warnWhenFalse: runtime.videoState == 'starting',
              detail: runtime.videoLive
                  ? null
                  : runtime.videoState == 'starting'
                  ? _edgeVideoStateLabel(copy, runtime)
                  : copy.media.liveVideoStopped,
            ),
            _StatusCheckRow(
              label: copy.media.localVideoRendered,
              ok: localVideoVisible,
              warnWhenFalse: runtime.videoLive,
            ),
            _StatusCheckRow(
              label: _localizedText(copy, '实时音频', 'Live audio'),
              ok:
                  runtime.audioMode == 'idle' ||
                  runtime.audioMode == 'robot_audio' ||
                  runtime.audioMode == 'ptt',
              warnWhenFalse:
                  runtime.videoLive &&
                  const {'bluetooth', 'faulted'}.contains(runtime.audioMode),
              detail: runtime.videoLive && runtime.audioMode == 'bluetooth'
                  ? _localizedText(
                      copy,
                      '视频运行中 · 实时音频因蓝牙暂停',
                      'Video live · real-time audio paused for Bluetooth',
                    )
                  : runtime.videoLive && runtime.audioMode == 'faulted'
                  ? _localizedText(
                      copy,
                      '视频可用 · 实时语音故障',
                      'Video available · live voice faulted',
                    )
                  : runtime.audioMode == 'idle'
                  ? _localizedText(
                      copy,
                      '默认关闭；实时视频不处理或播放机器人声音',
                      'Off by default; live video does not process or play robot audio',
                    )
                  : runtime.audioMode,
            ),
            _StatusCheckRow(
              label: _localizedText(copy, '视频意图', 'Video intent'),
              ok: runtime.videoDesiredState == 'live'
                  ? runtime.videoBridgeState == 'running'
                  : runtime.videoDesiredState == 'idle',
              warnWhenFalse: runtime.videoDesiredState == 'live',
              detail:
                  '${runtime.videoDesiredState} / bridge ${runtime.videoBridgeState}',
            ),
            _StatusCheckRow(
              label: _localizedText(copy, '视频租约', 'Video lease'),
              ok: runtime.videoLeaseOwner.isNotEmpty
                  ? runtime.videoDesiredState == 'live'
                  : runtime.videoDesiredState == 'idle',
              warnWhenFalse: runtime.videoDesiredState == 'live',
              detail: _bridgeLeaseDetail(runtime),
            ),
          ],
        ),
      ),
    );
  }
}

String _bridgeLeaseDetail(EdgeMediaRuntimeState runtime) {
  if (runtime.videoLeaseOwner.isEmpty) return '--';
  final renewed = runtime.videoLastLeaseRenewedAt > 0
      ? DateTime.fromMillisecondsSinceEpoch(
          (runtime.videoLastLeaseRenewedAt * 1000).round(),
        ).toLocal()
      : null;
  final renewedLabel = renewed == null
      ? '--'
      : '${renewed.hour.toString().padLeft(2, '0')}:${renewed.minute.toString().padLeft(2, '0')}:${renewed.second.toString().padLeft(2, '0')}';
  return '${runtime.videoLeaseOwner} / age ${runtime.videoLeaseAgeSeconds.toStringAsFixed(1)}s / renew $renewedLabel';
}

class _StatusCheckRow extends StatelessWidget {
  const _StatusCheckRow({
    required this.label,
    required this.ok,
    this.detail,
    this.warnWhenFalse = false,
  });

  final String label;
  final bool ok;
  final String? detail;
  final bool warnWhenFalse;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final tone = ok
        ? StatusTone.good
        : warnWhenFalse
        ? StatusTone.warn
        : StatusTone.bad;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            color: tone.color(colors),
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: colors.textMuted, fontSize: 13),
                ),
                if (detail != null && detail!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.textDim, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayBadge extends StatelessWidget {
  const _OverlayBadge({required this.label, required this.tone, this.icon});

  final IconData? icon;
  final String label;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.54),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: tone.color(colors), size: 12),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoWaitingOverlay extends StatelessWidget {
  const _VideoWaitingOverlay({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.58),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: colors.warn,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                detail,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: SizedBox.square(
        dimension: 42,
        child: FilledButton.tonal(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            padding: EdgeInsets.zero,
            backgroundColor: Colors.black.withValues(alpha: 0.48),
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.black.withValues(alpha: 0.28),
            disabledForegroundColor: Colors.white54,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: Icon(icon, size: 20),
        ),
      ),
    );
  }
}

class _RecentMediaEventsPanel extends StatelessWidget {
  const _RecentMediaEventsPanel({required this.copy, required this.events});

  final AppCopy copy;
  final List<EventLogEntry> events;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.monitor_heart_outlined,
            title: copy.media.recentEvents,
            subtitle: copy.media.mediaControlErrors,
          ),
          const SizedBox(height: 12),
          if (events.isEmpty)
            EmptyState(
              icon: Icons.event_note_outlined,
              title: copy.eventLogEmpty,
              description: copy.media.noPayload,
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 980;
                final cards = [
                  for (final event in events)
                    _RecentEventCard(copy: copy, event: event),
                ];
                if (!wide) {
                  return Column(
                    children: [
                      for (final card in cards) ...[
                        card,
                        const SizedBox(height: 10),
                      ],
                    ],
                  );
                }
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final card in cards)
                      SizedBox(
                        width: (constraints.maxWidth - 36) / 4,
                        child: card,
                      ),
                  ],
                );
              },
            ),
          if (events.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _localizedText(
                copy,
                'Source: EventLogController',
                'Source: EventLogController',
              ),
              style: TextStyle(color: colors.textDim, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

class _RecentEventCard extends StatelessWidget {
  const _RecentEventCard({required this.copy, required this.event});

  final AppCopy copy;
  final EventLogEntry event;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final tone = _eventTone(event.level);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(_eventIcon(event), color: tone.color(colors), size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatEventTime(event.timestamp),
                    style: TextStyle(color: colors.textMuted, fontSize: 12),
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

// ignore: unused_element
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
    final notLoaded = state.libraryStatus == null && state.libraryFiles == null;
    final hardError =
        notLoaded ||
        !status.ready &&
            (status.errors.isNotEmpty ||
                status.errorCode.isNotEmpty ||
                state.libraryStatus != null);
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
              value: hardError ? copy.unavailable : '${items.length}',
              detail: status.rootPath,
              tone: hardError
                  ? StatusTone.bad
                  : items.isEmpty
                  ? StatusTone.idle
                  : StatusTone.good,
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
        if (state.errorMessage != null && state.errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 12),
          StatusPill(
            icon: Icons.error_outline_rounded,
            label: _localizedText(
              copy,
              '媒体库操作失败',
              'Media library action failed',
            ),
            value: _mediaOperationErrorLabel(copy, state.errorMessage!),
            tone: StatusTone.bad,
            expanded: true,
          ),
        ],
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
              if (hardError)
                _LibraryHardErrorPanel(copy: copy, status: status)
              else if (items.isEmpty)
                EmptyState(
                  icon: Icons.perm_media_outlined,
                  title: copy.media.libraryEmpty,
                  description: copy.media.libraryEmptyDetail,
                )
              else
                for (final item in items) ...[
                  _LibraryItemRow(
                    config: config,
                    controller: controller,
                    copy: copy,
                    item: item,
                    busy: state.libraryActionBusyId == item.id
                        ? state.libraryActionBusyLabel
                        : null,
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

class _LibraryItemRow extends StatelessWidget {
  const _LibraryItemRow({
    required this.config,
    required this.controller,
    required this.copy,
    required this.item,
    required this.busy,
  });

  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final MediaLibraryItem item;
  final String? busy;

  @override
  Widget build(BuildContext context) {
    final archiveBusy = busy == 'archive';
    final deleteBusy = busy == 'delete';
    final anyBusy = busy != null;
    final thumbnailPath = item.thumbnailUrl.isNotEmpty
        ? item.thumbnailUrl
        : EdgeEndpoints.mediaLibraryThumbnail(item.id);
    final thumbnailUrl = edgeHttpUri(config, thumbnailPath).toString();
    final subtitle = [
      item.category,
      item.mediaType,
      item.sizeLabel,
      item.modifiedLabel,
    ].where((part) => part != '--' && part.isNotEmpty).join(' / ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LibraryThumbnail(item: item, url: thumbnailUrl),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: TextStyle(
                  color: context.consoleColors.text,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle.isEmpty ? '--' : subtitle,
                style: TextStyle(
                  color: context.consoleColors.textMuted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatusPill(
                    label: _pathLabel(copy),
                    value: item.relativePath,
                    tone: StatusTone.info,
                  ),
                  if (item.archived)
                    StatusPill(
                      icon: Icons.inventory_2_outlined,
                      label: _localizedText(copy, '状态', 'Status'),
                      value: _localizedText(copy, '已归档', 'Archived'),
                      tone: StatusTone.idle,
                    ),
                  if (item.isEmptyRecording)
                    StatusPill(
                      icon: Icons.error_outline_rounded,
                      label: _localizedText(copy, '录像', 'Recording'),
                      value: _localizedText(copy, '空文件', 'Empty file'),
                      tone: StatusTone.bad,
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionButton(
              icon: archiveBusy
                  ? Icons.hourglass_top_rounded
                  : Icons.archive_outlined,
              label: _localizedText(copy, '归档', 'Archive'),
              onPressed: anyBusy || !item.canArchive
                  ? null
                  : () => unawaited(_confirmAndArchive(context)),
            ),
            ActionButton(
              icon: deleteBusy
                  ? Icons.hourglass_top_rounded
                  : Icons.delete_outline_rounded,
              label: _localizedText(copy, '删除', 'Delete'),
              destructive: true,
              onPressed: anyBusy
                  ? null
                  : () => unawaited(_confirmAndDelete(context)),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmAndArchive(BuildContext context) async {
    final confirmed = await _confirmLibraryAction(
      context,
      title: _localizedText(copy, '归档媒体文件', 'Archive media file'),
      message: _localizedText(
        copy,
        '归档会移动文件位置，归档后列表会刷新。',
        'Archiving moves the file and refreshes the library list.',
      ),
      item: item,
      confirmLabel: _localizedText(copy, '归档', 'Archive'),
      destructive: false,
    );
    if (confirmed && context.mounted) {
      await controller.archiveLibraryItem(config, item);
    }
  }

  Future<void> _confirmAndDelete(BuildContext context) async {
    final confirmed = await _confirmLibraryAction(
      context,
      title: _localizedText(copy, '删除媒体文件', 'Delete media file'),
      message: _localizedText(
        copy,
        '删除会从媒体库移除此文件，此操作不可撤销。',
        'Deleting removes this file from the media library and cannot be undone.',
      ),
      item: item,
      confirmLabel: _localizedText(copy, '删除', 'Delete'),
      destructive: true,
    );
    if (confirmed && context.mounted) {
      await controller.deleteLibraryItem(config, item);
    }
  }
}

class _LibraryThumbnail extends StatelessWidget {
  const _LibraryThumbnail({required this.item, required this.url});

  final MediaLibraryItem item;
  final String url;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return SizedBox(
      width: 104,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceAlt,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.border),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _canRenderNetworkThumbnail(item)
                ? Image.network(
                    url,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) {
                      return _LibraryThumbnailPlaceholder(item: item);
                    },
                  )
                : _LibraryThumbnailPlaceholder(item: item),
          ),
        ),
      ),
    );
  }
}

class _LibraryThumbnailPlaceholder extends StatelessWidget {
  const _LibraryThumbnailPlaceholder({required this.item});

  final MediaLibraryItem item;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Center(
      child: Icon(
        item.isVideo
            ? Icons.movie_creation_outlined
            : Icons.insert_drive_file_outlined,
        color: colors.textMuted,
        size: 28,
      ),
    );
  }
}

Future<bool> _confirmLibraryAction(
  BuildContext context, {
  required String title,
  required String message,
  required MediaLibraryItem item,
  required String confirmLabel,
  required bool destructive,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: Text(title),
        content: Text('$message\n\n${item.name}\n${item.relativePath}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  )
                : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result == true;
}

bool _canRenderNetworkThumbnail(MediaLibraryItem item) {
  final type = item.mediaType.toLowerCase();
  final path = item.relativePath.toLowerCase();
  return type.startsWith('image/') ||
      path.endsWith('.jpg') ||
      path.endsWith('.jpeg') ||
      path.endsWith('.png') ||
      path.endsWith('.gif') ||
      path.endsWith('.webp');
}

class _LibraryHardErrorPanel extends StatelessWidget {
  const _LibraryHardErrorPanel({required this.copy, required this.status});

  final AppCopy copy;
  final MediaLibraryStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final code = status.errorCode.isNotEmpty
        ? status.errorCode
        : status.errors.isEmpty
        ? 'media_library_unavailable'
        : status.errors.first;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: StatusTone.bad.color(colors)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: StatusTone.bad.color(colors),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _localizedText(
                      copy,
                      'Media library root is not ready',
                      'Media library root is not ready',
                    ),
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _InfoRow(
              title: 'code',
              subtitle: code,
              trailing: StatusPill(
                label: copy.media.libraryStatus,
                value: copy.degraded,
                tone: StatusTone.bad,
              ),
            ),
            const Divider(height: 20),
            _InfoRow(
              title: _pathLabel(copy),
              subtitle: status.rootPath,
              trailing: StatusPill(
                label: 'NAS',
                value: copy.unavailable,
                tone: StatusTone.bad,
              ),
            ),
            if (status.errors.isNotEmpty) ...[
              const Divider(height: 20),
              Text(
                status.errors.join('\n'),
                style: TextStyle(color: colors.textMuted, height: 1.35),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              _localizedText(
                copy,
                'NAS mount is a later phase requirement. This page reports the backend error and does not show a fake empty list.',
                'NAS mount is a later phase requirement. This page reports the backend error and does not show a fake empty list.',
              ),
              style: TextStyle(
                color: colors.textDim,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioTab extends StatelessWidget {
  const _AudioTab({
    required this.commandState,
    required this.config,
    required this.controller,
    required this.copy,
    required this.onCommand,
    required this.runtimeMode,
  });

  final CommandState commandState;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final edgeRuntime = controller.state.runtime;
    final audioRaw = edgeRuntime.audioStatus;
    final audio = _map(audioRaw);
    final outputVolumeRaw = audio?['outputVolume'];
    final microphoneVolumeRaw = audio?['microphoneVolume'];
    final mixerRaw = audio?['mixer'];
    final routes = normalizeAudioRoutes(audioRaw);
    final mixer = normalizeAudioMixer(mixerRaw);
    final bluetoothAudioAddress = edgeRuntime.bluetoothAddress.isEmpty
        ? null
        : edgeRuntime.bluetoothAddress;
    final bluetoothStartDisabledReason = _edgeBluetoothStartDisabledReason(
      copy,
      runtime: edgeRuntime,
      busy: controller.state.bluetoothBusy,
      address: bluetoothAudioAddress,
    );
    final bluetoothStopDisabledReason = _edgeBluetoothStopDisabledReason(
      copy,
      runtime: edgeRuntime,
      busy: controller.state.bluetoothBusy,
    );
    final clearMixerDisabledReason = _mediaCommandDisabledReason(
      copy,
      ReachyCommandId.mediaAudioMixerClear,
      agentOnline: edgeRuntime.agentAvailable,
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
              value: _readAudioSummary(audioRaw, mixer, copy),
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
        if (controller.state.errorMessage != null &&
            controller.state.errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 12),
          StatusPill(
            icon: Icons.error_outline_rounded,
            label: copy.media.mediaOperationFailed,
            value: _mediaOperationErrorLabel(
              copy,
              controller.state.errorMessage!,
            ),
            tone: StatusTone.bad,
            expanded: true,
          ),
        ],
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
                agentOnline: edgeRuntime.agentAvailable,
                copy: copy,
                runtimeMode: runtimeMode,
              ),
              const SizedBox(height: 10),
              _BluetoothAudioCommandStatus(
                copy: copy,
                running: edgeRuntime.bluetoothRunning,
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
                    icon: controller.state.bluetoothBusy
                        ? Icons.hourglass_top_rounded
                        : Icons.settings_input_antenna_outlined,
                    label: copy.media.startBluetoothAudio,
                    onPressed: bluetoothStartDisabledReason == null
                        ? () => unawaited(
                            controller.startBluetoothAudio(
                              config,
                              bluetoothAudioAddress!,
                            ),
                          )
                        : null,
                  ),
                  ActionButton(
                    icon: controller.state.bluetoothBusy
                        ? Icons.hourglass_top_rounded
                        : Icons.stop_circle_outlined,
                    label: copy.media.stopBluetoothAudio,
                    onPressed: bluetoothStopDisabledReason == null
                        ? () => unawaited(controller.stopBluetoothAudio(config))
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
                    tone: mixer.audiblePathReady
                        ? StatusTone.good
                        : mixer.bluetoothWaitingForAudio
                        ? StatusTone.info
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
    if (!controller.state.runtime.agentAvailable) return false;
    if (commandState.isBusy(commandId.value)) return false;
    if (commandState.busy) return false;
    if (runtimeMode == RuntimeMode.deepStandby &&
        commandId != ReachyCommandId.mediaAudioMixerClear) {
      return false;
    }
    return true;
  }
}

class _BluetoothTab extends StatelessWidget {
  const _BluetoothTab({
    required this.commandState,
    required this.config,
    required this.controller,
    required this.copy,
    required this.onCommand,
    required this.runtimeMode,
  });

  final CommandState commandState;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final CommandIntentHandler onCommand;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final edgeRuntime = controller.state.runtime;
    final status = normalizeBluetoothStatus(edgeRuntime.bluetoothController);
    final bluetoothAudioAddress = edgeRuntime.bluetoothAddress.isEmpty
        ? null
        : edgeRuntime.bluetoothAddress;
    final bluetoothStartDisabledReason = _edgeBluetoothStartDisabledReason(
      copy,
      runtime: edgeRuntime,
      busy: controller.state.bluetoothBusy,
      address: bluetoothAudioAddress,
    );
    final bluetoothStopDisabledReason = _edgeBluetoothStopDisabledReason(
      copy,
      runtime: edgeRuntime,
      busy: controller.state.bluetoothBusy,
    );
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
              value: _edgeBluetoothStateLabel(copy, edgeRuntime),
              detail: _edgeBluetoothMetricsLabel(copy, edgeRuntime),
              tone: _edgeBluetoothTone(edgeRuntime),
            ),
          ],
        ),
        if (controller.state.errorMessage != null &&
            controller.state.errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 12),
          StatusPill(
            icon: Icons.error_outline_rounded,
            label: copy.media.mediaOperationFailed,
            value: _mediaOperationErrorLabel(
              copy,
              controller.state.errorMessage!,
            ),
            tone: StatusTone.bad,
            expanded: true,
          ),
        ],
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
              StatusPill(
                icon: edgeRuntime.available
                    ? Icons.check_circle_outline_rounded
                    : Icons.error_outline_rounded,
                label: 'Edge',
                value: edgeRuntime.available
                    ? _edgeBluetoothStateLabel(copy, edgeRuntime)
                    : copy.media.edgeServiceOffline,
                tone: edgeRuntime.available
                    ? _edgeBluetoothTone(edgeRuntime)
                    : StatusTone.bad,
              ),
              const SizedBox(height: 10),
              _BluetoothAudioCommandStatus(
                copy: copy,
                running: edgeRuntime.bluetoothRunning,
                startDisabledReason: bluetoothStartDisabledReason,
                stopDisabledReason: bluetoothStopDisabledReason,
                clearDisabledReason: null,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ActionButton(
                    icon: controller.state.bluetoothBusy
                        ? Icons.hourglass_top_rounded
                        : Icons.play_arrow_rounded,
                    label: copy.media.startBluetoothAudio,
                    onPressed: bluetoothStartDisabledReason == null
                        ? () => unawaited(
                            controller.startBluetoothAudio(
                              config,
                              bluetoothAudioAddress!,
                            ),
                          )
                        : null,
                  ),
                  ActionButton(
                    icon: controller.state.bluetoothBusy
                        ? Icons.hourglass_top_rounded
                        : Icons.stop_circle_outlined,
                    label: copy.media.stopBluetoothAudio,
                    onPressed: bluetoothStopDisabledReason == null
                        ? () => unawaited(controller.stopBluetoothAudio(config))
                        : null,
                  ),
                ],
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
              value: edgeRuntime.bluetoothController,
            ),
          ],
        ),
      ],
    );
  }

  bool _canRunBluetoothCommand(ReachyCommandId commandId) {
    if (!controller.state.runtime.agentAvailable) return false;
    if (commandState.isBusy(commandId.value)) return false;
    if (commandState.busy) return false;
    if (runtimeMode == RuntimeMode.deepStandby &&
        commandId != ReachyCommandId.bluetoothPairingStop) {
      return false;
    }
    return true;
  }

  bool _canRunDeviceCommand(BluetoothDeviceAction action) {
    if (!controller.state.runtime.agentAvailable) return false;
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
    required this.running,
    required this.startDisabledReason,
    required this.stopDisabledReason,
    required this.clearDisabledReason,
  });

  final AppCopy copy;
  final bool running;
  final String? startDisabledReason;
  final String? stopDisabledReason;
  final String? clearDisabledReason;

  @override
  Widget build(BuildContext context) {
    final blocked = [
      if (!running && startDisabledReason != null)
        '${copy.media.startBluetoothAudio}: $startDisabledReason',
      if (running && stopDisabledReason != null)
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
            ? (children.length < 4 ? children.length : 4)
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

List<EventLogEntry> _recentMediaEvents(List<EventLogEntry> entries) {
  return entries
      .where((entry) {
        final tags = entry.tags.map((tag) => tag.toLowerCase()).toSet();
        final message = entry.message.toLowerCase();
        if (!tags.contains('media')) return false;
        if (message.contains('websocket fallback') ||
            message.contains('/ws/v2/live')) {
          return false;
        }
        return tags.any(
              const {
                'edge',
                'livekit',
                'recording',
                'capture',
                'bluetooth',
              }.contains,
            ) ||
            message.contains('screenshot') ||
            message.contains('recording');
      })
      .take(4)
      .toList(growable: false);
}

StatusTone _eventTone(EventLogLevel level) {
  return switch (level) {
    EventLogLevel.info => StatusTone.info,
    EventLogLevel.warn => StatusTone.warn,
    EventLogLevel.error => StatusTone.bad,
  };
}

IconData _eventIcon(EventLogEntry event) {
  final text = event.message.toLowerCase();
  if (text.contains('capture')) return Icons.photo_camera_outlined;
  if (text.contains('record')) return Icons.fiber_manual_record_outlined;
  if (text.contains('quality')) return Icons.query_stats_outlined;
  if (text.contains('webrtc')) return Icons.play_circle_outline_rounded;
  return Icons.monitor_heart_outlined;
}

class _PushToTalkButton extends StatefulWidget {
  const _PushToTalkButton({
    required this.enabled,
    required this.active,
    required this.label,
    required this.onStart,
    required this.onStop,
  });

  final bool enabled;
  final bool active;
  final String label;
  final Future<void> Function() onStart;
  final Future<void> Function() onStop;

  @override
  State<_PushToTalkButton> createState() => _PushToTalkButtonState();
}

class _PushToTalkButtonState extends State<_PushToTalkButton> {
  final FocusNode _focusNode = FocusNode();
  bool _pointerHeld = false;

  @override
  void didUpdateWidget(covariant _PushToTalkButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pointerHeld) _release();
  }

  @override
  void dispose() {
    if (_pointerHeld || widget.active) unawaited(widget.onStop());
    _focusNode.dispose();
    super.dispose();
  }

  void _press() {
    if (!widget.enabled || _pointerHeld) return;
    _pointerHeld = true;
    _focusNode.requestFocus();
    unawaited(widget.onStart());
    setState(() {});
  }

  void _release() {
    if (!_pointerHeld && !widget.active) return;
    _pointerHeld = false;
    unawaited(widget.onStop());
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      onFocusChange: (focused) {
        if (!focused) _release();
      },
      child: Listener(
        onPointerDown: (_) => _press(),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: FilledButton.icon(
          onPressed: widget.enabled ? () {} : null,
          icon: Icon(
            widget.active || _pointerHeld
                ? Icons.mic_rounded
                : Icons.mic_none_outlined,
            size: 18,
          ),
          label: Text(widget.label),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 42),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
        ),
      ),
    );
  }
}

String _formatEventTime(DateTime timestamp) {
  final hour = timestamp.hour.toString().padLeft(2, '0');
  final minute = timestamp.minute.toString().padLeft(2, '0');
  final second = timestamp.second.toString().padLeft(2, '0');
  return '$hour:$minute:$second';
}

// ignore: unused_element
String _cameraResolutionLabel(Object? value) {
  final payload = unwrapEnvelope(value);
  final record = _map(payload);
  final sources =
      _listFromAny(record?['sources']) ??
      _listFromAny(record?['cameras']) ??
      _listFromAny(payload);
  final first = sources == null || sources.isEmpty
      ? record
      : _map(sources.first);
  final width = _intFromAny(first?['width']);
  final height = _intFromAny(first?['height']);
  if (width == null || height == null) return '--';
  return '$width x $height';
}

String _liveKitStatsLabel(LiveKitSessionState liveKit) {
  if (liveKit.status == LiveKitSessionStatus.live) {
    return liveKit.remoteParticipants <= 0
        ? 'LiveKit video'
        : 'LiveKit video / peers ${liveKit.remoteParticipants}';
  }
  if (liveKit.running) return 'LiveKit wait';
  return 'LiveKit idle';
}

Map<String, Object?>? _map(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

bool _boolValue(Object? value) {
  if (value is bool) return value;
  if (value is num) return value > 0;
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    return const {
      'true',
      'yes',
      'ok',
      'ready',
      'running',
      'active',
      'on',
    }.contains(normalized);
  }
  return false;
}

List<Object?>? _listFromAny(Object? value) {
  if (value is List) return List<Object?>.from(value);
  return null;
}

int? _intFromAny(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value);
  return null;
}

String _tabLabel(AppCopy copy, MediaTab tab) {
  return switch (tab) {
    MediaTab.camera => copy.media.camera,
    MediaTab.audio => copy.media.audio,
    MediaTab.bluetooth => copy.media.bluetooth,
  };
}

String _liveKitLabel(AppCopy copy, LiveKitSessionStatus status) {
  return switch (status) {
    LiveKitSessionStatus.idle => copy.pollingPaused,
    LiveKitSessionStatus.connecting => copy.media.webRtcConnecting,
    LiveKitSessionStatus.connected => copy.media.webRtcSession,
    LiveKitSessionStatus.live => copy.status.live,
    LiveKitSessionStatus.closed => copy.media.webRtcClosed,
    LiveKitSessionStatus.error => copy.unavailable,
  };
}

String _edgeVideoStateLabel(AppCopy copy, EdgeMediaRuntimeState runtime) {
  if (!runtime.available) return copy.media.edgeServiceOffline;
  if (runtime.videoState == 'live' && runtime.audioMode == 'bluetooth') {
    return _localizedText(
      copy,
      '视频运行中 · 实时音频因蓝牙暂停',
      'Video live · real-time audio paused for Bluetooth',
    );
  }
  return switch (runtime.videoState) {
    'disabled' => copy.media.captureDisabled,
    'starting' => copy.media.videoStarting,
    'live' => copy.media.videoLiveState,
    'faulted' => copy.media.videoFaulted,
    _ => copy.media.videoIdle,
  };
}

String _edgeBluetoothStateLabel(AppCopy copy, EdgeMediaRuntimeState runtime) {
  if (!runtime.available) return copy.media.edgeServiceOffline;
  return switch (runtime.bluetoothState) {
    'connected' => copy.media.connected,
    'bluetooth_switching' => copy.media.bluetoothWaitingAudio,
    'bluetooth' => copy.media.bluetoothPlaying,
    'video_restoring' => copy.media.videoStarting,
    'waiting_audio' => copy.media.bluetoothWaitingAudio,
    'playing' => copy.media.bluetoothPlaying,
    'degraded' => copy.media.bluetoothDegraded,
    'faulted' => copy.media.bluetoothFaulted,
    _ => copy.media.bluetoothDisconnected,
  };
}

String _edgeBluetoothMetricsLabel(AppCopy copy, EdgeMediaRuntimeState runtime) {
  if (!runtime.available) return copy.media.edgeServiceOffline;
  if (runtime.bluetoothVideoDecoderActive) {
    return copy.media.bluetoothDecoderUnexpected;
  }
  if (!runtime.bluetoothRunning) {
    final device = runtime.bluetoothDeviceName.isNotEmpty
        ? runtime.bluetoothDeviceName
        : runtime.bluetoothAddress;
    return device.isEmpty ? copy.media.bluetoothMetricsIdle : device;
  }
  return [
    'A2DP ${runtime.bluetoothTransportState}',
    'player ${runtime.bluetoothPlayerPid > 0 ? 'RUNNING' : 'stopped'}',
    'ALSA ${runtime.bluetoothAlsaSinkOpen ? 'OPEN' : 'CLOSED'}',
    if (runtime.bluetoothAlsaPcmDevice.isNotEmpty)
      runtime.bluetoothAlsaPcmDevice,
    if (runtime.bluetoothOutputPcm.isNotEmpty) runtime.bluetoothOutputPcm,
    if (runtime.bluetoothPcmRunning) '机器播放链路已建立',
    if (runtime.bluetoothAudioOpenError.isNotEmpty)
      'ALSA error ${runtime.bluetoothAudioOpenError}',
    if (runtime.bluetoothPlayerPid > 0) 'PID ${runtime.bluetoothPlayerPid}',
    'underrun ${runtime.bluetoothUnderrunCount}',
    'CPU ${runtime.bluetoothCpuPercent.toStringAsFixed(1)}%',
    'RSS ${_formatMediaBytes(runtime.bluetoothRssBytes)}',
  ].join(' / ');
}

StatusTone _edgeBluetoothTone(EdgeMediaRuntimeState runtime) {
  if (!runtime.available || runtime.bluetoothState == 'faulted') {
    return StatusTone.bad;
  }
  if (runtime.bluetoothRunning && !runtime.bluetoothPcmRunning) {
    return StatusTone.warn;
  }
  return switch (runtime.bluetoothState) {
    'playing' || 'bluetooth' => StatusTone.good,
    'waiting_audio' ||
    'connected' ||
    'bluetooth_switching' ||
    'video_restoring' => StatusTone.info,
    'degraded' => StatusTone.warn,
    _ => StatusTone.idle,
  };
}

String _mediaAbilityReason(AppCopy copy, String reasonCode) {
  return switch (reasonCode) {
    'edge_unavailable' ||
    'edge_service_unavailable' ||
    'daemon_offline' ||
    'livekit_offline' => copy.media.edgeServiceOffline,
    'capture_disabled' => copy.media.captureDisabled,
    'validated_video_required' => copy.media.validatedVideoRequired,
    'agent_unavailable' ||
    'bluetooth_not_running' ||
    'recording_not_running' => copy.media.commandUnavailable,
    'bluetooth_device_not_connected' => copy.media.bluetoothDeviceNotConnected,
    'bluetooth_already_running' => copy.media.bluetoothAlreadyRunning,
    'bluetooth_audio_official_path_unsupported' =>
      copy.media.bluetoothOfficialPathUnsupported,
    'bridge_not_configured' => copy.media.videoFaulted,
    _ => copy.media.validatedVideoRequired,
  };
}

String? _edgeBluetoothStartDisabledReason(
  AppCopy copy, {
  required EdgeMediaRuntimeState runtime,
  required bool busy,
  required String? address,
}) {
  if (busy) return copy.media.edgeOperationBusy;
  if (!runtime.available) return copy.media.edgeServiceOffline;
  if (address == null || address.isEmpty) {
    return copy.media.bluetoothDeviceNotConnected;
  }
  if (runtime.canStartBluetooth.allowed) return null;
  return _mediaAbilityReason(copy, runtime.canStartBluetooth.reasonCode);
}

String? _edgeBluetoothStopDisabledReason(
  AppCopy copy, {
  required EdgeMediaRuntimeState runtime,
  required bool busy,
}) {
  if (busy) return copy.media.edgeOperationBusy;
  if (!runtime.available) return copy.media.edgeServiceOffline;
  if (runtime.canStopBluetooth.allowed) return null;
  return _mediaAbilityReason(copy, runtime.canStopBluetooth.reasonCode);
}

StatusTone _liveKitTone(LiveKitSessionStatus status) {
  return switch (status) {
    LiveKitSessionStatus.live => StatusTone.good,
    LiveKitSessionStatus.connected ||
    LiveKitSessionStatus.connecting => StatusTone.info,
    LiveKitSessionStatus.error => StatusTone.warn,
    LiveKitSessionStatus.idle || LiveKitSessionStatus.closed => StatusTone.idle,
  };
}

String _readAudioSummary(
  Object? audioRaw,
  AudioMixerSummary mixer,
  AppCopy copy,
) {
  if (mixer.audiblePathReady) return copy.online;
  if (mixer.machineInputReady && !mixer.bluetoothRunning) {
    return _localizedText(copy, '手机 PCM 已就绪', 'Phone PCM ready');
  }
  if (mixer.bluetoothRecovering) {
    return _localizedText(copy, '蓝牙音频恢复中', 'Bluetooth audio recovering');
  }
  if (mixer.bluetoothWaitingForAudio) {
    return _localizedText(copy, '等待手机音频', 'Waiting for phone audio');
  }
  final payload = unwrapEnvelope(audioRaw);
  if (payload is Map) {
    final playback = payload['playback'];
    final audiblePathReady = _boolValue(_map(payload)?['audiblePathReady']);
    if (playback is Map &&
        playback['streamActive'] == true &&
        audiblePathReady) {
      return copy.online;
    }
    if (playback is Map && playback['streamActive'] == true) {
      return _localizedText(
        copy,
        '手机在播，未接入扬声器',
        'Phone streaming, speaker not attached',
      );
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
  if (mixer.machineInputReady && !mixer.bluetoothRunning) {
    return _localizedText(
      copy,
      '手机 A2DP PCM 已就绪，WebRTC 桥尚未启动',
      'Phone A2DP PCM ready; WebRTC bridge is not running',
    );
  }
  if (mixer.bluetoothRecovering) {
    final reason = mixer.lastRecoveryReason.isEmpty
        ? 'recovering'
        : mixer.lastRecoveryReason;
    return _localizedText(copy, '蓝牙音频恢复中: $reason', 'Recovering: $reason');
  }
  if (mixer.bluetoothWaitingForAudio) {
    return _localizedText(copy, '等待手机播放音频', 'Waiting for phone audio');
  }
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
  if (mixer.bluetoothWaitingForAudio) {
    return _localizedText(copy, '等待手机播放音频', 'Waiting for phone audio');
  }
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
    if (mixer.lastBufferAgeMs != null) 'age ${mixer.lastBufferAgeMs}ms',
    if (mixer.recoveryCount > 0) 'recovery ${mixer.recoveryCount}',
    'sources ${mixer.activeSources}',
    if (mixer.pttActive) 'PTT',
    if (mixer.overloaded) 'overloaded',
  ].join(' / ');
}

StatusTone _mixerStatsTone(AudioMixerSummary mixer) {
  if (mixer.bluetoothRecovering) return StatusTone.warn;
  if (mixer.bluetoothWaitingForAudio) {
    return mixer.stutterRisk ? StatusTone.warn : StatusTone.info;
  }
  if (mixer.errors.isNotEmpty || mixer.stutterLevel == 'bad') {
    return StatusTone.bad;
  }
  if (mixer.stutterRisk || mixer.overloaded) {
    return StatusTone.warn;
  }
  return StatusTone.info;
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

String _formatDurationMs(int value) {
  final seconds = (value / 1000).round();
  final minutes = seconds ~/ 60;
  final remaining = seconds % 60;
  if (minutes <= 0) return '${remaining}s';
  return '${minutes}m ${remaining.toString().padLeft(2, '0')}s';
}

String _formatMediaBytes(int value) {
  if (value <= 0) return '--';
  const units = ['B', 'KB', 'MB', 'GB'];
  var size = value.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit += 1;
  }
  return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}

String _localizedText(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}
