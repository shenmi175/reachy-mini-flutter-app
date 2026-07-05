import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'nas_controller.dart';
import 'nas_models.dart';

class NasPage extends StatefulWidget {
  const NasPage({
    super.key,
    required this.config,
    required this.controller,
    required this.copy,
    required this.events,
  });

  final AppConfig config;
  final NasController controller;
  final AppCopy copy;
  final List<EventLogEntry> events;

  @override
  State<NasPage> createState() => _NasPageState();
}

class _NasPageState extends State<NasPage> {
  final TextEditingController _labelController = TextEditingController();
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _exportController = TextEditingController();
  String? _loadedSignature;
  bool _syncingForm = false;

  @override
  void initState() {
    super.initState();
    _labelController.addListener(_onFormChanged);
    _hostController.addListener(_onFormChanged);
    _exportController.addListener(_onFormChanged);
  }

  @override
  void dispose() {
    _labelController.removeListener(_onFormChanged);
    _hostController.removeListener(_onFormChanged);
    _exportController.removeListener(_onFormChanged);
    _labelController.dispose();
    _hostController.dispose();
    _exportController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    _syncForm(state.effectiveConfig);

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final status = state.status ?? state.discovery;
        final config = state.effectiveConfig;
        final busy = state.busy || state.refreshing;
        _syncForm(config);
        final formConfig = _currentFormConfig(config);
        final mountTargetChanged = _mountTargetChanged(status, formConfig);
        return LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 1050;
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TopBar(
                    title: _t('NAS 配置', 'NAS setup'),
                    subtitle: _t(
                      '配置并挂载 NFS 存储，用于后续文件存储和数据备份。',
                      'Configure and mount NFS storage for future files and backups.',
                    ),
                    status: status,
                    busy: busy,
                    onRefresh: () =>
                        unawaited(widget.controller.refresh(widget.config)),
                  ),
                  const SizedBox(height: 22),
                  if (narrow)
                    Column(
                      children: [
                        _WizardPanel(status: status, copy: widget.copy),
                        const SizedBox(height: 14),
                        _MainPanel(
                          copy: widget.copy,
                          state: state,
                          config: formConfig,
                          mountTargetChanged: mountTargetChanged,
                          labelController: _labelController,
                          hostController: _hostController,
                          exportController: _exportController,
                          onSave: _saveConfig,
                          onDiscover: () => unawaited(
                            widget.controller.discoverWithConfig(
                              widget.config,
                              _currentFormConfig(config),
                            ),
                          ),
                          busy: busy,
                        ),
                        const SizedBox(height: 14),
                        _SidePanels(
                          copy: widget.copy,
                          state: state,
                          status: status,
                          mountTargetChanged: mountTargetChanged,
                          onMount: () => unawaited(
                            widget.controller.mountWithConfig(
                              widget.config,
                              _currentFormConfig(config),
                            ),
                          ),
                          onUnmount: () => unawaited(
                            widget.controller.unmount(widget.config),
                          ),
                          onTest: () => unawaited(
                            widget.controller.readWriteTest(widget.config),
                          ),
                          busy: busy,
                        ),
                      ],
                    )
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 190,
                          child: _WizardPanel(
                            status: status,
                            copy: widget.copy,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _MainPanel(
                            copy: widget.copy,
                            state: state,
                            config: formConfig,
                            mountTargetChanged: mountTargetChanged,
                            labelController: _labelController,
                            hostController: _hostController,
                            exportController: _exportController,
                            onSave: _saveConfig,
                            onDiscover: () => unawaited(
                              widget.controller.discoverWithConfig(
                                widget.config,
                                _currentFormConfig(config),
                              ),
                            ),
                            busy: busy,
                          ),
                        ),
                        const SizedBox(width: 16),
                        SizedBox(
                          width: 320,
                          child: _SidePanels(
                            copy: widget.copy,
                            state: state,
                            status: status,
                            mountTargetChanged: mountTargetChanged,
                            onMount: () => unawaited(
                              widget.controller.mountWithConfig(
                                widget.config,
                                _currentFormConfig(config),
                              ),
                            ),
                            onUnmount: () => unawaited(
                              widget.controller.unmount(widget.config),
                            ),
                            onTest: () => unawaited(
                              widget.controller.readWriteTest(widget.config),
                            ),
                            busy: busy,
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 14),
                  _HelpPanel(
                    copy: widget.copy,
                    status: status,
                    events: widget.events,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _syncForm(NasConfig config) {
    final signature = '${config.label}|${config.host}|${config.exportPath}';
    if (_loadedSignature == signature) return;
    _loadedSignature = signature;
    _syncingForm = true;
    _labelController.text = config.label ?? '';
    _hostController.text = config.host;
    _exportController.text = config.exportPath;
    _syncingForm = false;
  }

  void _onFormChanged() {
    if (_syncingForm || !mounted) return;
    setState(() {});
  }

  NasConfig _currentFormConfig(NasConfig base) {
    final label = _labelController.text.trim();
    return NasConfig(
      enabled: base.enabled,
      protocol: 'nfs',
      host: _hostController.text.trim(),
      exportPath: _exportController.text.trim(),
      mountPoint: base.mountPoint,
      label: label.isEmpty ? null : label,
    );
  }

  bool _mountTargetChanged(NasStatus? status, NasConfig formConfig) {
    if (status?.mounted != true) return false;
    final mountedConfig = status!.config;
    return mountedConfig.host != formConfig.host ||
        mountedConfig.exportPath != formConfig.exportPath;
  }

  void _saveConfig() {
    final current = widget.controller.state.effectiveConfig;
    final next = _currentFormConfig(current);
    unawaited(widget.controller.updateConfig(widget.config, next));
  }

  String _t(String zh, String en) {
    return widget.copy.language == AppLanguage.zh ? zh : en;
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.status,
    required this.busy,
    required this.onRefresh,
  });

  final String title;
  final String subtitle;
  final NasStatus? status;
  final bool busy;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final connected = status?.mounted == true;
    return Row(
      children: [
        Expanded(
          child: PageHeader(title: title, subtitle: subtitle),
        ),
        const SizedBox(width: 12),
        StatusPill(
          label: 'NAS',
          value: connected ? '已挂载' : (status == null ? '未检测' : '未挂载'),
          tone: connected
              ? StatusTone.good
              : status == null
              ? StatusTone.idle
              : StatusTone.warn,
          busy: busy,
          icon: connected ? Icons.check_circle_rounded : Icons.storage_rounded,
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: '刷新',
          onPressed: busy ? null : onRefresh,
          icon: Icon(Icons.refresh_rounded, color: colors.text),
        ),
      ],
    );
  }
}

class _WizardPanel extends StatelessWidget {
  const _WizardPanel({required this.status, required this.copy});

