import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../features/control/command_controller.dart';
import '../../features/control/control_panels.dart';
import '../../features/overview/overview_controller.dart';
import '../../services/commands/reachy_command_models.dart';
import '../../services/endpoints/agent_catalog.dart';
import '../../services/http/url_builder.dart';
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
    required this.events,
    required this.onCommand,
    required this.overviewState,
    required this.runtimeMode,
  });

  final bool agentOnline;
  final CommandState commandState;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final List<EventLogEntry> events;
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
            onChanged: (tab) {
              controller.setTab(tab, copy.media);
              if (tab == MediaTab.library) {
                unawaited(controller.refresh(config));
              }
            },
          ),
        ),
        const SizedBox(height: 14),
        switch (state.tab) {
          MediaTab.camera => _CameraTab(
            agentOnline: agentOnline,
            config: config,
            controller: controller,
            copy: copy,
            events: events,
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
    required this.agentOnline,
    required this.config,
    required this.controller,
    required this.copy,
    required this.events,
    required this.snapshot,
    required this.state,
  });

  final bool agentOnline;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final List<EventLogEntry> events;
  final MonitoringSnapshot? snapshot;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final media = normalizeMediaSnapshot(
      mediaSnapshotValue(snapshot, 'daemon.media'),
    );
    final mediaRuntime = normalizeMediaRuntime(
      mediaSnapshotValue(snapshot, 'daemon.media_runtime') ?? media.raw,
    );
    final cameraRuntime = mediaRuntime.camera;
    final cameraPayload = mediaSnapshotValue(snapshot, 'daemon.camera');
    final sources = normalizeCameraSources(cameraPayload);
    final primarySource = sources.isEmpty ? null : sources.first;
    final cameraDiagnostic = primarySource == null
        ? _cameraCatalogDiagnostic(cameraPayload)
        : primarySource.diagnosticCode;
    final sourceReady = primarySource?.ready == true;
    final livePreviewAvailable = !_cameraHardUnavailable(
      media,
      primarySource,
      cameraDiagnostic,
    );
    final cameraStatusReady =
        primarySource != null && sourceReady && livePreviewAvailable;
    final libraryStatus = normalizeMediaLibraryStatus(state.libraryStatus);
    final mediaRootWritable =
        state.libraryStatus == null || libraryStatus.ready;
    final captureAvailable = livePreviewAvailable && mediaRootWritable;
    final webRtc = state.webRtc;
    final recordingBlockedReason = _recordingBlockedReason(
      copy: copy,
      agentOnline: agentOnline,
      livePreviewAvailable: livePreviewAvailable,
      mediaRootWritable: mediaRootWritable,
      webRtc: webRtc,
    );
    final recordingAvailable = recordingBlockedReason == null;
    final mixer = normalizeAudioMixer(
      mediaSnapshotValue(snapshot, 'daemon.audio_mixer') ??
          mediaSnapshotValue(snapshot, 'audio.routes'),
    );
    final quality = normalizeStreamQuality(state.streamQuality);
    final recording = normalizeRecordingStatus(state.recordingStatus);
    final sourceName = primarySource?.name ?? 'Daemon WebRTC';
    final resolution = quality.width != null && quality.height != null
        ? '${quality.width} x ${quality.height}'
        : _cameraResolutionLabel(mediaSnapshotValue(snapshot, 'daemon.camera'));
    return Column(
      children: [
        _MetricGrid(
          children: [
            MetricCard(
              icon: Icons.dns_outlined,
              label: copy.media.daemonMediaStatus,
              value: _daemonCameraRuntimeLabel(copy, media, cameraRuntime),
              detail: cameraRuntime.known ? cameraRuntime.detail : media.detail,
              tone: cameraRuntime.running
                  ? StatusTone.good
                  : media.available
                  ? StatusTone.idle
                  : StatusTone.warn,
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
              icon: Icons.photo_camera_outlined,
              label: copy.media.cameraSources,
              value: '${sources.length}',
              detail: sourceReady
                  ? sourceName
                  : '$sourceName / $cameraDiagnostic',
              tone: sources.isEmpty
                  ? StatusTone.idle
                  : sourceReady
                  ? StatusTone.good
                  : StatusTone.warn,
            ),
            MetricCard(
              icon: Icons.fit_screen_outlined,
              label: _localizedText(copy, '当前分辨率', 'Current resolution'),
              value: resolution,
              detail: quality.fps == null ? '--' : '${quality.fps} FPS',
              tone: resolution == '--' ? StatusTone.idle : StatusTone.info,
            ),
          ],
        ),
        if (state.errorMessage != null && state.errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 12),
          StatusPill(
            icon: Icons.error_outline_rounded,
            label: _localizedText(copy, '媒体操作失败', 'Media operation failed'),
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
              agentOnline: agentOnline,
              captureAvailable: captureAvailable,
              cameraDiagnostic: cameraDiagnostic,
              config: config,
              controller: controller,
              copy: copy,
              livePreviewAvailable: livePreviewAvailable,
              quality: quality,
              recording: recording,
              recordingAvailable: recordingAvailable,
              recordingBlockedReason: recordingBlockedReason,
              state: state,
            );
            final controls = _CameraControlDashboard(
              agentOnline: agentOnline,
              captureAvailable: captureAvailable,
              cameraDiagnostic: cameraDiagnostic,
              config: config,
              controller: controller,
              copy: copy,
              livePreviewAvailable: livePreviewAvailable,
              mixer: mixer,
              quality: quality,
              recording: recording,
              recordingAvailable: recordingAvailable,
              recordingBlockedReason: recordingBlockedReason,
              sourceReady: cameraStatusReady,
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
            label: _localizedText(copy, '最近录制', 'Last recording'),
            value:
                '${_formatDurationMs(recording.durationMs)} · ${_formatMediaBytes(recording.sizeBytes)} · ${recording.videoCodec}/${recording.audioCodec}',
            tone: recording.hasAudio ? StatusTone.good : StatusTone.warn,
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
    required this.agentOnline,
    required this.captureAvailable,
    required this.cameraDiagnostic,
    required this.config,
    required this.controller,
    required this.copy,
    required this.livePreviewAvailable,
    required this.quality,
    required this.recording,
    required this.recordingAvailable,
    required this.recordingBlockedReason,
    required this.state,
  });

  final bool agentOnline;
  final bool captureAvailable;
  final String cameraDiagnostic;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final bool livePreviewAvailable;
  final MediaStreamQualitySummary quality;
  final MediaRecordingSummary recording;
  final bool recordingAvailable;
  final String? recordingBlockedReason;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final webRtc = state.webRtc;
    final liveVideo =
        webRtc.status == DaemonWebRtcSessionStatus.live &&
        webRtc.surface?.rendererVisibleFrame == true;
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
                    webRtc.surface?.buildView(placeholder: placeholder) ??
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
              if (webRtc.running && !liveVideo)
                Center(
                  child: _VideoWaitingOverlay(
                    title: 'WAIT',
                    detail: webRtc.detail.isEmpty
                        ? 'WebRTC connected; waiting for video frames'
                        : webRtc.detail,
                  ),
                ),
              if (!webRtc.running && !livePreviewAvailable)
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
                      : !livePreviewAvailable && !webRtc.running
                      ? 'ERROR'
                      : webRtc.running
                      ? 'WAIT'
                      : copy.status.ready,
                  tone: liveVideo
                      ? StatusTone.good
                      : !livePreviewAvailable && !webRtc.running
                      ? StatusTone.bad
                      : webRtc.running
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
                      label: quality.fps == null
                          ? '-- FPS'
                          : '${quality.fps} FPS',
                      tone: quality.fps == null
                          ? StatusTone.idle
                          : StatusTone.info,
                    ),
                    _OverlayBadge(
                      label: quality.codec == '--' ? 'H.264' : quality.codec,
                      tone: StatusTone.info,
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
                          !agentOnline || state.capturing || !captureAvailable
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
                          ? _localizedText(copy, '停止录制', 'Stop recording')
                          : recordingBlockedReason ??
                                _localizedText(copy, '开始录制', 'Start recording'),
                      onPressed:
                          !agentOnline ||
                              state.recordingBusy ||
                              (!recording.running && !recordingAvailable)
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
                    _OverlayIconButton(
                      icon: quality.available
                          ? Icons.signal_cellular_alt_outlined
                          : Icons.signal_cellular_connected_no_internet_4_bar,
                      tooltip: _localizedText(
                        copy,
                        '刷新质量指标',
                        'Refresh quality',
                      ),
                      onPressed: state.qualityRefreshing
                          ? null
                          : () => unawaited(
                              controller.refreshStreamQuality(config),
                            ),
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
    required this.agentOnline,
    required this.captureAvailable,
    required this.cameraDiagnostic,
    required this.config,
    required this.controller,
    required this.copy,
    required this.livePreviewAvailable,
    required this.mixer,
    required this.quality,
    required this.recording,
    required this.recordingAvailable,
    required this.recordingBlockedReason,
    required this.sourceReady,
    required this.sourceName,
    required this.state,
  });

  final bool agentOnline;
  final bool captureAvailable;
  final String cameraDiagnostic;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final bool livePreviewAvailable;
  final AudioMixerSummary mixer;
  final MediaStreamQualitySummary quality;
  final MediaRecordingSummary recording;
  final bool recordingAvailable;
  final String? recordingBlockedReason;
  final bool sourceReady;
  final String sourceName;
  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final webRtc = state.webRtc;
    final bluetoothPriority = _cameraBluetoothInterlockActive();
    return AppPanel(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 620;
          final controls = _CameraActionsColumn(
            config: config,
            controller: controller,
            copy: copy,
            agentOnline: agentOnline,
            captureAvailable: captureAvailable,
            livePreviewAvailable: livePreviewAvailable,
            recording: recording,
            recordingAvailable: recordingAvailable,
            recordingBlockedReason: recordingBlockedReason,
            state: state,
            webRtc: webRtc,
          );
          final status = _StatusOverview(
            cameraDetail: cameraDiagnostic,
            cameraReady: sourceReady,
            copy: copy,
            mixer: mixer,
            quality: quality,
            qualityLoaded: state.streamQuality != null,
            webRtc: webRtc,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionTitle(
                icon: Icons.photo_camera_outlined,
                title: _localizedText(copy, '摄像头控制', 'Camera control'),
                subtitle: copy.media.manualTraffic,
              ),
              const SizedBox(height: 16),
              _ReadOnlySourceSelector(
                label: _localizedText(copy, '流媒体源', 'Stream source'),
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
              LayoutBuilder(
                builder: (context, metricConstraints) {
                  final metricWide = metricConstraints.maxWidth >= 520;
                  final cards = [
                    _QualityMiniCard(
                      icon: Icons.speed_outlined,
                      label: _localizedText(copy, '码率', 'Bitrate'),
                      value: quality.bitrateKbps == null
                          ? copy.unavailable
                          : '${(quality.bitrateKbps! / 1000).toStringAsFixed(1)} Mbps',
                      detail: quality.available
                          ? copy.status.ready
                          : quality.detail,
                      tone: quality.available
                          ? StatusTone.good
                          : StatusTone.bad,
                    ),
                    _QualityMiniCard(
                      icon: Icons.signal_cellular_alt_outlined,
                      label: _localizedText(copy, '质量', 'Quality'),
                      value: quality.qualityLabel == '--'
                          ? copy.unavailable
                          : quality.qualityLabel,
                      detail: quality.available ? copy.online : quality.detail,
                      tone: quality.available
                          ? StatusTone.good
                          : StatusTone.bad,
                    ),
                  ];
                  if (!metricWide) {
                    return Column(
                      children: [
                        for (final card in cards) ...[
                          card,
                          const SizedBox(height: 10),
                        ],
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: cards[0]),
                      const SizedBox(width: 12),
                      Expanded(child: cards[1]),
                    ],
                  );
                },
              ),
              if (bluetoothPriority) ...[
                const SizedBox(height: 12),
                StatusPill(
                  icon: Icons.settings_input_antenna_outlined,
                  label: 'WebRTC',
                  value: _localizedText(
                    copy,
                    '蓝牙音乐优先，停止蓝牙音频后再启动实时画面',
                    'Bluetooth music has priority; stop Bluetooth audio before live video',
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
    required this.agentOnline,
    required this.captureAvailable,
    required this.config,
    required this.controller,
    required this.copy,
    required this.livePreviewAvailable,
    required this.recording,
    required this.recordingAvailable,
    required this.recordingBlockedReason,
    required this.state,
    required this.webRtc,
  });

  final bool agentOnline;
  final bool captureAvailable;
  final AppConfig config;
  final MediaController controller;
  final AppCopy copy;
  final bool livePreviewAvailable;
  final MediaRecordingSummary recording;
  final bool recordingAvailable;
  final String? recordingBlockedReason;
  final MediaState state;
  final DaemonWebRtcSessionState webRtc;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ActionButton(
              icon: webRtc.running
                  ? Icons.play_circle_fill_rounded
                  : Icons.play_circle_outline_rounded,
              label: copy.media.startCameraLive,
              onPressed:
                  !agentOnline ||
                      webRtc.running ||
                      !webRtc.capabilities.available ||
                      !livePreviewAvailable
                  ? null
                  : () => unawaited(
                      controller.startDaemonWebRtc(config, copy.media),
                    ),
            ),
            ActionButton(
              icon: Icons.stop_circle_outlined,
              label: copy.media.stopCameraLive,
              onPressed:
                  !agentOnline ||
                      webRtc.status == DaemonWebRtcSessionStatus.idle
                  ? null
                  : () => unawaited(controller.stopDaemonWebRtc(copy.media)),
            ),
            ActionButton(
              icon: state.capturing
                  ? Icons.hourglass_top_rounded
                  : Icons.photo_camera_outlined,
              label: copy.media.captureStill,
              onPressed: !agentOnline || state.capturing || !captureAvailable
                  ? null
                  : () =>
                        unawaited(controller.captureStill(config, copy.media)),
            ),
            ActionButton(
              icon: state.recordingBusy
                  ? Icons.hourglass_top_rounded
                  : recording.running
                  ? Icons.stop_circle_outlined
                  : Icons.fiber_manual_record_outlined,
              label: recording.running
                  ? _localizedText(copy, 'Stop recording', 'Stop recording')
                  : _localizedText(copy, 'Start recording', 'Start recording'),
              onPressed:
                  !agentOnline ||
                      state.recordingBusy ||
                      (!recording.running && !recordingAvailable)
                  ? null
                  : () => unawaited(
                      recording.running
                          ? controller.stopRecording(config, copy.media)
                          : controller.startRecording(config, copy.media),
                    ),
            ),
            ActionButton(
              icon: state.qualityRefreshing
                  ? Icons.hourglass_top_rounded
                  : Icons.query_stats_outlined,
              label: _localizedText(copy, 'Refresh quality', 'Refresh quality'),
              onPressed: !agentOnline || state.qualityRefreshing
                  ? null
                  : () => unawaited(controller.refreshStreamQuality(config)),
            ),
          ],
        ),
        if (!recording.running && recordingBlockedReason != null) ...[
          const SizedBox(height: 10),
          StatusPill(
            icon: Icons.info_outline_rounded,
            label: _localizedText(copy, '录像', 'Recording'),
            value: recordingBlockedReason!,
            tone: StatusTone.warn,
            expanded: true,
          ),
        ],
      ],
    );
  }
}

