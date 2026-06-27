import 'dart:async';

import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/logging/event_log.dart';
import '../features/control/command_controller.dart';
import '../features/diagnostics/diagnostics_controller.dart';
import '../features/monitoring/live_monitoring_controller.dart';
import '../features/overview/overview_controller.dart';
import '../services/commands/reachy_command_client.dart';
import '../services/commands/reachy_command_models.dart';
import '../services/http/reachy_http_client.dart';
import '../services/monitoring/snapshot_collector.dart';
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
    this.webSocketTransport,
    this.autoStartOverview = true,
    this.autoStartLive = true,
  });

  final ConfigRepository? configRepository;
  final ReachyCommandClient? commandClient;
  final SnapshotCollector? snapshotCollector;
  final AppWebSocketTransport? webSocketTransport;
  final bool autoStartOverview;
  final bool autoStartLive;

  @override
  State<ReachyMiniApp> createState() => _ReachyMiniAppState();
}

class _ReachyMiniAppState extends State<ReachyMiniApp> {
  late final ConfigRepository _configRepository;
  late final CommandController _commandController;
  late final DiagnosticsController _diagnosticsController;
  late final OverviewController _overviewController;
  late final LiveMonitoringController _liveController;
  ReachyHttpClient? _ownedHttpClient;
  ReachyHttpClient? _ownedCommandHttpClient;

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
    _overviewController = OverviewController(
      collector: collector,
      eventLog: _eventLog,
    )..addListener(_handleOverviewChanged);
    _commandController = CommandController(
      client: widget.commandClient ?? _createOwnedCommandClient(),
      eventLog: _eventLog,
      onCommandFinished: (_) => _overviewController.refresh(manual: true),
    )..addListener(_handleCommandChanged);
    _diagnosticsController = DiagnosticsController(eventLog: _eventLog)
      ..addListener(_handleDiagnosticsChanged);
    _liveController = LiveMonitoringController(
      transport: widget.webSocketTransport ?? const DartIoWebSocketTransport(),
      eventLog: _eventLog,
      onSnapshot: _overviewController.applyLiveSnapshot,
      onLiveModeChanged: _overviewController.setLiveMode,
    )..addListener(_handleLiveChanged);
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
    _ownedHttpClient?.close();
    _ownedCommandHttpClient?.close();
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
            initializing: _initializing,
            isDarkMode: _isDarkMode,
            language: _language,
            liveState: _liveController.state,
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

  void _handleRouteSelected(DesktopRouteId route) {
    setState(() => _activeRoute = route);
    _liveController.setActiveRoute(route);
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
            content: Text(
              _localizedText(
                '将向真实 Reachy Control Agent 发送 ${request.id}。',
                'This sends ${request.id} to the real Reachy Control Agent.',
              ),
            ),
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

    final result = await _commandController.execute(
      _config,
      request,
      allowWhileBusy: request.commandId == ReachyCommandId.stopAll,
    );
    if (!mounted || result == null) return;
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
}