  final NasStatus? status;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final mounted = status?.mounted == true;
    final blocked = status?.primaryError != null;
    final steps = [
      _StepData(
        '1',
        _t('设备发现', 'Discovery'),
        _t('找到 NFS 导出', 'Find NFS exports'),
        status != null,
      ),
      _StepData(
        '2',
        _t('连接配置', 'Connection'),
        _t('输入地址路径', 'Set host and path'),
        true,
      ),
      _StepData(
        '3',
        _t('权限验证', 'Permission'),
        _t('验证 export 授权', 'Verify export access'),
        !blocked && status != null,
      ),
      _StepData(
        '4',
        _t('存储配置', 'Storage'),
        _t('固定挂载点', 'Fixed mount point'),
        true,
      ),
      _StepData(
        '5',
        _t('连接测试', 'Test'),
        _t('挂载并测试读写', 'Mount and test I/O'),
        mounted,
      ),
      _StepData(
        '6',
        _t('完成', 'Done'),
        _t('可用于后续媒体接入', 'Ready for media phase'),
        mounted && status?.writable == true,
      ),
    ];
    return AppPanel(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [for (final step in steps) _WizardStep(data: step)],
      ),
    );
  }

  String _t(String zh, String en) => copy.language == AppLanguage.zh ? zh : en;
}

class _WizardStep extends StatelessWidget {
  const _WizardStep({required this.data});