String _daemonCameraRuntimeLabel(
  AppCopy copy,
  DaemonMediaStatus media,
  MediaRuntimeGateSummary cameraRuntime,
) {
  if (cameraRuntime.running) {
    return _localizedText(copy, '采集中', 'Capturing');
  }
  if (media.available) {
    return _localizedText(copy, '待机', 'Stopped');
  }
  return media.state;
}

String? _recordingBlockedReason({
  required AppCopy copy,
  required bool agentOnline,
  required bool livePreviewAvailable,
  required bool mediaRootWritable,
  required DaemonWebRtcSessionState webRtc,
}) {
  if (!agentOnline) {
    return _localizedText(copy, 'Agent 离线', 'Agent offline');
  }
  if (!mediaRootWritable) {
    return _localizedText(
      copy,
      '媒体存储不可写，无法录像',
      'Media storage is not writable',
    );
  }
  if (!livePreviewAvailable) {
    return _localizedText(copy, '摄像头不可用，无法录像', 'Camera is unavailable');
  }
  final visibleLive =
      webRtc.status == DaemonWebRtcSessionStatus.live &&
      webRtc.surface?.rendererVisibleFrame == true;
  if (!visibleLive) {
    return _localizedText(
      copy,
      '先启动实时画面并等待画面出现，再开始录像',
      'Start live video and wait for a visible frame before recording',
    );
  }
  return null;
}

