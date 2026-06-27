import 'route_registry.dart';

enum AppLanguage {
  zh,
  en;

  AppLanguage get next =>
      this == AppLanguage.zh ? AppLanguage.en : AppLanguage.zh;
}

class StatusCopy {
  const StatusCopy({
    required this.connection,
    required this.agentApi,
    required this.liveStream,
    required this.runtime,
    required this.live,
    required this.pollingFallback,
    required this.waitingLiveFrame,
    required this.apiOffline,
    required this.apiDegraded,
    required this.commandReady,
    required this.commandRunning,
    required this.lastCommand,
    required this.completed,
    required this.ready,
  });

  final String connection;
  final String agentApi;
  final String liveStream;
  final String runtime;
  final String live;
  final String pollingFallback;
  final String waitingLiveFrame;
  final String apiOffline;
  final String apiDegraded;
  final String commandReady;
  final String commandRunning;
  final String lastCommand;
  final String completed;
  final String ready;
}

class MonitoringCopy {
  const MonitoringCopy({
    required this.systemOverview,
    required this.diskNas,
    required this.networkWifi,
    required this.processes,
    required this.systemTrends,
    required this.motionLatency,
    required this.coreLoad,
    required this.diskIo,
    required this.networkTraffic,
    required this.recentSamples,
    required this.waitingSamples,
    required this.waitingSamplesDetail,
    required this.cpu,
    required this.memory,
    required this.disk,
    required this.latency,
    required this.signal,
    required this.read,
    required this.write,
    required this.rx,
    required this.tx,
    required this.mount,
    required this.totalUsed,
    required this.notProvided,
    required this.processAnalysis,
    required this.processAnalysisSubtitle,
    required this.processCount,
    required this.topCpuProcess,
    required this.topMemoryProcess,
    required this.processDataSource,
    required this.searchProcess,
    required this.searchProcessPlaceholder,
    required this.sortBy,
    required this.processDetail,
    required this.noProcessRows,
    required this.noProcessSelected,
    required this.processReadOnlyNote,
  });

  final String systemOverview;
  final String diskNas;
  final String networkWifi;
  final String processes;
  final String systemTrends;
  final String motionLatency;
  final String coreLoad;
  final String diskIo;
  final String networkTraffic;
  final String recentSamples;
  final String waitingSamples;
  final String waitingSamplesDetail;
  final String cpu;
  final String memory;
  final String disk;
  final String latency;
  final String signal;
  final String read;
  final String write;
  final String rx;
  final String tx;
  final String mount;
  final String totalUsed;
  final String notProvided;
  final String processAnalysis;
  final String processAnalysisSubtitle;
  final String processCount;
  final String topCpuProcess;
  final String topMemoryProcess;
  final String processDataSource;
  final String searchProcess;
  final String searchProcessPlaceholder;
  final String sortBy;
  final String processDetail;
  final String noProcessRows;
  final String noProcessSelected;
  final String processReadOnlyNote;
}

class DiagnosticsCopy {
  const DiagnosticsCopy({
    required this.health,
    required this.interfaces,
    required this.rawData,
    required this.logs,
    required this.endpointChecklist,
    required this.controlAgentModules,
    required this.rawPayload,
    required this.mediaInventory,
    required this.copyLogs,
    required this.exportLogs,
    required this.clearLogs,
    required this.logTotal,
    required this.logInfo,
    required this.logWarn,
    required this.logError,
    required this.logVisible,
    required this.logLevel,
    required this.logAll,
    required this.logSearch,
    required this.logSearchPlaceholder,
    required this.noEvents,
    required this.noPayload,
    required this.copied,
    required this.exported,
  });

  final String health;
  final String interfaces;
  final String rawData;
  final String logs;
  final String endpointChecklist;
  final String controlAgentModules;
  final String rawPayload;
  final String mediaInventory;
  final String copyLogs;
  final String exportLogs;
  final String clearLogs;
  final String logTotal;
  final String logInfo;
  final String logWarn;
  final String logError;
  final String logVisible;
  final String logLevel;
  final String logAll;
  final String logSearch;
  final String logSearchPlaceholder;
  final String noEvents;
  final String noPayload;
  final String copied;
  final String exported;
}

class ControlCopy {
  const ControlCopy({
    required this.commandPath,
    required this.motorControls,
    required this.enableMotors,
    required this.gravityCompensation,
    required this.disableMotors,
    required this.reconnectDaemon,
    required this.deepStandby,
    required this.resume,
    required this.blocked,
    required this.resumeBeforeMotorMode,
    required this.noMotorTelemetry,
    required this.noMotorTelemetryDetail,
    required this.motorRuntime,
    required this.name,
    required this.position,
    required this.target,
    required this.temperature,
    required this.voltage,
    required this.mode,
    required this.state,
    required this.stiffness,
    required this.raw,
  });

