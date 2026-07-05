import 'dart:async';

import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/logging/event_log.dart';
import '../core/logging/machine_log_controller.dart';
import '../features/control/command_controller.dart';
import '../features/diagnostics/diagnostics_controller.dart';
import '../features/media/media_controller.dart';
import '../features/nas/nas_controller.dart';
import '../features/monitoring/live_monitoring_controller.dart';
import '../features/monitoring/trends_controller.dart';
import '../features/overview/overview_controller.dart';
import '../services/commands/reachy_command_client.dart';
import '../services/commands/reachy_command_models.dart';
import '../services/http/reachy_http_client.dart';
import '../services/metrics/metrics_repository.dart';
import '../services/monitoring/snapshot_collector.dart';
import '../services/operations/agent_operation_coordinator.dart';
import '../services/storage/config_repository.dart';
import '../services/storage/shared_preferences_config_repository.dart';
import '../services/webrtc/flutter_webrtc_runtime.dart';
import '../services/webrtc/reachy_webrtc_runtime.dart';
import '../services/websocket/app_websocket_transport.dart';
import '../shared/theme/console_theme.dart';
import 'app_copy.dart';
import 'app_shell.dart';
import 'route_registry.dart';

class ReachyMiniApp extends StatefulWidget {
  const ReachyMiniApp({
    super.key,
    this.configRepository,
    this.commandClient,
    this.snapshotCollector,
    this.webRtcRuntime,
    this.webSocketTransport,
    this.metricsRepository,
    this.autoStartOverview = true,
    this.autoStartLive = true,
    this.autoStartMachineLogs = true,
  });

  final ConfigRepository? configRepository;
  final ReachyCommandClient? commandClient;
  final SnapshotCollector? snapshotCollector;
  final ReachyWebRtcRuntime? webRtcRuntime;
  final AppWebSocketTransport? webSocketTransport;
  final MetricsRepository? metricsRepository;
  final bool autoStartOverview;
  final bool autoStartLive;
  final bool autoStartMachineLogs;

  @override
  State<ReachyMiniApp> createState() => _ReachyMiniAppState();
}

class _ReachyMiniAppState extends State<ReachyMiniApp> {
  late final ConfigRepository _configRepository;
  late final CommandController _commandController;
  late final DiagnosticsController _diagnosticsController;
  late final MediaController _mediaController;
  late final NasController _nasController;
  late final TrendsController _trendsController;
  late final OverviewController _overviewController;
  late final LiveMonitoringController _liveController;
  late final MachineLogController _machineLogController;
  late final AgentOperationCoordinator _operationCoordinator;
  ReachyHttpClient? _ownedHttpClient;
  ReachyHttpClient? _ownedCommandHttpClient;
  ReachyHttpClient? _ownedMediaHttpClient;
  ReachyHttpClient? _ownedNasHttpClient;
  ReachyHttpClient? _ownedMetricsHttpClient;
  ReachyHttpClient? _ownedMachineLogHttpClient;
  ReachyHttpClient? _ownedOperationHttpClient;

  DesktopRouteId _activeRoute = DesktopRouteId.overview;
  bool _sidebarCollapsed = false;
  bool _isDarkMode = true;
  AppLanguage _language = AppLanguage.zh;
  AppConfig _config = AppConfig.defaults();
  final EventLogController _eventLog = EventLogController();
  bool _initializing = true;