String _mediaOperationErrorLabel(AppCopy copy, String error) {
  if (error.toLowerCase().contains('media_recording_empty_file')) {
    return _localizedText(
      copy,
      'media_recording_empty_file: 录像文件为空，本次录制没有有效视频帧',
      'media_recording_empty_file: Recording file is empty; no valid video frames were captured',
    );
  }
  return error;
}

bool _cameraHardUnavailable(
  DaemonMediaStatus media,
  CameraSourceSummary? source,
  String diagnostic,
) {
  if (media.released == true) return true;
  if (!media.available && media.state.toLowerCase() == 'unavailable') {
    return true;
  }
  final status = source?.status.toLowerCase().trim();
  if (status == 'unavailable' || status == 'offline') return true;
  final code = diagnostic.toLowerCase().trim();
  return const {
    'daemon_media_released',
    'daemon_media_unavailable',
  }.contains(code);
}

String _cameraCatalogDiagnostic(Object? value) {
  final payload = unwrapEnvelope(value);
  final record = _map(payload);
  final raw = _map(record?['raw']);
  final errorType = raw?['errorType']?.toString();
  if (errorType != null && errorType.isNotEmpty) return errorType;
  final error = raw?['error']?.toString();
  if (error != null && error.isNotEmpty) return error;
  final detail = record?['detail']?.toString();
  if (detail != null && detail.isNotEmpty) return detail;
  return 'daemon_camera_unavailable';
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
    required this.cameraDetail,
    required this.cameraReady,
    required this.copy,
    required this.mixer,
    required this.quality,
    required this.qualityLoaded,
    required this.webRtc,
  });

  final bool cameraReady;
  final String cameraDetail;
  final AppCopy copy;
  final AudioMixerSummary mixer;
  final MediaStreamQualitySummary quality;
  final bool qualityLoaded;
  final DaemonWebRtcSessionState webRtc;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final liveVideo =
        webRtc.status == DaemonWebRtcSessionStatus.live &&
        webRtc.surface?.rendererVisibleFrame == true;
    final qualityLabel = quality.available
        ? _localizedText(
            copy,
            'Quality metrics complete',
            'Quality metrics complete',
          )
        : !qualityLoaded
        ? _localizedText(
            copy,
            'Quality metrics not loaded',
            'Quality metrics not loaded',
          )
        : _localizedText(
            copy,
            'Quality metrics unavailable',
            'Quality metrics unavailable',
          );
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
              _localizedText(copy, 'Status overview', 'Status overview'),
              style: TextStyle(color: colors.text, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            _StatusCheckRow(
              label: _localizedText(
                copy,
                'Camera available',
                'Camera available',
              ),
              ok: cameraReady,
              detail: cameraReady ? null : cameraDetail,
            ),
            _StatusCheckRow(
              label: _localizedText(copy, '实时画面可见', 'Live video visible'),
              ok: liveVideo,
              warnWhenFalse: webRtc.running,
              detail: liveVideo
                  ? null
                  : webRtc.running
                  ? webRtc.detail
                  : _localizedText(copy, '实时画面已停止', 'Live video stopped'),
            ),
            _StatusCheckRow(
              label: _localizedText(
                copy,
                'Audio sync reported',
                'Audio sync reported',
              ),
              ok: mixer.available,
            ),
            _StatusCheckRow(
              label: qualityLabel,
              ok: quality.available,
              warnWhenFalse: true,
            ),
          ],
        ),
      ),
    );
  }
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