  final String commandPath;
  final String motorControls;
  final String enableMotors;
  final String gravityCompensation;
  final String disableMotors;
  final String reconnectDaemon;
  final String deepStandby;
  final String resume;
  final String blocked;
  final String resumeBeforeMotorMode;
  final String noMotorTelemetry;
  final String noMotorTelemetryDetail;
  final String motorRuntime;
  final String name;
  final String position;
  final String target;
  final String temperature;
  final String voltage;
  final String mode;
  final String state;
  final String stiffness;
  final String raw;
}

class AppCopy {
  const AppCopy({
    required this.language,
    required this.status,
    required this.monitoring,
    required this.diagnostics,
    required this.control,
    required this.appTitle,
    required this.windowsControl,
    required this.privateNote,
    required this.pollingPaused,
    required this.phaseOne,
    required this.phaseTwo,
    required this.phaseThree,
    required this.refresh,
    required this.refreshLocalMessage,
    required this.refreshProbeMessage,
    required this.themeLight,
    required this.themeDark,
    required this.languageToggle,
    required this.collapseSidebar,
    required this.expandSidebar,
    required this.liveStateLabel,
    required this.offline,
    required this.online,
    required this.probing,
    required this.degraded,
    required this.unknown,
    required this.unavailable,
    required this.safety,
    required this.stopAll,
    required this.stopDisabledDetail,
    required this.phaseNote,
    required this.noNetworkTitle,
    required this.noNetworkDetail,
    required this.servicesReadyTitle,
    required this.servicesReadyDetail,
    required this.eventLogTitle,
    required this.eventLogEmpty,
    required this.lastProbe,
    required this.lastUpdated,
    required this.dashboardReadyTitle,
    required this.dashboardReadyDetail,
    required this.placeholderAction,
    required this.overviewSubtitle,
    required this.routeSubtitles,
    required this.groupLabels,
  });

  final AppLanguage language;
  final StatusCopy status;
  final MonitoringCopy monitoring;
  final DiagnosticsCopy diagnostics;
  final ControlCopy control;
  final String appTitle;
  final String windowsControl;
  final String privateNote;
  final String pollingPaused;
  final String phaseOne;
  final String phaseTwo;
  final String phaseThree;
  final String refresh;
  final String refreshLocalMessage;
  final String refreshProbeMessage;
  final String themeLight;
  final String themeDark;
  final String languageToggle;
  final String collapseSidebar;
  final String expandSidebar;
  final String liveStateLabel;
  final String offline;
  final String online;
  final String probing;
  final String degraded;
  final String unknown;
  final String unavailable;
  final String safety;
  final String stopAll;
  final String stopDisabledDetail;
  final String phaseNote;
  final String noNetworkTitle;
  final String noNetworkDetail;
  final String servicesReadyTitle;
  final String servicesReadyDetail;
  final String eventLogTitle;
  final String eventLogEmpty;
  final String lastProbe;
  final String lastUpdated;
  final String dashboardReadyTitle;
  final String dashboardReadyDetail;
  final String placeholderAction;
  final String overviewSubtitle;
  final Map<DesktopRouteId, String> routeSubtitles;
  final Map<DesktopRouteGroup, String> groupLabels;

  String routeLabel(DesktopRouteDefinition route) {
    return language == AppLanguage.zh ? route.zhLabel : route.enLabel;
  }

  String groupLabel(DesktopRouteGroup group) {
    return groupLabels[group] ?? group.name;
  }
}