  final _StepData data;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final activeColor = data.done ? colors.accent : colors.textMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: data.done
                  ? colors.accent.withValues(alpha: 0.22)
                  : colors.surfaceAlt,
              border: Border.all(
                color: data.done ? colors.accent : colors.border,
              ),
            ),
            child: SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: Text(
                  data.index,
                  style: TextStyle(
                    color: activeColor,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.title,
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  data.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textDim,
                    fontSize: 11,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MainPanel extends StatelessWidget {
  const _MainPanel({
    required this.copy,
    required this.state,
    required this.config,
    required this.mountTargetChanged,
    required this.labelController,
    required this.hostController,
    required this.exportController,
    required this.onSave,
    required this.onDiscover,
    required this.busy,
  });

  final AppCopy copy;
  final NasState state;
  final NasConfig config;
  final bool mountTargetChanged;
  final TextEditingController labelController;
  final TextEditingController hostController;
  final TextEditingController exportController;
  final VoidCallback onSave;
  final VoidCallback onDiscover;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final status = state.status ?? state.discovery;
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _SectionTitle(
                  title: _t('发现 NAS 设备', 'Discover NAS device'),
                  detail: _t(
                    '扫描当前配置的 NFS 主机并验证导出授权。',
                    'Scan the configured NFS host and verify export authorization.',
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: busy ? null : onDiscover,
                icon: const Icon(Icons.travel_explore_rounded, size: 18),
                label: Text(_t('重新搜索', 'Rescan')),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _DeviceTile(copy: copy, config: config, status: status),
          const SizedBox(height: 16),
          if (!config.isConfigured) ...[
            _NoticeBanner(
              icon: Icons.info_outline_rounded,
              title: _t('需要 NAS 配置', 'NAS config required'),
              message: _t(
                '请输入 NAS 地址和 NFS 导出路径，然后保存、搜索或挂载。',
                'Enter the NAS host and NFS export path, then save, rescan, or mount.',
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (mountTargetChanged) ...[
            _NoticeBanner(
              icon: Icons.warning_amber_rounded,
              title: _t('挂载目标已变更', 'Mount target changed'),
              message: _t(
                '当前已挂载的 NAS 与表单目标不同。请先断开连接，再重新挂载新目标。',
                'The mounted NAS differs from the form target. Unmount first, then mount the new target.',
              ),
              warn: true,
            ),
            const SizedBox(height: 16),
          ],
          if (status?.primaryError != null)
            _ErrorBanner(
              copy: copy,
              error: status!.primaryError!,
              robotIp: status.robotIp,
              suggestions: status.suggestedAuthorizations,
            ),
          const SizedBox(height: 16),
          Text(
            _t('连接配置', 'Connection settings'),
            style: TextStyle(color: colors.text, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 620;
              final fields = [
                _NasTextField(
                  label: _t('名称', 'Label'),
                  controller: labelController,
                  icon: Icons.storage_rounded,
                ),
                _NasTextField(
                  label: _t('NAS 地址', 'NAS host'),
                  controller: hostController,
                  icon: Icons.dns_rounded,
                ),
                _NasTextField(
                  label: _t('NFS 导出路径', 'NFS export path'),
                  controller: exportController,
                  icon: Icons.folder_open_rounded,
                ),
              ];
              if (compact) {
                return Column(
                  children: [
                    for (final field in fields)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: field,
                      ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: fields[0]),
                  const SizedBox(width: 10),
                  Expanded(child: fields[1]),
                  const SizedBox(width: 10),
                  Expanded(child: fields[2]),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _ReadonlyValue(
                  label: _t('挂载点', 'Mount point'),
                  value: config.mountPoint,
                  icon: Icons.link_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ReadonlyValue(
                  label: _t('协议', 'Protocol'),
                  value: config.protocol.toUpperCase(),
                  icon: Icons.settings_ethernet_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ActionButton(
              icon: Icons.save_rounded,
              label: _t('保存配置', 'Save config'),
              onPressed: busy ? null : onSave,
            ),
          ),
        ],
      ),
    );
  }

  String _t(String zh, String en) => copy.language == AppLanguage.zh ? zh : en;
}

class _SidePanels extends StatelessWidget {
  const _SidePanels({
    required this.copy,
    required this.state,
    required this.status,
    required this.mountTargetChanged,
    required this.onMount,
    required this.onUnmount,
    required this.onTest,
    required this.busy,
  });

  final AppCopy copy;
  final NasState state;
  final NasStatus? status;
  final bool mountTargetChanged;
  final VoidCallback onMount;
  final VoidCallback onUnmount;
  final VoidCallback onTest;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _StatusPanel(copy: copy, state: state, status: status),
        const SizedBox(height: 14),
        _QuickActions(
          copy: copy,
          mounted: status?.mounted == true,
          mountTargetChanged: mountTargetChanged,
          busy: busy,
          onMount: onMount,
          onUnmount: onUnmount,
          onTest: onTest,
        ),
      ],
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.copy,
    required this.state,
    required this.status,
  });

  final AppCopy copy;
  final NasState state;
  final NasStatus? status;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final connected = status?.mounted == true;
    final config = status?.config ?? state.effectiveConfig;
    final testPassed = state.hasValidTestFor(config, connected);
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('NAS 连接状态', 'NAS connection'),
            style: TextStyle(color: colors.text, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 18),
          Center(
            child: Stack(
              alignment: Alignment.bottomRight,
              children: [
                Container(
                  width: 112,
                  height: 112,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: (connected ? colors.good : colors.warn).withValues(
                        alpha: 0.8,
                      ),
                      width: 4,
                    ),
                    color: colors.surfaceAlt,
                  ),
                  child: Icon(
                    Icons.dns_rounded,
                    size: 54,
                    color: connected ? colors.good : colors.textDim,
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: connected ? colors.good : colors.warn,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(7),
                    child: Icon(
                      connected
                          ? Icons.check_rounded
                          : Icons.priority_high_rounded,
                      size: 18,
                      color: Colors.black,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              connected ? _t('已挂载', 'Mounted') : _t('未挂载', 'Not mounted'),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: connected ? colors.good : colors.warn,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              connected
                  ? _t('NFS 存储可读写', 'NFS storage is writable')
                  : (status?.primaryError?.code ??
                        _t('等待检测', 'Waiting for status')),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textDim, fontSize: 12),
            ),
          ),
          const SizedBox(height: 18),
          _StatusRow(
            icon: Icons.radio_button_checked_rounded,
            label: _t('连接状态', 'Connection'),
            value: connected ? _t('在线', 'Online') : _t('阻塞', 'Blocked'),
            good: connected,
          ),
          _StatusRow(
            icon: Icons.settings_ethernet_rounded,
            label: _t('访问协议', 'Protocol'),
            value: config.protocol.toUpperCase(),
            good: true,
          ),
          _StatusRow(
            icon: Icons.folder_rounded,
            label: _t('挂载点', 'Mount'),
            value: config.mountPoint,
            good: connected,
          ),
          _StatusRow(
            icon: Icons.storage_rounded,
            label: _t('空间', 'Space'),
            value: status?.capacityLabel ?? '--',
            good: connected,
          ),
          _StatusRow(
            icon: Icons.verified_rounded,
            label: _t('读写测试', 'I/O test'),
            value: testPassed ? _t('通过', 'Passed') : '--',
            good: testPassed,
          ),
        ],
      ),
    );
  }

  String _t(String zh, String en) => copy.language == AppLanguage.zh ? zh : en;
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.copy,
    required this.mounted,
    required this.mountTargetChanged,
    required this.busy,
    required this.onMount,
    required this.onUnmount,
    required this.onTest,
  });

  final AppCopy copy;
  final bool mounted;
  final bool mountTargetChanged;
  final bool busy;
  final VoidCallback onMount;
  final VoidCallback onUnmount;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t('快捷操作', 'Quick actions'),
            style: TextStyle(
              color: context.consoleColors.text,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 14),
          ActionButton(
            icon: Icons.link_rounded,
            label: _t('挂载 NAS', 'Mount NAS'),
            onPressed: busy || (mounted && mountTargetChanged) ? null : onMount,
          ),
          const SizedBox(height: 10),
          ActionButton(
            icon: Icons.fact_check_rounded,
            label: _t('读写测试', 'Read/write test'),
            onPressed: busy || !mounted ? null : onTest,
          ),
          const SizedBox(height: 10),
          ActionButton(
            icon: Icons.link_off_rounded,
            label: _t('断开连接', 'Unmount'),
            destructive: true,
            onPressed: busy || !mounted ? null : onUnmount,
          ),
        ],
      ),
    );
  }

  String _t(String zh, String en) => copy.language == AppLanguage.zh ? zh : en;
}