  @override
  void initState() {
    super.initState();
    _configRepository =
        widget.configRepository ?? SharedPreferencesConfigRepository();
    final collector = widget.snapshotCollector ?? _createOwnedCollector();
    final webSocketTransport =
        widget.webSocketTransport ?? const DartIoWebSocketTransport();
    final commandClient = widget.commandClient ?? _createOwnedCommandClient();
    _operationCoordinator = AgentOperationCoordinator(
      httpClient: _createOwnedOperationHttpClient(),
      eventLog: _eventLog,
    );
    _overviewController = OverviewController(
      collector: collector,
      eventLog: _eventLog,
    )..addListener(_handleOverviewChanged);
    _commandController = CommandController(
      client: commandClient,
      eventLog: _eventLog,
      onCommandFinished: (_) => _overviewController.refresh(manual: true),
    )..addListener(_handleCommandChanged);
    _diagnosticsController = DiagnosticsController(eventLog: _eventLog)
      ..addListener(_handleDiagnosticsChanged);
    _mediaController = MediaController(
      httpClient: _createOwnedMediaHttpClient(),
      commandClient: commandClient,
      eventLog: _eventLog,
      webRtcRuntime: widget.webRtcRuntime ?? const FlutterWebRtcRuntime(),
      webSocketTransport: webSocketTransport,
      operationCoordinator: _operationCoordinator,
    )..addListener(_handleMediaChanged);
    _nasController = NasController(
      httpClient: _createOwnedNasHttpClient(),
      eventLog: _eventLog,
      operationCoordinator: _operationCoordinator,
    )..addListener(_handleNasChanged);
    _trendsController = TrendsController(
      repository: widget.metricsRepository ?? _createOwnedMetricsRepository(),
      eventLog: _eventLog,
    )..addListener(_handleTrendsChanged);
    _liveController = LiveMonitoringController(
      transport: webSocketTransport,
      eventLog: _eventLog,
      onSnapshot: _overviewController.applyLiveSnapshot,
      onLiveModeChanged: _overviewController.setLiveMode,
    )..addListener(_handleLiveChanged);
    _machineLogController = MachineLogController(
      httpClient: _createOwnedMachineLogHttpClient(),
    )..addListener(_handleMachineLogChanged);
    unawaited(_initialize());
  }

  SnapshotCollector _createOwnedCollector() {
    _ownedHttpClient = ReachyHttpClient();
    return HttpSnapshotCollector(_ownedHttpClient!);
  }

  ReachyCommandClient _createOwnedCommandClient() {
    _ownedCommandHttpClient = ReachyHttpClient();
    return HttpReachyCommandClient(_ownedCommandHttpClient!);
  }

  ReachyHttpClient _createOwnedMediaHttpClient() {
    _ownedMediaHttpClient = ReachyHttpClient();
    return _ownedMediaHttpClient!;
  }

  ReachyHttpClient _createOwnedNasHttpClient() {
    _ownedNasHttpClient = ReachyHttpClient();
    return _ownedNasHttpClient!;
  }

  MetricsRepository _createOwnedMetricsRepository() {
    _ownedMetricsHttpClient = ReachyHttpClient();
    return HttpMetricsRepository(_ownedMetricsHttpClient!);
  }

  ReachyHttpClient _createOwnedMachineLogHttpClient() {
    _ownedMachineLogHttpClient = ReachyHttpClient();
    return _ownedMachineLogHttpClient!;
  }

  ReachyHttpClient _createOwnedOperationHttpClient() {
    _ownedOperationHttpClient = ReachyHttpClient();
    return _ownedOperationHttpClient!;
  }