const appCopyZh = AppCopy(
  language: AppLanguage.zh,
  status: StatusCopy(
    connection: '连接状态',
    agentApi: 'Agent API',
    liveStream: '实时流',
    runtime: '运行态',
    live: '实时',
    pollingFallback: '轮询备用',
    waitingLiveFrame: '等待实时帧',
    apiOffline: 'API 离线',
    apiDegraded: 'API 部分在线',
    commandReady: '命令就绪',
    commandRunning: '命令执行中',
    lastCommand: '上次命令',
    completed: '已完成',
    ready: '就绪',
  ),
  monitoring: MonitoringCopy(
    systemOverview: '系统概览',
    diskNas: '磁盘与 NAS',
    networkWifi: '网络与 WiFi',
    processes: '进程',
    systemTrends: '系统趋势',
    motionLatency: '运动与延迟',
    coreLoad: 'CPU 核心负载',
    diskIo: '磁盘 IO',
    networkTraffic: '网络流量',
    recentSamples: '最近样本',
    waitingSamples: '等待实时样本',
    waitingSamplesDetail: 'WebSocket 实时帧或 snapshot 备用样本会显示在这里。',
    cpu: 'CPU',
    memory: '内存',
    disk: '磁盘',
    latency: '延迟',
    signal: '信号',
    read: '读取',
    write: '写入',
    rx: '接收',
    tx: '发送',
    mount: '挂载点',
    totalUsed: '已用 / 总量',
    notProvided: '未提供',
    processAnalysis: '进程分析',
    processAnalysisSubtitle: '按进程查看 CPU 和内存占用，类似任务管理器的只读视图。',
    processCount: '进程数',
    topCpuProcess: 'CPU 最高进程',
    topMemoryProcess: '内存最高进程',
    processDataSource: '数据来源',
    searchProcess: '搜索进程',
    searchProcessPlaceholder: '按 PID、名称、用户或命令搜索',
    sortBy: '排序',
    processDetail: '进程详情',
    noProcessRows: '没有匹配的进程。',
    noProcessSelected: '选择一个进程查看详情。',
    processReadOnlyNote: '这里仅做只读诊断，不会结束或重启系统进程。',
  ),
  diagnostics: DiagnosticsCopy(
    health: '状态',
    interfaces: '接口',
    rawData: '原始数据',
    logs: '日志',
    endpointChecklist: '接口检查',
    controlAgentModules: 'Control Agent 模块',
    rawPayload: '原始载荷',
    mediaInventory: '媒体清单',
    copyLogs: '复制日志',
    exportLogs: '导出日志',
    clearLogs: '清空',
    logTotal: '总数',
    logInfo: '信息',
    logWarn: '警告',
    logError: '错误',
    logVisible: '可见',
    logLevel: '等级',
    logAll: '全部',
    logSearch: '搜索',
    logSearchPlaceholder: '按消息或标签搜索',
    noEvents: '暂无事件',
    noPayload: '暂无载荷',
    copied: '已复制到剪贴板',
    exported: '日志已导出',
  ),
  control: ControlCopy(
    commandPath: 'Phase 5 命令路径：Control Agent /api/v2/commands。',
    motorControls: '电机控制',
    enableMotors: '启用电机',
    gravityCompensation: '重力补偿',
    disableMotors: '禁用电机',
    reconnectDaemon: '重连 daemon',
    deepStandby: '深度待机',
    resume: '恢复',
    blocked: '已锁定',
    resumeBeforeMotorMode: '恢复后才能切换电机模式',
    noMotorTelemetry: '暂无电机遥测',
    noMotorTelemetryDetail: '实时机器人帧或 snapshot 备用数据暴露关节后，电机行会显示在这里。',
    motorRuntime: '电机运行状态',
    name: '名称',
    position: '位置',
    target: '目标',
    temperature: '温度',
    voltage: '电压',
    mode: '模式',
    state: '状态',
    stiffness: '刚性',
    raw: '原始',
  ),
  appTitle: 'Reachy Mini',
  windowsControl: 'Windows 控制台',
  privateNote: '仅限 LAN/VPN。不要公开 8000、8042、8044 或 8443 端口。',
  pollingPaused: '未连接',
  phaseOne: 'Phase 1 壳体',
  phaseTwo: 'Phase 2 服务',
  phaseThree: 'Phase 3 总览',
  refresh: '刷新',
  refreshLocalMessage: '本地刷新已记录。Phase 1 不请求 Reachy。',
  refreshProbeMessage: '正在重新探测 Reachy 只读状态。',
  themeLight: '切换到亮色主题',
  themeDark: '切换到暗色主题',
  languageToggle: '切换语言',
  collapseSidebar: '隐藏菜单',
  expandSidebar: '显示菜单',
  liveStateLabel: '实时状态',
  offline: '离线',
  online: '在线',
  probing: '探测中',
  degraded: '部分在线',
  unknown: '未知',
  unavailable: '不可用',
  safety: '安全',
  stopAll: 'Stop',
  stopDisabledDetail: '命令服务将在 Phase 5 接入。当前按钮保持可见但禁用。',
  phaseNote: '此页面是 Phase 1 占位。后续阶段会替换为真实数据和控制逻辑。',
  noNetworkTitle: '没有网络请求',
  noNetworkDetail: '当前阶段只搭建 Windows 应用壳、路由和共享组件。',
  servicesReadyTitle: '核心服务已接入',
  servicesReadyDetail: '启动时会读取本地配置，并对 Agent、Daemon、Testbench 做只读探测。',
  eventLogTitle: '事件日志',
  eventLogEmpty: '暂无事件',
  lastProbe: '上次探测',
  lastUpdated: '更新时间',
  dashboardReadyTitle: '总览轮询已接入',
  dashboardReadyDetail: '当前页面通过 Control Agent snapshot 做只读健康轮询，不发送控制命令。',
  placeholderAction: '等待后续阶段',
  overviewSubtitle: '监控 · Flutter Windows 壳体已就绪，真实数据从 Phase 2/3 开始接入。',
  routeSubtitles: {
    DesktopRouteId.overview: '监控 · 总览、状态卡、安全入口',
    DesktopRouteId.trends: '监控 · 趋势图与实时样本',
    DesktopRouteId.diagnostics: '监控 · 诊断和端点检查',
    DesktopRouteId.motors: '控制 · 电机和运行状态',
    DesktopRouteId.moves: '控制 · 动作库和播放控制',
    DesktopRouteId.media: '控制 · 摄像头、媒体库、音频和蓝牙',
    DesktopRouteId.files: '资源 · 远程文件浏览',
    DesktopRouteId.apps: '资源 · App 管理',
    DesktopRouteId.nas: '资源 · NAS 配置',
    DesktopRouteId.settings: '系统 · 连接、主题和桌面设置',
  },
  groupLabels: {
    DesktopRouteGroup.monitor: '监控',
    DesktopRouteGroup.control: '控制',
    DesktopRouteGroup.resources: '资源',
    DesktopRouteGroup.system: '系统',
  },
);