class _QualityMiniCard extends StatelessWidget {
  const _QualityMiniCard({
    required this.detail,
    required this.icon,
    required this.label,
    required this.tone,
    required this.value,
  });

  final String detail;
  final IconData icon;
  final String label;
  final StatusTone tone;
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
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(icon, color: tone.color(colors), size: 24),
            const SizedBox(width: 12),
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
                  const SizedBox(height: 5),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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
            title: _localizedText(copy, 'Recent events', 'Recent events'),
            subtitle: _localizedText(
              copy,
              'Media control and backend errors',
              'Media control and backend errors',
            ),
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
    final bluetoothPriority = _cameraBluetoothInterlockActive();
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

// ignore: unused_element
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
        : AgentEndpoints.mediaLibraryThumbnail(item.id);
    final thumbnailUrl = agentHttpUri(config, thumbnailPath).toString();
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
    final webRtc = controller.state.webRtc;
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
      webRtcRunning: webRtc.running,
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
                  : mixer.audiblePathReady
                  ? StatusTone.good
                  : mixer.bluetoothWaitingForAudio
                  ? StatusTone.info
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
        return tags.contains('media') ||
            message.contains('media') ||
            message.contains('webrtc') ||
            message.contains('capture') ||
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

String _formatEventTime(DateTime timestamp) {
  final hour = timestamp.hour.toString().padLeft(2, '0');
  final minute = timestamp.minute.toString().padLeft(2, '0');
  final second = timestamp.second.toString().padLeft(2, '0');
  return '$hour:$minute:$second';
}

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

bool _cameraBluetoothInterlockActive() {
  return false;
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

// ignore: unused_element
String _runtimeStatusLabel(AppCopy copy, WebRtcRuntimeStatus status) {
  return switch (status) {
    WebRtcRuntimeStatus.unknown => copy.unknown,
    WebRtcRuntimeStatus.checking => copy.probing,
    WebRtcRuntimeStatus.available => copy.status.ready,
    WebRtcRuntimeStatus.unavailable => copy.unavailable,
  };
}

// ignore: unused_element
StatusTone _runtimeTone(WebRtcRuntimeStatus status) {
  return switch (status) {
    WebRtcRuntimeStatus.available => StatusTone.good,
    WebRtcRuntimeStatus.unavailable => StatusTone.warn,
    WebRtcRuntimeStatus.checking => StatusTone.info,
    WebRtcRuntimeStatus.unknown => StatusTone.idle,
  };
}

String _readAudioSummary(
  Object? audioRaw,
  AudioMixerSummary mixer,
  AppCopy copy,
) {
  if (mixer.audiblePathReady) return copy.online;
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
  if (mixer.bluetoothRecovering) {
    final reason = mixer.lastRecoveryReason.isEmpty
        ? 'recovering'
        : mixer.lastRecoveryReason;
    return _localizedText(copy, '蓝牙音频恢复中: $reason', 'Recovering: $reason');
  }
  if (mixer.bluetoothWaitingForAudio) {
    return _localizedText(copy, '绛夊緟鎵嬫満鎾斁闊抽', 'Waiting for phone audio');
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
  required bool webRtcRunning,
}) {
  final base = _mediaCommandDisabledReason(
    copy,
    ReachyCommandId.mediaBluetoothAudioStart,
    agentOnline: agentOnline,
    commandState: commandState,
    runtimeMode: runtimeMode,
  );
  if (base != null) return base;
  if (webRtcRunning) {
    return _localizedText(copy, '实时画面占用音频焦点', 'Live video owns audio focus');
  }
  if (mixer.bluetoothRunning) {
    if (mixer.bluetoothWaitingForAudio) {
      return null;
    }
    if (mixer.stutterRisk ||
        !_mixerBluetoothSourceMatchesAddress(mixer, bluetoothAudioAddress)) {
      return null;
    }
    return _localizedText(copy, '蓝牙源已激活', 'Source already active');
  }
  if (mixer.bluetoothFailed) {
    if (_isRecoverableBluetoothStartFailure(mixer)) return null;
    final detail = mixer.errors.isEmpty ? '' : ': ${mixer.errors.first}';
    return _localizedText(
      copy,
      '蓝牙源失败，先清空混音器$detail',
      'Source failed; clear mixer first$detail',
    );
  }
  return null;
}

bool _isRecoverableBluetoothStartFailure(AudioMixerSummary mixer) {
  return mixer.errors.any((error) {
    final normalized = error.toLowerCase();
    return normalized.contains('bluetooth_audio_no_first_buffer') ||
        normalized.contains('no audio buffers received from bluealsa') ||
        normalized.contains('device has been disconnected') ||
        normalized.contains('gst-stream-error-quark');
  });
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