class _HelpPanel extends StatelessWidget {
  const _HelpPanel({
    required this.copy,
    required this.status,
    required this.events,
  });

  final AppCopy copy;
  final NasStatus? status;
  final List<EventLogEntry> events;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final recent = events
        .where(
          (entry) =>
              entry.tags.contains('nas') ||
              entry.message.toLowerCase().contains('nas'),
        )
        .take(4)
        .toList();
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('连接帮助', 'Connection help'),
            style: TextStyle(color: colors.text, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _HelpItem(
                icon: Icons.power_settings_new_rounded,
                title: _t('确认 NAS 已开机', 'NAS powered on'),
                detail: _t(
                  'NFS 服务需要在同一网络内可达。',
                  'NFS must be reachable on the same network.',
                ),
              ),
              _HelpItem(
                icon: Icons.security_rounded,
                title: _t('授权机器人 IP', 'Authorize robot IP'),
                detail: _authorizationHelp(status, copy),
              ),
              _HelpItem(
                icon: Icons.shield_rounded,
                title: _t('检查防火墙', 'Check firewall'),
                detail: _t(
                  '需要开放 111 和 2049 端口。',
                  'Ports 111 and 2049 must be open.',
                ),
              ),
              _HelpItem(
                icon: Icons.receipt_long_rounded,
                title: _t('最近日志', 'Recent logs'),
                detail: recent.isEmpty
                    ? _t('暂无 NAS 事件。', 'No NAS events yet.')
                    : recent.first.message,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _t(String zh, String en) => copy.language == AppLanguage.zh ? zh : en;
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.copy,
    required this.config,
    required this.status,
  });

