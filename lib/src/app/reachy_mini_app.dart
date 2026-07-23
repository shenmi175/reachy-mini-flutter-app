import 'dart:async';

import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/logging/event_log.dart';
import '../core/logging/machine_log_controller.dart';
import '../features/control/command_controller.dart';
import '../features/diagnostics/diagnostics_controller.dart';
import '../features/media/media_controller.dart';
import '../features/files/files_controller.dart';
import '../features/nas/nas_controller.dart';
import '../features/monitoring/live_monitoring_controller.dart';
import '../features/monitoring/trends_controller.dart';
import '../features/overview/overview_controller.dart';
import '../features/settings/settings_controller.dart';
import '../services/commands/reachy_command_client.dart';
import '../services/commands/reachy_command_models.dart';
import '../services/endpoints/endpoint_spec.dart';
import '../services/http/reachy_http_client.dart';
import '../services/livekit/flutter_livekit_runtime.dart';
import '../services/livekit/reachy_livekit_runtime.dart';
import '../services/metrics/metrics_repository.dart';
import '../services/monitoring/monitoring_snapshot.dart';
import '../services/monitoring/snapshot_collector.dart';
import '../services/operations/agent_operation_coordinator.dart';
import '../services/runtime/edge_runtime_controller.dart';
import '../services/runtime/connection_attempt_controller.dart';
import '../services/runtime/edge_service_recovery.dart';
import '../services/storage/config_repository.dart';
import '../services/storage/shared_preferences_config_repository.dart';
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
    this.liveKitRuntime,
    this.webSocketTransport,
    this.metricsRepository,
    this.edgeRuntimeController,
    this.connectionAttemptController,
    this.autoStartOverview = true,
    this.autoStartLive = true,
    this.autoStartMachineLogs = true,
  });

  final ConfigRepository? configRepository;
  final ReachyCommandClient? commandClient;
  final SnapshotCollector? snapshotCollector;
  final ReachyLiveKitRuntime? liveKitRuntime;
  final AppWebSocketTransport? webSocketTransport;
  final MetricsRepository? metricsRepository;
  final EdgeRuntimeController? edgeRuntimeController;
  final ConnectionAttemptController? connectionAttemptController;
  final bool autoStartOverview;
  final bool autoStartLive;
  final bool autoStartMachineLogs;

  @override
  State<ReachyMiniApp> createState() => _ReachyMiniAppState();
}

