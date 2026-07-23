import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/logging/event_log.dart';
import '../core/result/api_result.dart';
import '../features/control/command_controller.dart';
import '../features/control/control_panels.dart';
import '../features/diagnostics/diagnostics_controller.dart';
import '../features/diagnostics/diagnostics_page.dart';
import '../features/files/files_controller.dart';
import '../features/files/files_page.dart';
import '../features/media/media_controller.dart';
import '../features/media/media_page.dart';
import '../features/nas/nas_controller.dart';
import '../features/nas/nas_page.dart';
import '../features/monitoring/live_monitoring_controller.dart';
import '../features/monitoring/motors_page.dart';
import '../features/monitoring/trends_controller.dart';
import '../features/monitoring/trends_page.dart';
import '../features/overview/overview_controller.dart';
import '../features/overview/overview_page.dart';
import '../features/placeholders/route_placeholder_page.dart';
import '../features/settings/settings_controller.dart';
import '../features/settings/settings_page.dart';
import '../services/monitoring/runtime_mode.dart';
import '../services/monitoring/monitoring_snapshot.dart';
import '../services/runtime/edge_runtime_controller.dart';
import '../services/runtime/connection_attempt_controller.dart';
import '../shared/theme/console_theme.dart';
import '../shared/widgets/widgets.dart';
import 'app_copy.dart';
import 'connection_summary.dart';
import 'route_registry.dart';