  final AppCopy copy;
  final NasConfig config;
  final NasStatus? status;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final connected = status?.mounted == true;
    final authorized =
        status?.primaryError?.code != 'nas_export_not_authorized';
    final configured = config.isConfigured;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.storage_rounded, color: colors.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      config.displayName,
                      style: TextStyle(
                        color: colors.text,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    StatusPill(
                      label: 'NFS',
                      value: !configured
                          ? _t('未配置', 'not configured')
                          : authorized
                          ? _t('可验证', 'reachable')
                          : _t('未授权', 'blocked'),
                      tone: !configured
                          ? StatusTone.idle
                          : authorized
                          ? StatusTone.good
                          : StatusTone.warn,
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  config.source,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textDim, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_t('挂载点', 'Mount')}: ${config.mountPoint}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          StatusPill(
            label: _t('状态', 'State'),
            value: connected ? _t('已挂载', 'mounted') : _t('待挂载', 'pending'),
            tone: connected ? StatusTone.good : StatusTone.idle,
          ),
        ],
      ),
    );
  }

  String _t(String zh, String en) => copy.language == AppLanguage.zh ? zh : en;
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.copy,
    required this.error,
    required this.robotIp,
    required this.suggestions,
  });

  final AppCopy copy;
  final NasError error;
  final String? robotIp;
  final List<String> suggestions;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.warn.withValues(alpha: 0.12),
        border: Border.all(color: colors.warn.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: colors.warn),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  error.code,
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  error.message,
                  style: TextStyle(color: colors.textDim, height: 1.35),
                ),
                if (error.code == 'nas_export_not_authorized') ...[
                  const SizedBox(height: 8),
                  Text(
                    _authorizationFixText(copy, robotIp, suggestions),
                    style: TextStyle(
                      color: colors.warn,
                      fontWeight: FontWeight.w800,
                    ),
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

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.icon,
    required this.title,
    required this.message,
    this.warn = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final tone = warn ? colors.warn : colors.accent;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        border: Border.all(color: tone.withValues(alpha: 0.42)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: tone),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(color: colors.textDim, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NasTextField extends StatelessWidget {
  const _NasTextField({
    required this.label,
    required this.controller,
    required this.icon,
  });

  final String label;
  final TextEditingController controller;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 18),
      ),
    );
  }
}

class _ReadonlyValue extends StatelessWidget {
  const _ReadonlyValue({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, color: colors.accent, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: colors.textDim,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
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
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.good,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 17, color: good ? colors.good : colors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: colors.textDim, fontSize: 12),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: colors.text,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: colors.text,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(detail, style: TextStyle(color: colors.textDim, fontSize: 12)),
      ],
    );
  }
}

class _HelpItem extends StatelessWidget {
  const _HelpItem({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return SizedBox(
      width: 250,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: colors.accent, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textDim,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepData {
  const _StepData(this.index, this.title, this.detail, this.done);

  final String index;
  final String title;
  final String detail;
  final bool done;
}

String _authorizationHelp(NasStatus? status, AppCopy copy) {
  final robotIp = status?.robotIp;
  final suggestions = status?.suggestedAuthorizations ?? const <String>[];
  final suggestionText = suggestions.isEmpty ? null : suggestions.join(' / ');
  if (copy.language == AppLanguage.zh) {
    if (suggestionText != null) {
      return '当前机器人 IP ${robotIp ?? '未知'}，NAS export 建议授权 $suggestionText。';
    }
    return '当前机器人 IP ${robotIp ?? '未知'}，NAS export 需授权该 IP。';
  }
  if (suggestionText != null) {
    return 'Robot IP ${robotIp ?? 'unknown'} must be allowed by the NAS export; suggested: $suggestionText.';
  }
  return 'Robot IP ${robotIp ?? 'unknown'} must be allowed by the NAS export.';
}

String _authorizationFixText(
  AppCopy copy,
  String? robotIp,
  List<String> suggestions,
) {
  final suggestionText = suggestions.isEmpty ? null : suggestions.join(' / ');
  if (copy.language == AppLanguage.zh) {
    if (suggestionText != null) {
      return '请在 NAS NFS 权限中授权 $suggestionText。';
    }
    return '请在 NAS NFS 权限中授权 ${robotIp ?? '机器人 IP'}。';
  }
  if (suggestionText != null) {
    return 'Authorize $suggestionText in NAS NFS permissions.';
  }
  return 'Authorize ${robotIp ?? 'the robot IP'} in NAS NFS permissions.';
}