class _ReachyMiniAppState extends State<ReachyMiniApp>
    with WidgetsBindingObserver {
  late final ConfigRepository _configRepository;
  late final CommandController _commandController;
  late final DiagnosticsController _diagnosticsController;
  late final MediaController _mediaController;
  late final FilesController _filesController;
  late final NasController _nasController;
  late final TrendsController _trendsController;
  late final OverviewController _overviewController;
  late final LiveMonitoringController _liveController;
  late final MachineLogController _machineLogController;
  late final AgentOperationCoordinator _operationCoordinator;
  late final EdgeRuntimeController _edgeRuntimeController;
  late final ConnectionAttemptController _connectionAttemptController;
  late final SettingsController _settingsController;
  ReachyHttpClient? _ownedHttpClient;
  ReachyHttpClient? _ownedCommandHttpClient;
  ReachyHttpClient? _ownedMediaHttpClient;
  ReachyHttpClient? _ownedFilesHttpClient;
  ReachyHttpClient? _ownedNasHttpClient;
  ReachyHttpClient? _ownedMetricsHttpClient;
  ReachyHttpClient? _ownedMachineLogHttpClient;
  ReachyHttpClient? _ownedOperationHttpClient;
  ReachyHttpClient? _ownedSettingsHttpClient;

  DesktopRouteId _activeRoute = DesktopRouteId.overview;
  bool _sidebarCollapsed = false;
  bool _isDarkMode = true;
  AppLanguage _language = AppLanguage.zh;
  AppConfig _config = AppConfig.defaults();
  final EventLogController _eventLog = EventLogController();
  bool _initializing = true;
  bool _advancingConnection = false;
  bool _manualRetryInFlight = false;
  String? _lastSelectedHardwareId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _configRepository =
        widget.configRepository ?? SharedPreferencesConfigRepository();
    _connectionAttemptController =
        widget.connectionAttemptController ?? ConnectionAttemptController();
    _connectionAttemptController.addListener(_handleConnectionAttemptChanged);
    final collector = widget.snapshotCollector ?? _createOwnedCollector();
    final webSocketTransport =
        widget.webSocketTransport ?? const DartIoWebSocketTransport();
    final commandClient = widget.commandClient ?? _createOwnedCommandClient();
    _operationCoordinator = AgentOperationCoordinator(
      httpClient: _createOwnedOperationHttpClient(),
      eventLog: _eventLog,
    );
    _edgeRuntimeController =
        widget.edgeRuntimeController ?? EdgeRuntimeController();
    _edgeRuntimeController.addListener(_handleEdgeRuntimeChanged);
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
      eventLog: _eventLog,
      liveKitRuntime: widget.liveKitRuntime ?? const FlutterLiveKitRuntime(),
      operationCoordinator: _operationCoordinator,
    )..addListener(_handleMediaChanged);
    _ownedFilesHttpClient = _newHttpClient();
    _filesController = FilesController(
      httpClient: _ownedFilesHttpClient!,
      eventLog: _eventLog,
    )..addListener(_handleFilesChanged);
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
      connectionAllowed: () =>
          _connectionAttemptController.state.status ==
          ConnectionAttemptStatus.succeeded,
      onReconnectTimedOut: () => unawaited(_lockMediaReconnectTimeout()),
    )..addListener(_handleLiveChanged);
    _machineLogController = MachineLogController(
      httpClient: _createOwnedMachineLogHttpClient(),
    )..addListener(_handleMachineLogChanged);
    _ownedSettingsHttpClient = _newHttpClient();
    _settingsController = SettingsController(
      httpClient: _ownedSettingsHttpClient!,
      eventLog: _eventLog,
    )..addListener(_handleSettingsChanged);
    unawaited(_initialize());
  }

  SnapshotCollector _createOwnedCollector() {
    _ownedHttpClient = _newHttpClient();
    return HttpSnapshotCollector(_ownedHttpClient!);
  }

  ReachyCommandClient _createOwnedCommandClient() {
    _ownedCommandHttpClient = _newHttpClient();
    return HttpReachyCommandClient(_ownedCommandHttpClient!);
  }

  ReachyHttpClient _createOwnedMediaHttpClient() {
    _ownedMediaHttpClient = _newHttpClient();
    return _ownedMediaHttpClient!;
  }

  ReachyHttpClient _createOwnedNasHttpClient() {
    _ownedNasHttpClient = _newHttpClient();
    return _ownedNasHttpClient!;
  }

  MetricsRepository _createOwnedMetricsRepository() {
    _ownedMetricsHttpClient = _newHttpClient();
    return HttpMetricsRepository(_ownedMetricsHttpClient!);
  }

  ReachyHttpClient _createOwnedMachineLogHttpClient() {
    _ownedMachineLogHttpClient = _newHttpClient();
    return _ownedMachineLogHttpClient!;
  }

  ReachyHttpClient _createOwnedOperationHttpClient() {
    _ownedOperationHttpClient = _newHttpClient();
    return _ownedOperationHttpClient!;
  }

  ReachyHttpClient _newHttpClient() =>
      ReachyHttpClient(requestAllowed: _connectionRequestAllowed);

  bool _connectionRequestAllowed(EndpointSpec endpoint) {
    final required = switch (endpoint.source) {
      EndpointSource.agent => ConnectionStageId.agent,
      EndpointSource.daemon => ConnectionStageId.daemon,
      EndpointSource.edge =>
        endpoint.id.contains('robot')
            ? ConnectionStageId.robotDiscovery
            : endpoint.id.contains('media') ||
                  endpoint.id.contains('livekit') ||
                  endpoint.id.contains('audio') ||
                  endpoint.id.contains('bluetooth')
            ? ConnectionStageId.daemon
            : ConnectionStageId.edge,
    };
    final attempt = _connectionAttemptController.state;
    if (attempt.status == ConnectionAttemptStatus.succeeded) return true;
    if (attempt.manualRetryRequired) return false;
    if (!attempt.active) return false;
    ConnectionStageId? active;
    for (final stage in attempt.stages) {
      if (stage.status == ConnectionStageStatus.active) {
        active = stage.id;
        break;
      }
    }
    return active != null && required.index <= active.index;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    _filesController
      ..removeListener(_handleFilesChanged)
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
    _settingsController
      ..removeListener(_handleSettingsChanged)
      ..dispose();
    _operationCoordinator.dispose();
    _edgeRuntimeController
      ..removeListener(_handleEdgeRuntimeChanged)
      ..dispose();
    _connectionAttemptController
      ..removeListener(_handleConnectionAttemptChanged)
      ..dispose();
    _ownedHttpClient?.close();
    _ownedCommandHttpClient?.close();
    _ownedMediaHttpClient?.close();
    _ownedFilesHttpClient?.close();
    _ownedNasHttpClient?.close();
    _ownedMetricsHttpClient?.close();
    _ownedMachineLogHttpClient?.close();
    _ownedOperationHttpClient?.close();
    _ownedSettingsHttpClient?.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(_mediaController.stopPushToTalk(_config));
    }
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
            connectionAttempt: _connectionAttemptController.state,
            edgeRuntimeState: _edgeRuntimeController.state,
            edgeRecoverySupported: _edgeRuntimeController.recoverySupported,
            eventLog: _eventLog.entries,
            machineLog: _machineLogController.entries,
            initializing: _initializing,
            isDarkMode: _isDarkMode,
            language: _language,
            liveState: _liveController.state,
            mediaController: _mediaController,
            filesController: _filesController,
            nasController: _nasController,
            settingsController: _settingsController,
            trendsController: _trendsController,
            onCommand: _handleCommand,
            overviewState: _overviewController.state,
            sidebarCollapsed: _sidebarCollapsed,
            onLanguageToggle: () => setState(() => _language = _language.next),
            onStartEdgeService: () => unawaited(
              _connectionAttemptController.state.manualRetryRequired
                  ? _handleRetryConnection(context, copy)
                  : _handleStartEdgeService(context, copy),
            ),
            onRestartEdgeService: () =>
                unawaited(_handleRestartEdgeService(context, copy)),
            onRepairStartupPolicy: () =>
                unawaited(_handleRepairStartupPolicy(context, copy)),
            onRetryConnection: () =>
                unawaited(_handleRetryConnection(context, copy)),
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
    await _connectionAttemptController.initialize();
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

    if (widget.autoStartOverview &&
        mounted &&
        _connectionAttemptController.state.status ==
            ConnectionAttemptStatus.succeeded) {
      _overviewController.start(_config);
    }
    _edgeRuntimeController.start(_config);
    // Edge's immutable status snapshot is the only connectivity authority.
    // Do not create a second Agent telemetry stream during app startup.
    if (widget.autoStartMachineLogs &&
        mounted &&
        _connectionAttemptController.state.status ==
            ConnectionAttemptStatus.succeeded) {
      _machineLogController.start(_config);
    }
    if (_activeRoute == DesktopRouteId.trends &&
        mounted &&
        _connectionAttemptController.state.status ==
            ConnectionAttemptStatus.succeeded) {
      _trendsController.start(_config);
    }
    if (_activeRoute == DesktopRouteId.nas &&
        mounted &&
        _connectionAttemptController.state.status ==
            ConnectionAttemptStatus.succeeded) {
      unawaited(_nasController.refresh(_config));
    }
  }

  void _handleRefresh(BuildContext context, AppCopy copy) {
    if (_connectionAttemptController.state.manualRetryRequired) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            copy.language == AppLanguage.zh
                ? '连接已超时锁定；刷新不会重连，请使用对应阶段的手动重试。'
                : 'Connection is timed out and locked. Use the stage retry action.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      unawaited(_edgeRuntimeController.refresh());
      return;
    }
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
    final snapshot = _overviewController.state.snapshot;
    if (snapshot != null &&
        snapshot.timestamp != _liveController.state.snapshot?.timestamp) {
      _liveController.applySnapshot(snapshot);
    }
    if (_connectionAttemptController.state.status ==
            ConnectionAttemptStatus.succeeded &&
        snapshot != null) {
      final agentOk = snapshot.result('agent.health')?.ok == true;
      final daemonOk = _daemonAvailable(snapshot);
      if (!agentOk) {
        unawaited(_beginOnlineRecovery(ConnectionStageId.agent));
      } else if (!daemonOk) {
        unawaited(_beginOnlineRecovery(ConnectionStageId.daemon));
      }
    }
    if (mounted) setState(() {});
  }

  void _handleEdgeRuntimeChanged() {
    unawaited(_synchronizeLocalConnectionStages());
    if (mounted) setState(() {});
  }

  void _handleConnectionAttemptChanged() {
    final attempt = _connectionAttemptController.state;
    if (attempt.manualRetryRequired) {
      _overviewController.lockAutomaticReconnect();
      _stopNetworkActivity();
    }
    if (mounted) setState(() {});
  }

  Future<void> _lockMediaReconnectTimeout() async {
    _eventLog.warn(
      'Live monitoring reconnect window expired; manual reconnect required',
      source: 'flutter',
      category: 'media',
      state: 'timed_out',
      tags: const ['live', 'manual-retry'],
      details: const {'code': 'live_stream_reconnect_timeout'},
    );
  }

  Future<void> _handleStartEdgeService(
    BuildContext context,
    AppCopy copy,
  ) async {
    // Every lifecycle entry point shares the same terminal-latch rule.  This
    // guard also covers a header/banner callback that was built just before a
    // persisted attempt finished restoring; a timeout action must never be
    // interpreted as a full backend stop merely because local services have
    // since become healthy.
    if (_connectionAttemptController.state.manualRetryRequired) {
      await _handleRetryConnection(context, copy);
      return;
    }
    final runtimeState = _edgeRuntimeController.state;
    final stopping =
        runtimeState.online ||
        (runtimeState.desiredOn && runtimeState.starting);
    var allowRecordingStop = false;
    if (stopping && _mediaController.state.runtime.recordingRunning) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            copy.language == AppLanguage.zh
                ? '结束录像并关闭电脑后端？'
                : 'Finalize recording and stop the backend?',
          ),
          content: Text(
            copy.language == AppLanguage.zh
                ? '当前录像会先完成 MP4 封装，然后依次停止实时媒体、Edge 和原生 LiveKit。'
                : 'The current MP4 will be finalized before live media, Edge, and native LiveKit stop.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(copy.language == AppLanguage.zh ? '取消' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(copy.language == AppLanguage.zh ? '确认关闭' : 'Stop'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      allowRecordingStop = true;
    }
    _eventLog.info(
      stopping
          ? 'Computer backend shutdown requested from Flutter'
          : 'Computer backend startup requested from Flutter',
      source: 'flutter',
      category: 'runtime',
      state: stopping ? 'stopping' : 'starting',
      tags: const ['backend', 'lifecycle'],
    );
    ConnectionStageId? localRetryStage;
    if (!stopping) {
      _overviewController.resetAutomaticReconnectLock();
      final failed = _connectionAttemptController.state.failedStage;
      if (_connectionAttemptController.state.manualRetryRequired &&
          (failed == ConnectionStageId.livekit ||
              failed == ConnectionStageId.edge)) {
        localRetryStage = _earliestActuallyInvalidStage(failed!);
        await _connectionAttemptController.retryFrom(localRetryStage);
      } else {
        await _connectionAttemptController.begin(
          hardwareId: _settingsController.robots.selectedHardwareId,
        );
      }
    }
    final result = stopping
        ? await _edgeRuntimeController.stopBackend(
            allowRecordingStop: allowRecordingStop,
          )
        : localRetryStage != null
        ? await _edgeRuntimeController.retryFromStage(localRetryStage.wireName)
        : await _edgeRuntimeController.startBackend();
    if (!mounted) return;
    final endedOnline = result.code == 'backend_online';
    if (result.ok) {
      _eventLog.info(
        endedOnline ? 'Computer backend started' : 'Computer backend stopped',
        source: 'flutter',
        category: 'runtime',
        state: endedOnline ? 'online' : 'offline',
        tags: const ['backend', 'lifecycle'],
        details: {'code': result.code},
      );
      if (endedOnline) {
        await _synchronizeLocalConnectionStages();
        await _advanceRobotConnection();
        if (_activeRoute == DesktopRouteId.media) {
          await _mediaController.refresh(_config);
        } else if (_activeRoute == DesktopRouteId.nas) {
          await _nasController.refresh(_config);
        } else if (_activeRoute == DesktopRouteId.trends) {
          await _trendsController.refresh();
        }
      }
      if (!endedOnline) {
        await _connectionAttemptController.setIdle();
        _stopNetworkActivity();
      }
    } else {
      final failedStage = _earliestIncompleteLocalStage();
      await _connectionAttemptController.failStage(
        failedStage,
        code: result.code,
        detail: result.detail ?? result.message,
        timedOut: result.code.contains('timeout'),
      );
      _eventLog.error(
        'Computer backend operation failed: ${result.code}',
        source: 'flutter',
        category: 'runtime',
        state: 'faulted',
        tags: const ['backend', 'lifecycle'],
        details: {
          'code': result.code,
          if (result.detail != null) 'detail': result.detail,
        },
      );
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.ok
              ? !endedOnline
                    ? copy.language == AppLanguage.zh
                          ? '电脑后端已关闭；Edge 和原生 LiveKit 均已停止。'
                          : 'Computer backend stopped; Edge and native LiveKit are both stopped.'
                    : copy.language == AppLanguage.zh
                    ? '电脑后端已开启。'
                    : 'Computer backend is online.'
              : '${copy.language == AppLanguage.zh ? '电脑后端操作失败' : 'Backend operation failed'}: ${result.message}',
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _handleRetryConnection(
    BuildContext context,
    AppCopy copy,
  ) async {
    if (_manualRetryInFlight) return;
    _manualRetryInFlight = true;
    try {
      await _performRetryConnection(context, copy);
    } finally {
      _manualRetryInFlight = false;
    }
  }

  Future<void> _performRetryConnection(
    BuildContext context,
    AppCopy copy,
  ) async {
    final attempt = _connectionAttemptController.state;
    final requested = attempt.failedStage ?? _earliestIncompleteStage();
    final stage = _earliestActuallyInvalidStage(requested);
    _overviewController.resetAutomaticReconnectLock();
    await _connectionAttemptController.retryFrom(stage);
    EdgeServiceStartResult? backendResult;
    if (stage == ConnectionStageId.livekit || stage == ConnectionStageId.edge) {
      backendResult = await _edgeRuntimeController.retryFromStage(
        stage.wireName,
      );
      if (!backendResult.ok) {
        await _connectionAttemptController.failStage(
          stage,
          code: backendResult.code,
          detail: backendResult.detail ?? backendResult.message,
          timedOut: backendResult.code.contains('timeout'),
        );
      } else {
        await _synchronizeLocalConnectionStages();
      }
    } else if (stage == ConnectionStageId.daemon) {
      final agentOk =
          _overviewController.state.latestProbeSnapshot
              ?.result('agent.health')
              ?.ok ==
          true;
      if (!agentOk) {
        await _connectionAttemptController.retryFrom(ConnectionStageId.agent);
      } else {
        final command = await _commandController.execute(
          _config,
          buildDaemonStartCommand(),
        );
        if (command == null || !command.ok) {
          await _connectionAttemptController.failStage(
            ConnectionStageId.daemon,
            code: 'daemon_remote_recovery_unavailable',
            detail:
                command?.error ??
                'Agent command channel cannot start the daemon.',
          );
        }
      }
    }
    if (backendResult == null || backendResult.ok) {
      await _advanceRobotConnection();
    }
    if (!context.mounted) return;
    final now = _connectionAttemptController.state;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          now.status == ConnectionAttemptStatus.succeeded
              ? (copy.language == AppLanguage.zh
                    ? '控制链路已恢复。'
                    : 'Control connection restored.')
              : '${now.errorCode ?? 'connection_retry_incomplete'}: ${now.detail ?? ''}',
        ),
      ),
    );
  }

  Future<void> _synchronizeLocalConnectionStages() async {
    final attempt = _connectionAttemptController.state;
    if (!attempt.active) {
      if (attempt.status == ConnectionAttemptStatus.succeeded &&
          _edgeRuntimeController.state.desiredOn &&
          !_edgeRuntimeController.state.online) {
        final stage = _localStageReady(ConnectionStageId.livekit)
            ? ConnectionStageId.edge
            : ConnectionStageId.livekit;
        await _beginOnlineRecovery(stage);
      }
      return;
    }
    if (_localStageReady(ConnectionStageId.livekit) &&
        attempt.stage(ConnectionStageId.livekit).status !=
            ConnectionStageStatus.succeeded) {
      await _connectionAttemptController.succeedStage(
        ConnectionStageId.livekit,
        evidence: _component('livekitRuntime'),
      );
      await _connectionAttemptController.startStage(ConnectionStageId.edge);
    }
    if (_localStageReady(ConnectionStageId.edge) &&
        _connectionAttemptController.state
                .stage(ConnectionStageId.edge)
                .status !=
            ConnectionStageStatus.succeeded) {
      await _connectionAttemptController.succeedStage(
        ConnectionStageId.edge,
        evidence: _component('edgeRuntime'),
      );
      await _connectionAttemptController.startStage(
        ConnectionStageId.robotDiscovery,
      );
      unawaited(_advanceRobotConnection());
      return;
    }
    final runtime = _edgeRuntimeController.state;
    if (attempt.active &&
        !_manualRetryInFlight &&
        attempt.status != ConnectionAttemptStatus.recovering &&
        !runtime.busy &&
        runtime.desiredOn &&
        (runtime.status == EdgeRuntimeStatus.faulted ||
            runtime.status == EdgeRuntimeStatus.partial)) {
      final stage = _earliestIncompleteLocalStage();
      await _connectionAttemptController.failStage(
        stage,
        code: runtime.code ?? 'backend_topology_inconsistent',
        detail: runtime.message,
        timedOut: (runtime.code ?? '').contains('timeout'),
      );
    }
  }

  Future<void> _advanceRobotConnection() async {
    if (_advancingConnection ||
        !_connectionAttemptController.state.active ||
        !_localStageReady(ConnectionStageId.edge)) {
      return;
    }
    _advancingConnection = true;
    try {
      var attempt = _connectionAttemptController.state;
      final discovery = attempt.stage(ConnectionStageId.robotDiscovery);
      if (discovery.status != ConnectionStageStatus.succeeded) {
        if (discovery.status != ConnectionStageStatus.active) {
          await _connectionAttemptController.startStage(
            ConnectionStageId.robotDiscovery,
          );
        }
        final discovered = await _settingsController.discoverRobots(
          _config,
          force: true,
        );
        if (!_connectionAttemptController.state.active) return;
        final robots = _settingsController.robots;
        if (robots.state == 'selection_required') {
          await _connectionAttemptController.failStage(
            ConnectionStageId.robotDiscovery,
            code: 'robot_selection_required',
            detail: 'Multiple robots were found. Select a hardware ID.',
            blocked: true,
          );
          return;
        }
        if (!discovered ||
            robots.state != 'ready' ||
            robots.selectedHardwareId == null) {
          await _connectionAttemptController.failStage(
            ConnectionStageId.robotDiscovery,
            code: robots.state == 'selected_robot_unavailable'
                ? 'selected_robot_unavailable'
                : 'robot_discovery_failed',
            detail: robots.error ?? robots.state,
          );
          return;
        }
        _lastSelectedHardwareId = robots.selectedHardwareId;
        DiscoveredRobot? selectedRobot;
        for (final candidate in robots.candidates) {
          if (candidate.selected) {
            selectedRobot = candidate;
            break;
          }
        }
        await _connectionAttemptController.succeedStage(
          ConnectionStageId.robotDiscovery,
          evidence: {
            'hardwareId': robots.selectedHardwareId,
            'localIpv4': robots.localIpv4,
            'robotIpv4': selectedRobot?.ipv4,
            'networkFingerprint': [
              robots.selectedHardwareId,
              selectedRobot?.ipv4,
              robots.localIpv4,
            ].whereType<String>().join('|'),
          },
        );
        await _connectionAttemptController.startStage(ConnectionStageId.agent);
      }

      while (_connectionAttemptController.state.active) {
        attempt = _connectionAttemptController.state;
        final agent = attempt.stage(ConnectionStageId.agent);
        final daemon = attempt.stage(ConnectionStageId.daemon);
        if (agent.status == ConnectionStageStatus.active) {
          await _overviewController.refresh(manual: true);
          final snapshot = _overviewController.state.latestProbeSnapshot;
          if (snapshot?.result('agent.health')?.ok == true) {
            await _connectionAttemptController.succeedStage(
              ConnectionStageId.agent,
              evidence: {
                'status': snapshot!.result('agent.health')!.status,
                'latencyMs': snapshot.result('agent.health')!.latencyMs,
              },
            );
            await _connectionAttemptController.startStage(
              ConnectionStageId.daemon,
            );
            continue;
          }
        } else if (daemon.status == ConnectionStageStatus.active) {
          await _overviewController.refresh(manual: true);
          final snapshot = _overviewController.state.latestProbeSnapshot;
          if (snapshot != null && _daemonAvailable(snapshot)) {
            await _connectionAttemptController.succeedStage(
              ConnectionStageId.daemon,
              evidence: {
                'status': snapshot.result('daemon.status')?.status,
                'latencyMs': snapshot.result('daemon.status')?.latencyMs,
              },
            );
            _startNetworkActivity();
            return;
          }
        } else {
          return;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    } finally {
      _advancingConnection = false;
    }
  }

  Future<void> _beginOnlineRecovery(ConnectionStageId stage) async {
    final attempt = _connectionAttemptController.state;
    if (attempt.status != ConnectionAttemptStatus.succeeded) return;
    await _connectionAttemptController.beginRecovery(stage);
    if (stage == ConnectionStageId.livekit || stage == ConnectionStageId.edge) {
      await _synchronizeLocalConnectionStages();
    } else {
      unawaited(_advanceRobotConnection());
    }
  }

  bool _localStageReady(ConnectionStageId stage) {
    if (stage == ConnectionStageId.livekit) {
      final service = _component('livekitService');
      final runtime = _component('livekitRuntime');
      return service['state'] == 'running' && runtime['ready'] == true;
    }
    if (stage == ConnectionStageId.edge) {
      final service = _component('edgeService');
      final runtime = _component('edgeRuntime');
      return service['state'] == 'running' && runtime['ready'] == true;
    }
    return false;
  }

  Map<String, Object?> _component(String key) {
    final value = _edgeRuntimeController.state.components[key];
    return value is Map ? Map<String, Object?>.from(value) : const {};
  }

  ConnectionStageId _earliestIncompleteLocalStage() =>
      _localStageReady(ConnectionStageId.livekit)
      ? ConnectionStageId.edge
      : ConnectionStageId.livekit;

  ConnectionStageId _earliestIncompleteStage() {
    for (final stage in _connectionAttemptController.state.stages) {
      if (stage.status != ConnectionStageStatus.succeeded) return stage.id;
    }
    return ConnectionStageId.livekit;
  }

  ConnectionStageId _earliestActuallyInvalidStage(ConnectionStageId requested) {
    if (!_localStageReady(ConnectionStageId.livekit)) {
      return ConnectionStageId.livekit;
    }
    if (!_localStageReady(ConnectionStageId.edge)) {
      return ConnectionStageId.edge;
    }
    if (requested.index >= ConnectionStageId.agent.index &&
        _overviewController.state.latestProbeSnapshot
                ?.result('agent.health')
                ?.ok !=
            true) {
      return ConnectionStageId.agent;
    }
    return requested.index < ConnectionStageId.robotDiscovery.index
        ? ConnectionStageId.robotDiscovery
        : requested;
  }

  bool _daemonAvailable(MonitoringSnapshot snapshot) {
    final status = snapshot.result('daemon.status');
    if (status?.ok != true) return false;
    final data = status?.data;
    if (data is Map) {
      final record = Map<Object?, Object?>.from(data);
      if (record['daemonReachable'] == false ||
          record['daemon_reachable'] == false ||
          record['running'] == false) {
        return false;
      }
    }
    return true;
  }

  void _startNetworkActivity() {
    if (!_connectionAttemptController.state.terminal ||
        _connectionAttemptController.state.status !=
            ConnectionAttemptStatus.succeeded) {
      return;
    }
    if (widget.autoStartOverview) _overviewController.start(_config);
    if (widget.autoStartMachineLogs) _machineLogController.start(_config);
    if (_activeRoute == DesktopRouteId.trends) {
      _trendsController.start(_config);
    }
  }

  void _stopNetworkActivity() {
    _overviewController.stop();
    _liveController.stop();
    _machineLogController.stop();
    _trendsController.stop();
    _mediaController.stopRuntimePolling();
    unawaited(
      _mediaController.stopLiveKitPreview(
        _config,
        copyForLanguage(_language).media,
      ),
    );
  }

  Future<void> _handleRestartEdgeService(
    BuildContext context,
    AppCopy copy,
  ) async {
    var allowRecordingStop = false;
    if (_mediaController.state.runtime.recordingRunning) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            copy.language == AppLanguage.zh
                ? '完成录像并重启电脑后端？'
                : 'Finalize recording and restart the backend?',
          ),
          content: Text(
            copy.language == AppLanguage.zh
                ? '当前录像会先完成封装，然后才会重启 Edge 和原生 LiveKit。'
                : 'The recording will be finalized before Edge and native LiveKit restart.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(copy.language == AppLanguage.zh ? '取消' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(copy.language == AppLanguage.zh ? '确认重启' : 'Restart'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      allowRecordingStop = true;
    }
    final result = await _edgeRuntimeController.restartBackend(
      allowRecordingStop: allowRecordingStop,
    );
    if (!mounted || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.ok ? result.message : '${result.code}: ${result.message}',
        ),
      ),
    );
  }

  Future<void> _handleRepairStartupPolicy(
    BuildContext context,
    AppCopy copy,
  ) async {
    final result = await _edgeRuntimeController.repairStartupPolicy();
    if (!mounted || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.ok
              ? (copy.language == AppLanguage.zh
                    ? '已恢复永久手动启动策略。'
                    : 'Permanent manual startup policy restored.')
              : '${result.code}: ${result.message}',
        ),
      ),
    );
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

  void _handleFilesChanged() {
    if (mounted) setState(() {});
  }

  void _handleTrendsChanged() {
    if (mounted) setState(() {});
  }

  void _handleSettingsChanged() {
    final selected = _settingsController.robots.selectedHardwareId;
    if (selected != null &&
        _lastSelectedHardwareId != null &&
        selected != _lastSelectedHardwareId) {
      _lastSelectedHardwareId = selected;
      unawaited(_connectionAttemptController.setIdle());
    } else if (selected != null) {
      _lastSelectedHardwareId = selected;
    }
    if (mounted) setState(() {});
  }

  void _handleRouteSelected(DesktopRouteId route) {
    setState(() => _activeRoute = route);
    final connectionsAllowed =
        _connectionAttemptController.state.status ==
        ConnectionAttemptStatus.succeeded;
    if (connectionsAllowed &&
        (route == DesktopRouteId.overview ||
            route == DesktopRouteId.settings)) {
      _overviewController.start(_config);
    } else {
      _overviewController.stop();
    }
    _liveController.stop();
    _machineLogController.stop();
    if (connectionsAllowed && route == DesktopRouteId.trends) {
      _trendsController.start(_config);
    } else {
      _trendsController.stop();
    }
    if (connectionsAllowed) {
      _mediaController.handleRouteChanged(
        route,
        copyForLanguage(_language).media,
        config: _config,
      );
    }
    if (connectionsAllowed && route == DesktopRouteId.files) {
      unawaited(_filesController.refresh(_config));
    }
    if (connectionsAllowed && route == DesktopRouteId.nas) {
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
    if (request.commandId == ReachyCommandId.motorsSelfTest) {
      return _localizedText(
        '机器人将通电并进行约 6–10 秒的小幅运动：身体左右转动、头部左右/上下摆动、两根天线依次转动。请清空机器人周围空间并保持可立即断电。正常结束会恢复原姿态和原电机模式。',
        'The robot will power its motors and make gentle movements for about 6–10 seconds: body yaw, head yaw/pitch, then each antenna. Clear the surrounding space and stay ready to cut power. Normal completion restores the original pose and motor mode.',
      );
    }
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