class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.activeRoute,
    required this.commandState,
    required this.config,
    required this.copy,
    required this.diagnosticsController,
    required this.connectionAttempt,
    required this.edgeRuntimeState,
    required this.edgeRecoverySupported,
    required this.eventLog,
    required this.initializing,
    required this.isDarkMode,
    required this.language,
    required this.liveState,
    required this.mediaController,
    required this.filesController,
    required this.nasController,
    required this.settingsController,
    required this.trendsController,
    required this.machineLog,
    required this.onCommand,
    required this.overviewState,
    required this.sidebarCollapsed,
    required this.onRouteSelected,
    required this.onSidebarCollapsedChanged,
    required this.onThemeToggle,
    required this.onLanguageToggle,
    required this.onRefresh,
    required this.onStartEdgeService,
    required this.onRestartEdgeService,
    required this.onRepairStartupPolicy,
    required this.onRetryConnection,
  });

  final DesktopRouteId activeRoute;
  final CommandState commandState;
  final AppConfig config;
  final AppCopy copy;
  final DiagnosticsController diagnosticsController;
  final ConnectionAttemptSnapshot connectionAttempt;
  final EdgeRuntimeState edgeRuntimeState;
  final bool edgeRecoverySupported;
  final List<EventLogEntry> eventLog;
  final bool initializing;
  final bool isDarkMode;
  final AppLanguage language;
  final LiveMonitoringState liveState;
  final MediaController mediaController;
  final FilesController filesController;
  final NasController nasController;
  final SettingsController settingsController;
  final TrendsController trendsController;
  final List<EventLogEntry> machineLog;
  final CommandIntentHandler onCommand;
  final OverviewState overviewState;
  final bool sidebarCollapsed;
  final ValueChanged<DesktopRouteId> onRouteSelected;
  final ValueChanged<bool> onSidebarCollapsedChanged;
  final VoidCallback onThemeToggle;
  final VoidCallback onLanguageToggle;
  final VoidCallback onRefresh;
  final VoidCallback onStartEdgeService;
  final VoidCallback onRestartEdgeService;
  final VoidCallback onRepairStartupPolicy;
  final VoidCallback onRetryConnection;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final activeDefinition = desktopRouteById(activeRoute);
    final runtimeMode = edgeRuntimeState.online
        ? inferRuntimeMode(overviewState.snapshot)
        : RuntimeMode.daemonUnreachable;
    final connectionSummary = buildConnectionSummary(
      overviewState: overviewState,
      liveState: liveState,
      runtimeMode: runtimeMode,
      initializing: initializing,
      backendReady: edgeRuntimeState.online,
      connectionAttempt: connectionAttempt,
    );

    return Scaffold(
      backgroundColor: colors.background,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.85, -0.9),
            radius: 1.25,
            colors: [
              colors.accent.withValues(alpha: isDarkMode ? 0.20 : 0.12),
              colors.background,
            ],
            stops: const [0, 1],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 920;
              if (compact) {
                return Column(
                  children: [
                    _MobileHeader(
                      activeRoute: activeRoute,
                      copy: copy,
                      initializing: initializing,
                      isDarkMode: isDarkMode,
                      language: language,
                      onLanguageToggle: onLanguageToggle,
                      onRefresh: onRefresh,
                      onRouteSelected: onRouteSelected,
                      onThemeToggle: onThemeToggle,
                      connectionSummary: connectionSummary,
                      connectionAttempt: connectionAttempt,
                      edgeRuntimeState: edgeRuntimeState,
                      edgeRecoverySupported: edgeRecoverySupported,
                      onStartEdgeService: onStartEdgeService,
                    ),
                    if (!edgeRuntimeState.online)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: _EdgeServiceRecoveryBanner(
                          copy: copy,
                          connectionAttempt: connectionAttempt,
                          state: edgeRuntimeState,
                          recoverySupported: edgeRecoverySupported,
                          onStart: onStartEdgeService,
                        ),
                      ),
                    Expanded(
                      child: _MainContent(
                        activeDefinition: activeDefinition,
                        commandState: commandState,
                        config: config,
                        copy: copy,
                        diagnosticsController: diagnosticsController,
                        connectionAttempt: connectionAttempt,
                        eventLog: eventLog,
                        connectionSummary: connectionSummary,
                        liveState: liveState,
                        mediaController: mediaController,
                        filesController: filesController,
                        nasController: nasController,
                        settingsController: settingsController,
                        trendsController: trendsController,
                        machineLog: machineLog,
                        onCommand: onCommand,
                        onRouteSelected: onRouteSelected,
                        overviewState: overviewState,
                        runtimeMode: runtimeMode,
                        edgeRuntimeState: edgeRuntimeState,
                        edgeRecoverySupported: edgeRecoverySupported,
                        onStartEdgeService: onStartEdgeService,
                        onRestartEdgeService: onRestartEdgeService,
                        onRepairStartupPolicy: onRepairStartupPolicy,
                        onRetryConnection: onRetryConnection,
                      ),
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    width: sidebarCollapsed ? 76 : 224,
                    padding: const EdgeInsets.fromLTRB(14, 14, 0, 14),
                    child: _Sidebar(
                      activeRoute: activeRoute,
                      collapsed: sidebarCollapsed,
                      copy: copy,
                      onCollapsedChanged: onSidebarCollapsedChanged,
                      onRouteSelected: onRouteSelected,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                      child: Column(
                        children: [
                          _TopBar(
                            activeDefinition: activeDefinition,
                            copy: copy,
                            initializing: initializing,
                            isDarkMode: isDarkMode,
                            language: language,
                            connectionSummary: connectionSummary,
                            connectionAttempt: connectionAttempt,
                            edgeRuntimeState: edgeRuntimeState,
                            edgeRecoverySupported: edgeRecoverySupported,
                            onLanguageToggle: onLanguageToggle,
                            onRefresh: onRefresh,
                            onStartEdgeService: onStartEdgeService,
                            onThemeToggle: onThemeToggle,
                          ),
                          if (!edgeRuntimeState.online) ...[
                            const SizedBox(height: 10),
                            _EdgeServiceRecoveryBanner(
                              copy: copy,
                              connectionAttempt: connectionAttempt,
                              state: edgeRuntimeState,
                              recoverySupported: edgeRecoverySupported,
                              onStart: onStartEdgeService,
                            ),
                          ],
                          const SizedBox(height: 14),
                          Expanded(
                            child: _MainContent(
                              activeDefinition: activeDefinition,
                              commandState: commandState,
                              config: config,
                              copy: copy,
                              diagnosticsController: diagnosticsController,
                              connectionAttempt: connectionAttempt,
                              eventLog: eventLog,
                              connectionSummary: connectionSummary,
                              liveState: liveState,
                              mediaController: mediaController,
                              filesController: filesController,
                              nasController: nasController,
                              settingsController: settingsController,
                              trendsController: trendsController,
                              machineLog: machineLog,
                              onCommand: onCommand,
                              onRouteSelected: onRouteSelected,
                              overviewState: overviewState,
                              runtimeMode: runtimeMode,
                              edgeRuntimeState: edgeRuntimeState,
                              edgeRecoverySupported: edgeRecoverySupported,
                              onStartEdgeService: onStartEdgeService,
                              onRestartEdgeService: onRestartEdgeService,
                              onRepairStartupPolicy: onRepairStartupPolicy,
                              onRetryConnection: onRetryConnection,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.activeRoute,
    required this.collapsed,
    required this.copy,
    required this.onCollapsedChanged,
    required this.onRouteSelected,
  });

  final DesktopRouteId activeRoute;
  final bool collapsed;
  final AppCopy copy;
  final ValueChanged<bool> onCollapsedChanged;
  final ValueChanged<DesktopRouteId> onRouteSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;

    return AppPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              _BrandMark(size: collapsed ? 36 : 42),
              if (!collapsed) ...[
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        copy.appTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: colors.text,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      Text(
                        copy.windowsControl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.textDim, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
              if (!collapsed)
                IconButton(
                  tooltip: copy.collapseSidebar,
                  onPressed: () => onCollapsedChanged(true),
                  icon: const Icon(Icons.keyboard_double_arrow_left_rounded),
                ),
            ],
          ),
          if (collapsed) ...[
            const SizedBox(height: 8),
            IconButton(
              tooltip: copy.expandSidebar,
              onPressed: () => onCollapsedChanged(false),
              icon: const Icon(Icons.keyboard_double_arrow_right_rounded),
            ),
          ],
          Divider(height: 28, color: colors.border),
          Expanded(
            child: ListView(
              children: [
                for (final group in DesktopRouteGroup.values)
                  _NavGroup(
                    activeRoute: activeRoute,
                    collapsed: collapsed,
                    copy: copy,
                    group: group,
                    onRouteSelected: onRouteSelected,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavGroup extends StatelessWidget {
  const _NavGroup({
    required this.activeRoute,
    required this.collapsed,
    required this.copy,
    required this.group,
    required this.onRouteSelected,
  });

  final DesktopRouteId activeRoute;
  final bool collapsed;
  final AppCopy copy;
  final DesktopRouteGroup group;
  final ValueChanged<DesktopRouteId> onRouteSelected;

  @override
  Widget build(BuildContext context) {
    final routes = desktopRoutes.where((route) => route.group == group);
    final colors = context.consoleColors;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!collapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 5),
              child: Text(
                copy.groupLabel(group),
                style: TextStyle(
                  color: colors.textDim,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          for (final route in routes)
            _NavRouteButton(
              active: activeRoute == route.id,
              collapsed: collapsed,
              copy: copy,
              route: route,
              onTap: () => onRouteSelected(route.id),
            ),
        ],
      ),
    );
  }
}

class _NavRouteButton extends StatelessWidget {
  const _NavRouteButton({
    required this.active,
    required this.collapsed,
    required this.copy,
    required this.route,
    required this.onTap,
  });

  final bool active;
  final bool collapsed;
  final AppCopy copy;
  final DesktopRouteDefinition route;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final label = copy.routeLabel(route);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Tooltip(
        message: collapsed ? label : '',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('nav-${route.value}'),
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              constraints: const BoxConstraints(minHeight: 40),
              padding: collapsed
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: active ? colors.accentSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: active ? colors.accentBorder : Colors.transparent,
                ),
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: colors.accent.withValues(alpha: 0.22),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisAlignment: collapsed
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Icon(
                    route.icon,
                    size: 19,
                    color: active ? colors.accentText : colors.textMuted,
                  ),
                  if (!collapsed) ...[
                    const SizedBox(width: 11),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: active ? colors.text : colors.textMuted,
                          fontWeight: active
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.activeDefinition,
    required this.connectionSummary,
    required this.connectionAttempt,
    required this.copy,
    required this.edgeRuntimeState,
    required this.edgeRecoverySupported,
    required this.initializing,
    required this.isDarkMode,
    required this.language,
    required this.onLanguageToggle,
    required this.onRefresh,
    required this.onStartEdgeService,
    required this.onThemeToggle,
  });

  final DesktopRouteDefinition activeDefinition;
  final ConnectionSummary connectionSummary;
  final ConnectionAttemptSnapshot connectionAttempt;
  final AppCopy copy;
  final EdgeRuntimeState edgeRuntimeState;
  final bool edgeRecoverySupported;
  final bool initializing;
  final bool isDarkMode;
  final AppLanguage language;
  final VoidCallback onLanguageToggle;
  final VoidCallback onRefresh;
  final VoidCallback onStartEdgeService;
  final VoidCallback onThemeToggle;

  @override
  Widget build(BuildContext context) {
    final statusBusy =
        initializing || connectionSummary.display.busy || edgeRuntimeState.busy;
    final statusValue = _edgeAwareConnectionLabel(
      copy,
      connectionSummary,
      edgeRuntimeState,
      connectionAttempt,
    );
    final statusTone = _edgeAwareConnectionTone(
      connectionSummary,
      edgeRuntimeState,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: PageHeader(
            title: copy.routeLabel(activeDefinition),
            subtitle:
                copy.routeSubtitles[activeDefinition.id] ??
                copy.overviewSubtitle,
          ),
        ),
        const SizedBox(width: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          children: [
            StatusPill(
              label: copy.status.connection,
              value: statusValue,
              tone: statusBusy ? StatusTone.info : statusTone,
              busy: statusBusy,
            ),
            ActionButton(
              key: const ValueKey('edge-service-start'),
              icon: edgeRuntimeState.online
                  ? Icons.power_settings_new_rounded
                  : Icons.play_arrow_rounded,
              label: _backendActionLabel(copy, edgeRuntimeState),
              onPressed:
                  edgeRecoverySupported &&
                      _backendToggleEnabled(edgeRuntimeState)
                  ? onStartEdgeService
                  : null,
            ),
            ActionButton(
              icon: Icons.refresh_rounded,
              label: copy.refresh,
              onPressed: onRefresh,
            ),
            IconButton.filledTonal(
              key: const ValueKey('language-toggle'),
              tooltip: copy.languageToggle,
              onPressed: onLanguageToggle,
              icon: Text(
                language == AppLanguage.zh ? 'EN' : '中',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton.filledTonal(
              key: const ValueKey('theme-toggle'),
              tooltip: isDarkMode ? copy.themeLight : copy.themeDark,
              onPressed: onThemeToggle,
              icon: Icon(
                isDarkMode
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MobileHeader extends StatelessWidget {
  const _MobileHeader({
    required this.activeRoute,
    required this.connectionSummary,
    required this.connectionAttempt,
    required this.copy,
    required this.edgeRuntimeState,
    required this.edgeRecoverySupported,
    required this.initializing,
    required this.isDarkMode,
    required this.language,
    required this.onLanguageToggle,
    required this.onRefresh,
    required this.onStartEdgeService,
    required this.onRouteSelected,
    required this.onThemeToggle,
  });

  final DesktopRouteId activeRoute;
  final ConnectionSummary connectionSummary;
  final ConnectionAttemptSnapshot connectionAttempt;
  final AppCopy copy;
  final EdgeRuntimeState edgeRuntimeState;
  final bool edgeRecoverySupported;
  final bool initializing;
  final bool isDarkMode;
  final AppLanguage language;
  final VoidCallback onLanguageToggle;
  final VoidCallback onRefresh;
  final VoidCallback onStartEdgeService;
  final ValueChanged<DesktopRouteId> onRouteSelected;
  final VoidCallback onThemeToggle;

  @override
  Widget build(BuildContext context) {
    final activeDefinition = desktopRouteById(activeRoute);
    final statusBusy =
        initializing || connectionSummary.display.busy || edgeRuntimeState.busy;
    final statusValue = _edgeAwareConnectionLabel(
      copy,
      connectionSummary,
      edgeRuntimeState,
      connectionAttempt,
    );
    final statusTone = _edgeAwareConnectionTone(
      connectionSummary,
      edgeRuntimeState,
    );

    return Padding(
      padding: const EdgeInsets.all(12),
      child: AppPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const _BrandMark(),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    '${copy.appTitle} · ${copy.windowsControl}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('language-toggle'),
                  tooltip: copy.languageToggle,
                  onPressed: onLanguageToggle,
                  icon: Text(language == AppLanguage.zh ? 'EN' : '中'),
                ),
                IconButton(
                  key: const ValueKey('theme-toggle'),
                  tooltip: isDarkMode ? copy.themeLight : copy.themeDark,
                  onPressed: onThemeToggle,
                  icon: Icon(
                    isDarkMode
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            PageHeader(
              title: copy.routeLabel(activeDefinition),
              subtitle:
                  copy.routeSubtitles[activeDefinition.id] ??
                  copy.overviewSubtitle,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusPill(
                  label: copy.status.connection,
                  value: statusValue,
                  tone: statusBusy ? StatusTone.info : statusTone,
                  busy: statusBusy,
                ),
                ActionChip(
                  key: const ValueKey('edge-service-start'),
                  avatar: Icon(
                    edgeRuntimeState.online
                        ? Icons.power_settings_new_rounded
                        : Icons.play_arrow_rounded,
                  ),
                  label: Text(_backendActionLabel(copy, edgeRuntimeState)),
                  onPressed:
                      edgeRecoverySupported &&
                          _backendToggleEnabled(edgeRuntimeState)
                      ? onStartEdgeService
                      : null,
                ),
                for (final route in desktopRoutes)
                  ChoiceChip(
                    key: ValueKey('nav-${route.value}'),
                    selected: route.id == activeRoute,
                    label: Text(copy.routeLabel(route)),
                    avatar: Icon(route.icon, size: 18),
                    onSelected: (_) => onRouteSelected(route.id),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.refresh_rounded),
                  label: Text(copy.refresh),
                  onPressed: onRefresh,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EdgeServiceRecoveryBanner extends StatelessWidget {
  const _EdgeServiceRecoveryBanner({
    required this.copy,
    required this.connectionAttempt,
    required this.state,
    required this.recoverySupported,
    required this.onStart,
  });

  final AppCopy copy;
  final ConnectionAttemptSnapshot connectionAttempt;
  final EdgeRuntimeState state;
  final bool recoverySupported;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final transitioning = state.busy;
    final timedOut =
        connectionAttempt.manualRetryRequired &&
        connectionAttempt.status == ConnectionAttemptStatus.timedOut;
    final timedOutStage = connectionAttempt.failedStage?.wireName ?? 'unknown';
    final operationDetail = _backendOperationDetail(copy, state);
    final detail = timedOut
        ? (copy.language == AppLanguage.zh
              ? '$timedOutStage 连接已超过允许时间；自动重连已停止，只能手动重试该阶段。'
              : '$timedOutStage exceeded its connection deadline. Automatic reconnect is stopped; retry this stage manually.')
        : !recoverySupported
        ? copy.edgeServiceRecoveryUnsupported
        : operationDetail ??
              (state.status == EdgeRuntimeStatus.faulted &&
                      state.message != null &&
                      state.message!.isNotEmpty
                  ? '${copy.edgeServiceRecoveryDetail} ${state.message}'
                  : '${copy.edgeServiceRecoveryDetail} ${_backendComponentDetail(copy, state)}');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bad.withValues(alpha: 0.10),
        border: Border.all(color: colors.bad.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            transitioning
                ? Icons.sync_rounded
                : Icons.power_settings_new_rounded,
            color: transitioning ? colors.accent : colors.bad,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  timedOut
                      ? '${copy.language == AppLanguage.zh ? '连接超时' : 'Connection timed out'}: $timedOutStage'
                      : _backendStatusLabel(copy, state),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: colors.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          ActionButton(
            key: const ValueKey('edge-service-banner-start'),
            icon: state.online
                ? Icons.power_settings_new_rounded
                : Icons.play_arrow_rounded,
            label: timedOut
                ? '${copy.language == AppLanguage.zh ? '重试' : 'Retry'} $timedOutStage'
                : _backendActionLabel(copy, state),
            onPressed: !recoverySupported || !_backendToggleEnabled(state)
                ? null
                : onStart,
          ),
        ],
      ),
    );
  }
}

class _MainContent extends StatelessWidget {
  const _MainContent({
    required this.activeDefinition,
    required this.commandState,
    required this.config,
    required this.connectionSummary,
    required this.copy,
    required this.diagnosticsController,
    required this.connectionAttempt,
    required this.eventLog,
    required this.liveState,
    required this.mediaController,
    required this.filesController,
    required this.nasController,
    required this.settingsController,
    required this.trendsController,
    required this.machineLog,
    required this.onCommand,
    required this.onRouteSelected,
    required this.overviewState,
    required this.runtimeMode,
    required this.edgeRuntimeState,
    required this.edgeRecoverySupported,
    required this.onStartEdgeService,
    required this.onRestartEdgeService,
    required this.onRepairStartupPolicy,
    required this.onRetryConnection,
  });

  final DesktopRouteDefinition activeDefinition;
  final CommandState commandState;
  final AppConfig config;
  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final DiagnosticsController diagnosticsController;
  final ConnectionAttemptSnapshot connectionAttempt;
  final List<EventLogEntry> eventLog;
  final LiveMonitoringState liveState;
  final MediaController mediaController;
  final FilesController filesController;
  final NasController nasController;
  final SettingsController settingsController;
  final TrendsController trendsController;
  final List<EventLogEntry> machineLog;
  final CommandIntentHandler onCommand;
  final ValueChanged<DesktopRouteId> onRouteSelected;
  final OverviewState overviewState;
  final RuntimeMode runtimeMode;
  final EdgeRuntimeState edgeRuntimeState;
  final bool edgeRecoverySupported;
  final VoidCallback onStartEdgeService;
  final VoidCallback onRestartEdgeService;
  final VoidCallback onRepairStartupPolicy;
  final VoidCallback onRetryConnection;

  @override
  Widget build(BuildContext context) {
    final authority = connectionSummary.authority;
    final agentOnline = authority.commandReady;
    final controlsLocked = authority.controlsLocked;
    final runtimeMode = authority.runtimeMode;
    final page = switch (activeDefinition.id) {
      DesktopRouteId.overview => OverviewPage(
        agentOnline: agentOnline,
        commandState: commandState,
        config: config,
        connectionSummary: connectionSummary,
        connectionAttempt: connectionAttempt,
        controlsLocked: controlsLocked,
        copy: copy,
        daemonStartAvailable: authority.daemonStartAvailable,
        eventLog: eventLog,
        machineLog: machineLog,
        onCommand: onCommand,
        onNavigate: onRouteSelected,
        onViewLogs: () {
          diagnosticsController.setTab(DiagnosticsTab.logs);
          onRouteSelected(DesktopRouteId.diagnostics);
        },
        onRetryConnection: onRetryConnection,
        runtimeMode: runtimeMode,
        state: overviewState,
      ),
      DesktopRouteId.trends => TrendsPage(
        copy: copy,
        controller: trendsController,
      ),
      DesktopRouteId.diagnostics => DiagnosticsPage(
        connectionSummary: connectionSummary,
        controller: diagnosticsController,
        copy: copy,
        events: eventLog,
        snapshot: _withHostBackend(
          overviewState.latestProbeSnapshot ?? overviewState.snapshot,
          edgeRuntimeState,
          connectionAttempt,
        ),
      ),
      DesktopRouteId.motors => MotorsPage(
        agentOnline: agentOnline,
        commandState: commandState,
        connectionSummary: connectionSummary,
        controlsLocked: controlsLocked,
        copy: copy,
        liveState: liveState,
        onCommand: onCommand,
      ),
      DesktopRouteId.media => MediaPage(
        commandState: commandState,
        config: config,
        controller: mediaController,
        copy: copy,
        events: eventLog,
        onCommand: onCommand,
        runtimeMode: runtimeMode,
      ),
      DesktopRouteId.files => FilesPage(
        config: config,
        controller: filesController,
        copy: copy,
      ),
      DesktopRouteId.nas => NasPage(
        config: config,
        controller: nasController,
        copy: copy,
        events: eventLog,
      ),
      DesktopRouteId.settings => SettingsPage(
        commandState: commandState,
        config: config,
        connectionSummary: connectionSummary,
        controller: settingsController,
        copy: copy,
        onCommand: onCommand,
        overviewState: overviewState,
        runtimeMode: runtimeMode,
        edgeRuntimeState: edgeRuntimeState,
        edgeRecoverySupported: edgeRecoverySupported,
        onBackendToggle: onStartEdgeService,
        onBackendRestart: onRestartEdgeService,
        onRepairStartupPolicy: onRepairStartupPolicy,
      ),
      _ => RoutePlaceholderPage(copy: copy, route: activeDefinition),
    };
    return ClipRect(child: SingleChildScrollView(child: page));
  }
}

MonitoringSnapshot? _withHostBackend(
  MonitoringSnapshot? snapshot,
  EdgeRuntimeState runtime,
  ConnectionAttemptSnapshot connectionAttempt,
) {
  final timestamp = snapshot?.timestamp ?? DateTime.now();
  return MonitoringSnapshot(
    timestamp: timestamp,
    results: {
      ...?snapshot?.results,
      'host.backend.controller': ApiResult<Object?>(
        ok: runtime.status != EdgeRuntimeStatus.faulted,
        status: runtime.status == EdgeRuntimeStatus.faulted ? 503 : 200,
        latencyMs: 0,
        timestamp: timestamp,
        data: {
          'runtimeProvider': runtime.runtimeProvider,
          'state': runtime.status.name,
          'phase': runtime.phase,
          'components': runtime.components,
          'startupPolicy': runtime.startupPolicy,
          'processes': runtime.processes,
          'retryFromStage': runtime.retryFromStage,
          'controllerConnectionAttempt': runtime.connectionAttempt,
          'connectionAttempt': connectionAttempt.toJson(),
          'operation': runtime.operation == null
              ? null
              : {
                  'id': runtime.operation!.id,
                  'command': runtime.operation!.command,
                  'state': runtime.operation!.state,
                  'phase': runtime.operation!.phase,
                  'ownerPid': runtime.operation!.ownerPid,
                  'startedAt': runtime.operation!.startedAt?.toIso8601String(),
                  'deadlineAt': runtime.operation!.deadlineAt
                      ?.toIso8601String(),
                },
        },
        error: runtime.code,
      ),
    },
  );
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({this.size = 42});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        gradient: LinearGradient(
          colors: [colors.accent, colors.accentText],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.accent.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Text(
            'R',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: size < 40 ? 18 : 20,
            ),
          ),
        ),
      ),
    );
  }
}

String _connectionStatusLabel(AppCopy copy, ConnectionOverallStatus status) {
  return switch (status) {
    ConnectionOverallStatus.online => copy.online,
    ConnectionOverallStatus.degraded => copy.degraded,
    ConnectionOverallStatus.offline => copy.offline,
    ConnectionOverallStatus.probing => copy.probing,
    ConnectionOverallStatus.recovering => copy.recovering,
    ConnectionOverallStatus.fallback => copy.status.pollingFallback,
    ConnectionOverallStatus.timedOut =>
      copy.language == AppLanguage.zh ? '连接超时' : 'Connection timed out',
  };
}

String _edgeAwareConnectionLabel(
  AppCopy copy,
  ConnectionSummary connectionSummary,
  EdgeRuntimeState edgeRuntimeState,
  ConnectionAttemptSnapshot connectionAttempt,
) {
  if (connectionAttempt.active) {
    return '${copy.language == AppLanguage.zh ? '连接中' : 'Connecting'} '
        '${connectionAttempt.completedStages}/5';
  }
  if (connectionAttempt.manualRetryRequired) {
    final stage = connectionAttempt.failedStage?.wireName ?? 'unknown';
    return '${copy.language == AppLanguage.zh ? '连接超时' : 'Connection timed out'}: $stage';
  }
  return switch (edgeRuntimeState.status) {
    EdgeRuntimeStatus.offline ||
    EdgeRuntimeStatus.faulted => _backendStatusLabel(copy, edgeRuntimeState),
    EdgeRuntimeStatus.partial => _backendStatusLabel(copy, edgeRuntimeState),
    EdgeRuntimeStatus.startingRuntime ||
    EdgeRuntimeStatus.startingLiveKit ||
    EdgeRuntimeStatus.startingEdge ||
    EdgeRuntimeStatus.stopping => _backendStatusLabel(copy, edgeRuntimeState),
    EdgeRuntimeStatus.checking => copy.probing,
    EdgeRuntimeStatus.degraded =>
      copy.language == AppLanguage.zh ? 'Edge 响应暂时延迟' : 'Edge response delayed',
    EdgeRuntimeStatus.online => _connectionStatusLabel(
      copy,
      connectionSummary.overall,
    ),
  };
}

StatusTone _edgeAwareConnectionTone(
  ConnectionSummary connectionSummary,
  EdgeRuntimeState edgeRuntimeState,
) {
  return switch (edgeRuntimeState.status) {
    EdgeRuntimeStatus.offline || EdgeRuntimeStatus.faulted => StatusTone.bad,
    EdgeRuntimeStatus.partial => StatusTone.warn,
    EdgeRuntimeStatus.degraded => StatusTone.warn,
    EdgeRuntimeStatus.startingRuntime ||
    EdgeRuntimeStatus.startingLiveKit ||
    EdgeRuntimeStatus.startingEdge ||
    EdgeRuntimeStatus.stopping ||
    EdgeRuntimeStatus.checking => StatusTone.info,
    EdgeRuntimeStatus.online => connectionSummary.tone,
  };
}

String _backendActionLabel(AppCopy copy, EdgeRuntimeState state) {
  if (state.busy) return _backendStatusLabel(copy, state);
  if (state.online) {
    return copy.language == AppLanguage.zh ? '关闭电脑后端' : 'Stop computer backend';
  }
  if (state.desiredOn) {
    return copy.language == AppLanguage.zh ? '重试启动' : 'Retry startup';
  }
  return copy.language == AppLanguage.zh ? '启动电脑后端' : 'Start computer backend';
}

bool _backendToggleEnabled(EdgeRuntimeState state) => !state.busy;

String? _backendOperationDetail(AppCopy copy, EdgeRuntimeState state) {
  final operation = state.operation;
  if (operation?.active != true) return null;
  final now = DateTime.now();
  final startedAt = operation!.startedAt?.toLocal();
  final elapsed = startedAt == null ? null : now.difference(startedAt);
  final deadlineAt = operation.deadlineAt?.toLocal();
  final remaining = deadlineAt?.difference(now);
  final elapsedText = elapsed == null
      ? '--'
      : '${elapsed.inMinutes}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
  final remainingSeconds = remaining == null || remaining.isNegative
      ? 0
      : remaining.inSeconds;
  final remainingText = remaining == null
      ? '--'
      : '${remainingSeconds ~/ 60}:${(remainingSeconds % 60).toString().padLeft(2, '0')}';
  final waiting = operation.attached
      ? (copy.language == AppLanguage.zh
            ? '正在等待现有恢复'
            : 'Waiting for existing recovery')
      : (copy.language == AppLanguage.zh ? '正在执行恢复' : 'Recovery in progress');
  final phase = operation.phase ?? state.phase;
  return copy.language == AppLanguage.zh
      ? '$waiting · 阶段 $phase · 已运行 $elapsedText · 剩余 $remainingText'
      : '$waiting · phase $phase · elapsed $elapsedText · remaining $remainingText';
}

String _backendStatusLabel(AppCopy copy, EdgeRuntimeState state) {
  final zh = copy.language == AppLanguage.zh;
  return switch (state.status) {
    EdgeRuntimeStatus.checking => zh ? '正在检查电脑后端' : 'Checking backend',
    EdgeRuntimeStatus.online => zh ? '电脑后端已开启' : 'Computer backend online',
    EdgeRuntimeStatus.degraded => zh ? 'Edge 响应暂时延迟' : 'Edge response delayed',
    EdgeRuntimeStatus.offline => zh ? '电脑后端已关闭' : 'Computer backend stopped',
    EdgeRuntimeStatus.startingRuntime =>
      zh ? '正在启动电脑后端' : 'Starting computer backend',
    EdgeRuntimeStatus.startingLiveKit =>
      zh ? '正在启动 LiveKit' : 'Starting LiveKit',
    EdgeRuntimeStatus.startingEdge => zh ? '正在启动 Edge' : 'Starting Edge',
    EdgeRuntimeStatus.stopping => zh ? '正在关闭电脑后端' : 'Stopping backend',
    EdgeRuntimeStatus.partial => zh ? '电脑后端部分运行' : 'Backend partially running',
    EdgeRuntimeStatus.faulted => zh ? '电脑后端启动失败' : 'Backend startup failed',
  };
}

String _backendComponentDetail(AppCopy copy, EdgeRuntimeState state) {
  final liveKitService = state.components['livekitService'];
  final liveKitRuntime = state.components['livekitRuntime'];
  final edge = state.components['edge'];
  final liveKitServiceMap = liveKitService is Map
      ? liveKitService
      : const <Object?, Object?>{};
  final liveKitRuntimeMap = liveKitRuntime is Map
      ? liveKitRuntime
      : const <Object?, Object?>{};
  final edgeMap = edge is Map ? edge : const <Object?, Object?>{};

  final ready = copy.language == AppLanguage.zh ? '正常' : 'ready';
  final stopped = copy.language == AppLanguage.zh ? '未运行' : 'stopped';
  return [
    'LiveKit Service: ${liveKitServiceMap['state'] == 'running' ? ready : stopped}',
    'LiveKit Runtime: ${liveKitRuntimeMap['ready'] == true ? ready : stopped}',
    'Edge: ${edgeMap['apiHealthy'] == true ? ready : stopped}',
  ].join(' · ');
}