  @override
  void dispose() {
    _liveController
      ..removeListener(_handleLiveChanged)
      ..dispose();
    _overviewController
      ..removeListener(_handleOverviewChanged)
      ..dispose();
    _commandController
      ..removeListener(_handleCommandChanged)
      ..dispose();
    _diagnosticsController
      ..removeListener(_handleDiagnosticsChanged)
      ..dispose();
    _mediaController
      ..removeListener(_handleMediaChanged)
      ..dispose();
    _nasController
      ..removeListener(_handleNasChanged)
      ..dispose();
    _trendsController
      ..removeListener(_handleTrendsChanged)
      ..dispose();
    _machineLogController
      ..removeListener(_handleMachineLogChanged)
      ..dispose();
    _operationCoordinator.dispose();
    _ownedHttpClient?.close();
    _ownedCommandHttpClient?.close();
    _ownedMediaHttpClient?.close();
    _ownedNasHttpClient?.close();
    _ownedMetricsHttpClient?.close();
    _ownedMachineLogHttpClient?.close();
    _ownedOperationHttpClient?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = copyForLanguage(_language);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Reachy Mini Control',
      theme: buildConsoleTheme(Brightness.light),
      darkTheme: buildConsoleTheme(Brightness.dark),
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: Builder(
        builder: (context) {
          return AppShell(
            activeRoute: _activeRoute,
            commandState: _commandController.state,
            config: _config,
            copy: copy,
            diagnosticsController: _diagnosticsController,
            eventLog: _eventLog.entries,
            machineLog: _machineLogController.entries,
            initializing: _initializing,
            isDarkMode: _isDarkMode,
            language: _language,
            liveState: _liveController.state,
            mediaController: _mediaController,
            nasController: _nasController,
            trendsController: _trendsController,
            onCommand: _handleCommand,
            overviewState: _overviewController.state,
            sidebarCollapsed: _sidebarCollapsed,
            onLanguageToggle: () => setState(() => _language = _language.next),
            onRefresh: () => _handleRefresh(context, copy),
            onRouteSelected: _handleRouteSelected,
            onSidebarCollapsedChanged: (value) =>
                setState(() => _sidebarCollapsed = value),
            onThemeToggle: () => setState(() => _isDarkMode = !_isDarkMode),
          );
        },
      ),
    );
  }

  Future<void> _initialize() async {
    try {
      final loadedConfig = await _configRepository.load();
      if (!mounted) return;
      setState(() {
        _config = loadedConfig;
        _initializing = false;
        _eventLog.info('配置已加载', tags: const ['config']);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _eventLog.warn('配置加载失败，已使用默认配置', tags: const ['config']);
      });
    }

    if (widget.autoStartOverview && mounted) {
      _overviewController.start(_config);
    }
    if (widget.autoStartLive && mounted) {
      _liveController.start(_config, _activeRoute);
    }
    if (widget.autoStartMachineLogs && mounted) {
      _machineLogController.start(_config);
    }
    if (_activeRoute == DesktopRouteId.trends && mounted) {
      _trendsController.start(_config);
    }
    if (_activeRoute == DesktopRouteId.nas && mounted) {
      unawaited(_nasController.refresh(_config));
    }
  }

  void _handleRefresh(BuildContext context, AppCopy copy) {
    if (_overviewController.state.pollInFlight) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(copy.probing),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(copy.refreshProbeMessage),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
    unawaited(_overviewController.refresh(manual: true));
    unawaited(_machineLogController.refresh());
    if (_activeRoute == DesktopRouteId.media) {
      unawaited(_mediaController.refresh(_config));
    }
    if (_activeRoute == DesktopRouteId.nas) {
      unawaited(_nasController.refresh(_config));
    }
    if (_activeRoute == DesktopRouteId.trends) {
      unawaited(_trendsController.refresh());
    }
  }

  void _handleOverviewChanged() {
    if (mounted) setState(() {});
  }

  void _handleLiveChanged() {
    if (mounted) setState(() {});
  }

  void _handleCommandChanged() {
    if (mounted) setState(() {});
  }

  void _handleDiagnosticsChanged() {
    if (mounted) setState(() {});
  }

  void _handleMachineLogChanged() {
    if (mounted) setState(() {});
  }

  void _handleMediaChanged() {
    if (mounted) setState(() {});
  }

  void _handleNasChanged() {
    if (mounted) setState(() {});
  }

  void _handleTrendsChanged() {
    if (mounted) setState(() {});
  }

  void _handleRouteSelected(DesktopRouteId route) {
    setState(() => _activeRoute = route);
    _liveController.setActiveRoute(route);
    if (route == DesktopRouteId.trends) {
      _trendsController.start(_config);
    } else {
      _trendsController.stop();
    }
    _mediaController.handleRouteChanged(
      route,
      copyForLanguage(_language).media,
    );
    if (route == DesktopRouteId.nas) {
      unawaited(_nasController.refresh(_config));
    }
  }

  Future<void> _handleCommand(
    BuildContext context,
    ReachyCommandRequest request, {
    required String label,
    required bool requiresConfirmation,
  }) async {
    if (requiresConfirmation) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(_localizedText('确认 $label', 'Confirm $label')),
            content: Text(_confirmationMessage(request, label)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(_localizedText('取消', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(_localizedText('发送', 'Send')),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted || !context.mounted) return;
    }

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_localizedText('$label 已发送', '$label sent')),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );

    final recoveryMode = _recoveryModeForCommand(request.commandId);
    if (recoveryMode != OverviewRecoveryMode.none) {
      _overviewController.beginServiceRecovery(recoveryMode);
    }

    final result = await _commandController.execute(
      _config,
      request,
      allowWhileBusy: request.commandId == ReachyCommandId.stopAll,
    );
    if (!mounted || result == null) return;
    if (!result.ok && recoveryMode != OverviewRecoveryMode.none) {
      if (_keepsRecoveryWindowAfterFailure(result)) {
        _overviewController.beginServiceRecovery(recoveryMode);
      } else {
        _overviewController.clearServiceRecovery();
      }
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.ok
              ? _localizedText('$label 已完成', '$label completed')
              : _localizedText(
                  '$label 失败：${result.error ?? '未知错误'}',
                  '$label failed: ${result.error ?? 'unknown error'}',
                ),
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _localizedText(String zh, String en) {
    return _language == AppLanguage.zh ? zh : en;
  }

  String _confirmationMessage(ReachyCommandRequest request, String label) {
    if (request.commandId == ReachyCommandId.deepStandby) {
      return _localizedText(
        '将向真实 Reachy Control Agent 发送 ${request.id}。深度待机会断开蓝牙、清空 mixer、释放 media、将输出音量置 0；恢复需要在总览安全面板点击“唤醒机器人”。',
        'This sends ${request.id} to the real Reachy Control Agent. Deep standby disconnects Bluetooth, clears the mixer, releases media, and sets output volume to 0; recover from the Overview Safety panel with Wake robot.',
      );
    }
    if (request.commandId == ReachyCommandId.daemonRestart) {
      return _localizedText(
        '将通过 Control Agent 重启 reachy-mini-daemon.service。重启期间 daemon 状态、媒体和电机读数会短暂不可用；此操作不会替代深度待机后的“唤醒机器人”。',
        'This restarts reachy-mini-daemon.service through Control Agent. Daemon, media, and motor readings will be briefly unavailable; this does not replace Wake robot after deep standby.',
      );
    }
    if (request.commandId == ReachyCommandId.agentRestart) {
      return _localizedText(
        '将通过 Control Agent 请求重启 reachy-control-agent.service。应用会短暂失去 Agent 连接，并等待健康轮询恢复。',
        'This asks Control Agent to restart reachy-control-agent.service. The app will briefly lose the Agent connection and wait for health polling to recover.',
      );
    }
    return _localizedText(
      '将向真实 Reachy Control Agent 发送 ${request.id}。',
      'This sends ${request.id} to the real Reachy Control Agent.',
    );
  }

  OverviewRecoveryMode _recoveryModeForCommand(ReachyCommandId commandId) {
    return switch (commandId) {
      ReachyCommandId.daemonRestart => OverviewRecoveryMode.daemonRestart,
      ReachyCommandId.agentRestart => OverviewRecoveryMode.agentRestart,
      _ => OverviewRecoveryMode.none,
    };
  }

  bool _keepsRecoveryWindowAfterFailure(ReachyCommandResult result) {
    final commandId = result.commandId;
    if (commandId != ReachyCommandId.daemonRestart.value &&
        commandId != ReachyCommandId.agentRestart.value) {
      return false;
    }
    final error = (result.error ?? '').toLowerCase();
    return error.contains('connection') ||
        error.contains('connect') ||
        error.contains('timeout') ||
        error.contains('timed out') ||
        error.contains('socket') ||
        error.contains('closed') ||
        error.contains('unreachable') ||
        error.contains('failed host lookup');
  }
}