const appCopyEn = AppCopy(
  language: AppLanguage.en,
  status: StatusCopy(
    connection: 'Connection',
    agentApi: 'Agent API',
    liveStream: 'Live stream',
    runtime: 'Runtime',
    live: 'Live',
    pollingFallback: 'Polling fallback',
    waitingLiveFrame: 'Waiting for live frame',
    apiOffline: 'API offline',
    apiDegraded: 'API degraded',
    commandReady: 'Commands ready',
    commandRunning: 'Command running',
    lastCommand: 'Last command',
    completed: 'completed',
    ready: 'ready',
  ),
  monitoring: MonitoringCopy(
    systemOverview: 'System overview',
    diskNas: 'Disk & NAS',
    networkWifi: 'Network & WiFi',
    processes: 'Processes',
    systemTrends: 'System trends',
    motionLatency: 'Motion and latency',
    coreLoad: 'CPU core load',
    diskIo: 'Disk IO',
    networkTraffic: 'Network traffic',
    recentSamples: 'Recent samples',
    waitingSamples: 'Waiting for live samples',
    waitingSamplesDetail:
        'WebSocket live frames or snapshot fallback samples will appear here.',
    cpu: 'CPU',
    memory: 'Memory',
    disk: 'Disk',
    latency: 'Latency',
    signal: 'Signal',
    read: 'Read',
    write: 'Write',
    rx: 'RX',
    tx: 'TX',
    mount: 'Mount',
    totalUsed: 'Used / total',
    notProvided: 'Not provided',
    processAnalysis: 'Process analysis',
    processAnalysisSubtitle:
        'Task-manager style read-only view for CPU and memory usage by process.',
    processCount: 'Processes',
    topCpuProcess: 'Top CPU process',
    topMemoryProcess: 'Top memory process',
    processDataSource: 'Source',
    searchProcess: 'Search process',
    searchProcessPlaceholder: 'Search by PID, name, user, or command',
    sortBy: 'Sort by',
    processDetail: 'Process detail',
    noProcessRows: 'No matching processes.',
    noProcessSelected: 'Select a process to inspect details.',
    processReadOnlyNote:
        'Read-only diagnostics only. This dashboard does not kill or restart host processes.',
  ),
  diagnostics: DiagnosticsCopy(
    health: 'Status',
    interfaces: 'Interfaces',
    rawData: 'Raw data',
    logs: 'Logs',
    endpointChecklist: 'Endpoint checklist',
    controlAgentModules: 'Control Agent modules',
    rawPayload: 'Raw payload',
    mediaInventory: 'Media inventory',
    copyLogs: 'Copy logs',
    exportLogs: 'Export logs',
    clearLogs: 'Clear',
    logTotal: 'Total',
    logInfo: 'Info',
    logWarn: 'Warn',
    logError: 'Error',
    logVisible: 'Visible',
    logLevel: 'Level',
    logAll: 'All',
    logSearch: 'Search',
    logSearchPlaceholder: 'Search by message or tag',
    noEvents: 'No events',
    noPayload: 'No payload',
    copied: 'Copied to clipboard',
    exported: 'Logs exported',
  ),
  control: ControlCopy(
    commandPath: 'Phase 5 command path: Control Agent /api/v2/commands.',
    motorControls: 'Motor controls',
    enableMotors: 'Enable motors',
    gravityCompensation: 'Gravity compensation',
    disableMotors: 'Disable motors',
    reconnectDaemon: 'Reconnect daemon',
    deepStandby: 'Deep standby',
    resume: 'Resume',
    blocked: 'Blocked',
    resumeBeforeMotorMode: 'Resume before changing motor mode',
    noMotorTelemetry: 'No motor telemetry',
    noMotorTelemetryDetail:
        'Motor rows will appear when live robot frames or snapshot fallback expose joint data.',
    motorRuntime: 'Motor runtime',
    name: 'Name',
    position: 'Position',
    target: 'Target',
    temperature: 'Temp',
    voltage: 'Voltage',
    mode: 'Mode',
    state: 'State',
    stiffness: 'Stiffness',
    raw: 'Raw',
  ),
  appTitle: 'Reachy Mini',
  windowsControl: 'Windows console',
  privateNote:
      'LAN/VPN only. Do not expose ports 8000, 8042, 8044, or 8443 publicly.',
  pollingPaused: 'Disconnected',
  phaseOne: 'Phase 1 shell',
  phaseTwo: 'Phase 2 services',
  phaseThree: 'Phase 3 overview',
  refresh: 'Refresh',
  refreshLocalMessage:
      'Local refresh recorded. Phase 1 does not request Reachy.',
  refreshProbeMessage: 'Refreshing read-only Reachy probe.',
  themeLight: 'Switch to light theme',
  themeDark: 'Switch to dark theme',
  languageToggle: 'Switch language',
  collapseSidebar: 'Hide menu',
  expandSidebar: 'Show menu',
  liveStateLabel: 'Live state',
  offline: 'Offline',
  online: 'Online',
  probing: 'Probing',
  degraded: 'Degraded',
  unknown: 'Unknown',
  unavailable: 'Unavailable',
  safety: 'Safety',
  stopAll: 'Stop',
  stopDisabledDetail:
      'Command service arrives in Phase 5. The safety action stays visible but disabled.',
  phaseNote:
      'This page is a Phase 1 placeholder. Later phases will replace it with real data and controls.',
  noNetworkTitle: 'No network requests',
  noNetworkDetail:
      'This phase only builds the Windows shell, routes, and shared components.',
  servicesReadyTitle: 'Core services are connected',
  servicesReadyDetail:
      'Startup loads local config and probes Agent, Daemon, and Testbench with read-only requests.',
  eventLogTitle: 'Event log',
  eventLogEmpty: 'No events yet',
  lastProbe: 'Last probe',
  lastUpdated: 'Updated',
  dashboardReadyTitle: 'Overview polling is connected',
  dashboardReadyDetail:
      'This page uses read-only Control Agent snapshots for health polling and sends no control commands.',
  placeholderAction: 'Waiting for later phase',
  overviewSubtitle:
      'Monitor · Flutter Windows shell is ready; real data starts in Phase 2/3.',
  routeSubtitles: {
    DesktopRouteId.overview: 'Monitor · overview, status cards, safety entry',
    DesktopRouteId.trends: 'Monitor · trend charts and live samples',
    DesktopRouteId.diagnostics: 'Monitor · diagnostics and endpoint checks',
    DesktopRouteId.motors: 'Control · motors and runtime state',
    DesktopRouteId.moves: 'Control · move library and playback controls',
    DesktopRouteId.media:
        'Control · camera, media library, audio, and Bluetooth',
    DesktopRouteId.files: 'Resources · remote file browser',
    DesktopRouteId.apps: 'Resources · app manager',
    DesktopRouteId.nas: 'Resources · NAS setup',
    DesktopRouteId.settings: 'System · connection, theme, and desktop settings',
  },
  groupLabels: {
    DesktopRouteGroup.monitor: 'Monitor',
    DesktopRouteGroup.control: 'Control',
    DesktopRouteGroup.resources: 'Resources',
    DesktopRouteGroup.system: 'System',
  },
);

AppCopy copyForLanguage(AppLanguage language) {
  return language == AppLanguage.zh ? appCopyZh : appCopyEn;
}
