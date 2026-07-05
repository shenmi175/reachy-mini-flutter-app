import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/logging/event_log.dart';
import '../features/control/command_controller.dart';
import '../features/control/control_panels.dart';
import '../features/diagnostics/diagnostics_controller.dart';
import '../features/diagnostics/diagnostics_page.dart';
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
import '../services/monitoring/runtime_mode.dart';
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
    required this.eventLog,
    required this.initializing,
    required this.isDarkMode,
    required this.language,
    required this.liveState,
    required this.mediaController,
    required this.nasController,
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
  });

  final DesktopRouteId activeRoute;
  final CommandState commandState;
  final AppConfig config;
  final AppCopy copy;
  final DiagnosticsController diagnosticsController;
  final List<EventLogEntry> eventLog;
  final bool initializing;
  final bool isDarkMode;
  final AppLanguage language;
  final LiveMonitoringState liveState;
  final MediaController mediaController;
  final NasController nasController;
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

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final activeDefinition = desktopRouteById(activeRoute);
    final runtimeMode = inferRuntimeMode(overviewState.snapshot);
    final connectionSummary = buildConnectionSummary(
      overviewState: overviewState,
      liveState: liveState,
      runtimeMode: runtimeMode,
      initializing: initializing,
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
                    ),
                    Expanded(
                      child: _MainContent(
                        activeDefinition: activeDefinition,
                        commandState: commandState,
                        config: config,
                        copy: copy,
                        diagnosticsController: diagnosticsController,
                        eventLog: eventLog,
                        connectionSummary: connectionSummary,
                        liveState: liveState,
                        mediaController: mediaController,
                        nasController: nasController,
                        trendsController: trendsController,
                        machineLog: machineLog,
                        onCommand: onCommand,
                        onRouteSelected: onRouteSelected,
                        overviewState: overviewState,
                        runtimeMode: runtimeMode,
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
                            onLanguageToggle: onLanguageToggle,
                            onRefresh: onRefresh,
                            onThemeToggle: onThemeToggle,
                          ),
                          const SizedBox(height: 14),
                          Expanded(
                            child: _MainContent(
                              activeDefinition: activeDefinition,
                              commandState: commandState,
                              config: config,
                              copy: copy,
                              diagnosticsController: diagnosticsController,
                              eventLog: eventLog,
                              connectionSummary: connectionSummary,
                              liveState: liveState,
                              mediaController: mediaController,
                              nasController: nasController,
                              trendsController: trendsController,
                              machineLog: machineLog,
                              onCommand: onCommand,
                              onRouteSelected: onRouteSelected,
                              overviewState: overviewState,
                              runtimeMode: runtimeMode,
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
    required this.copy,
    required this.initializing,
    required this.isDarkMode,
    required this.language,
    required this.onLanguageToggle,
    required this.onRefresh,
    required this.onThemeToggle,
  });

  final DesktopRouteDefinition activeDefinition;
  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final bool initializing;
  final bool isDarkMode;
  final AppLanguage language;
  final VoidCallback onLanguageToggle;
  final VoidCallback onRefresh;
  final VoidCallback onThemeToggle;

  @override
  Widget build(BuildContext context) {
    final statusBusy = initializing || connectionSummary.display.busy;
    final statusValue = _connectionStatusLabel(copy, connectionSummary.overall);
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
              tone: statusBusy ? StatusTone.info : connectionSummary.tone,
              busy: statusBusy,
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
    required this.copy,
    required this.initializing,
    required this.isDarkMode,
    required this.language,
    required this.onLanguageToggle,
    required this.onRefresh,
    required this.onRouteSelected,
    required this.onThemeToggle,
  });

  final DesktopRouteId activeRoute;
  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final bool initializing;
  final bool isDarkMode;
  final AppLanguage language;
  final VoidCallback onLanguageToggle;
  final VoidCallback onRefresh;
  final ValueChanged<DesktopRouteId> onRouteSelected;
  final VoidCallback onThemeToggle;

  @override
  Widget build(BuildContext context) {
    final activeDefinition = desktopRouteById(activeRoute);
    final statusBusy = initializing || connectionSummary.display.busy;
    final statusValue = _connectionStatusLabel(copy, connectionSummary.overall);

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
                  tone: statusBusy ? StatusTone.info : connectionSummary.tone,
                  busy: statusBusy,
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

class _MainContent extends StatelessWidget {
  const _MainContent({
    required this.activeDefinition,
    required this.commandState,
    required this.config,
    required this.connectionSummary,
    required this.copy,
    required this.diagnosticsController,
    required this.eventLog,
    required this.liveState,
    required this.mediaController,
    required this.nasController,
    required this.trendsController,
    required this.machineLog,
    required this.onCommand,
    required this.onRouteSelected,
    required this.overviewState,
    required this.runtimeMode,
  });

  final DesktopRouteDefinition activeDefinition;
  final CommandState commandState;
  final AppConfig config;
  final ConnectionSummary connectionSummary;
  final AppCopy copy;
  final DiagnosticsController diagnosticsController;
  final List<EventLogEntry> eventLog;
  final LiveMonitoringState liveState;
  final MediaController mediaController;
  final NasController nasController;
  final TrendsController trendsController;
  final List<EventLogEntry> machineLog;
  final CommandIntentHandler onCommand;
  final ValueChanged<DesktopRouteId> onRouteSelected;
  final OverviewState overviewState;
  final RuntimeMode runtimeMode;

  @override
  Widget build(BuildContext context) {
    final authority = connectionSummary.authority;
    final agentOnline = authority.commandReady;
    final agentApiOnline =
        overviewState.snapshot?.result('agent.health')?.ok == true;
    final controlsLocked = authority.controlsLocked;
    final runtimeMode = authority.runtimeMode;
    final page = switch (activeDefinition.id) {
      DesktopRouteId.overview => OverviewPage(
        agentOnline: agentOnline,
        commandState: commandState,
        config: config,
        connectionSummary: connectionSummary,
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
        snapshot: overviewState.latestProbeSnapshot ?? overviewState.snapshot,
      ),
      DesktopRouteId.motors => MotorsPage(
        agentOnline: agentOnline,
        commandState: commandState,
        connectionSummary: connectionSummary,
        controlsLocked: controlsLocked,
        copy: copy,
        liveState: liveState,
        onCommand: onCommand,
        runtimeMode: runtimeMode,
      ),
      DesktopRouteId.media => MediaPage(
        agentOnline: agentApiOnline,
        commandState: commandState,
        config: config,
        controller: mediaController,
        copy: copy,
        events: eventLog,
        onCommand: onCommand,
        overviewState: overviewState,
        runtimeMode: runtimeMode,
      ),
      DesktopRouteId.nas => NasPage(
        config: config,
        controller: nasController,
        copy: copy,
        events: eventLog,
      ),
      _ => RoutePlaceholderPage(copy: copy, route: activeDefinition),
    };
    return ClipRect(child: SingleChildScrollView(child: page));
  }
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
  };
}
