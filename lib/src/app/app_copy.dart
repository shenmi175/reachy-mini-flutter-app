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
    required this.disableMotors,
    required this.reconnectDaemon,
    required this.restartDaemon,
    required this.restartAgent,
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
  final String disableMotors;
  final String reconnectDaemon;
  final String restartDaemon;
  final String restartAgent;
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

class MediaCopy {
  const MediaCopy({
    required this.camera,
    required this.library,
    required this.audio,
    required this.bluetooth,
    required this.manualTraffic,
    required this.webRtcPath,
    required this.webRtcRuntimeUnavailable,
    required this.webRtcRuntimeStatus,
    required this.webRtcRuntimeChecking,
    required this.webRtcRuntimeAvailable,
    required this.webRtcDeferred,
    required this.webRtcConnecting,
    required this.webRtcSignalling,
    required this.webRtcSession,
    required this.webRtcLive,
    required this.webRtcClosed,
    required this.webRtcError,
    required this.webRtcNoProducer,
    required this.webRtcAudio,
    required this.webRtcAudioReady,
    required this.webRtcAudioError,
    required this.audioMode,
    required this.listenOnly,
    required this.pushToTalk,
    required this.headsetConversation,
    required this.pushToTalkHint,
    required this.holdToTalk,
    required this.remoteAudio,
    required this.muteRemoteAudio,
    required this.unmuteRemoteAudio,
    required this.micMuted,
    required this.micLive,
    required this.echoCancellation,
    required this.noiseSuppression,
    required this.autoGain,
    required this.startCameraLive,
    required this.stopCameraLive,
    required this.captureStill,
    required this.cameraSources,
    required this.daemonMediaStatus,
    required this.daemonCameraSpecs,
    required this.signalUrl,
    required this.stats,
    required this.libraryStatus,
    required this.libraryFiles,
    required this.libraryEmpty,
    required this.libraryEmptyDetail,
    required this.libraryDownloadDeferred,
    required this.audioRoutes,
    required this.audioBackend,
    required this.playback,
    required this.outputVolume,
    required this.microphoneVolume,
    required this.bluetoothController,
    required this.pairing,
    required this.connectedDevices,
    required this.knownDevices,
    required this.compatibility,
    required this.readOnlyNotice,
    required this.controlNotice,
    required this.currentVolume,
    required this.volumeNotReported,
    required this.apply,
    required this.setDefaultRoute,
    required this.repairAudio,
    required this.daemonAudioMixer,
    required this.mixerReady,
    required this.mixerRunning,
    required this.mixerUnavailable,
    required this.startBluetoothAudio,
    required this.stopBluetoothAudio,
    required this.refreshBluetoothAudio,
    required this.bluetoothAudioSource,
    required this.speakerSink,
    required this.clearAudioMixer,
    required this.speakerPriority,
    required this.ducking,
    required this.startPairing,
    required this.stopPairing,
    required this.powered,
    required this.off,
    required this.pairingActive,
    required this.pairingIdle,
    required this.connected,
    required this.paired,
    required this.trusted,
    required this.trustDevice,
    required this.connectDevice,
    required this.disconnectDevice,
    required this.forgetDevice,
    required this.deviceActions,
    required this.issues,
    required this.noKnownDevices,
    required this.commandUnavailable,
    required this.blockedDeepStandby,
    required this.refreshMedia,
    required this.noPayload,
  });

  final String camera;
  final String library;
  final String audio;
  final String bluetooth;
  final String manualTraffic;
  final String webRtcPath;
  final String webRtcRuntimeUnavailable;
  final String webRtcRuntimeStatus;
  final String webRtcRuntimeChecking;
  final String webRtcRuntimeAvailable;
  final String webRtcDeferred;
  final String webRtcConnecting;
  final String webRtcSignalling;
  final String webRtcSession;
  final String webRtcLive;
  final String webRtcClosed;
  final String webRtcError;
  final String webRtcNoProducer;
  final String webRtcAudio;
  final String webRtcAudioReady;
  final String webRtcAudioError;
  final String audioMode;
  final String listenOnly;
  final String pushToTalk;
  final String headsetConversation;
  final String pushToTalkHint;
  final String holdToTalk;
  final String remoteAudio;
  final String muteRemoteAudio;
  final String unmuteRemoteAudio;
  final String micMuted;
  final String micLive;
  final String echoCancellation;
  final String noiseSuppression;
  final String autoGain;
  final String startCameraLive;
  final String stopCameraLive;
  final String captureStill;
  final String cameraSources;
  final String daemonMediaStatus;
  final String daemonCameraSpecs;
  final String signalUrl;
  final String stats;
  final String libraryStatus;
  final String libraryFiles;
  final String libraryEmpty;
  final String libraryEmptyDetail;
  final String libraryDownloadDeferred;
  final String audioRoutes;
  final String audioBackend;
  final String playback;
  final String outputVolume;
  final String microphoneVolume;
  final String bluetoothController;
  final String pairing;
  final String connectedDevices;
  final String knownDevices;
  final String compatibility;
  final String readOnlyNotice;
  final String controlNotice;
  final String currentVolume;
  final String volumeNotReported;
  final String apply;
  final String setDefaultRoute;
  final String repairAudio;
  final String daemonAudioMixer;
  final String mixerReady;
  final String mixerRunning;
  final String mixerUnavailable;
  final String startBluetoothAudio;
  final String stopBluetoothAudio;
  final String refreshBluetoothAudio;
  final String bluetoothAudioSource;
  final String speakerSink;
  final String clearAudioMixer;
  final String speakerPriority;
  final String ducking;
  final String startPairing;
  final String stopPairing;
  final String powered;
  final String off;
  final String pairingActive;
  final String pairingIdle;
  final String connected;
  final String paired;
  final String trusted;
  final String trustDevice;
  final String connectDevice;
  final String disconnectDevice;
  final String forgetDevice;
  final String deviceActions;
  final String issues;
  final String noKnownDevices;
  final String commandUnavailable;
  final String blockedDeepStandby;
  final String refreshMedia;
  final String noPayload;
}

class AppCopy {
  const AppCopy({
    required this.language,
    required this.status,
    required this.monitoring,
    required this.diagnostics,
    required this.control,
    required this.media,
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
    required this.recovering,
    required this.degraded,
    required this.staleData,
    required this.recoveryBannerDetail,
    required this.controlsLockedDetail,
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
  final MediaCopy media;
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
  final String recovering;
  final String degraded;
  final String staleData;
  final String recoveryBannerDetail;
  final String controlsLockedDetail;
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
    agentApi: 'Agent 接口',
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
    commandPath: '第 5 阶段命令路径：Control Agent /api/v2/commands。',
    motorControls: '电机控制',
    enableMotors: '启用电机',
    disableMotors: '禁用电机',
    reconnectDaemon: '启动 daemon',
    restartDaemon: '重启 daemon',
    restartAgent: '重启 Agent',
    deepStandby: '深度待机',
    resume: '唤醒机器人',
    blocked: '已锁定',
    resumeBeforeMotorMode: '唤醒机器人后才能切换电机模式',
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
  media: MediaCopy(
    camera: '摄像头',
    library: '媒体库',
    audio: '音频',
    bluetooth: '蓝牙',
    manualTraffic: '视频流量只会在手动点击“启动实时画面”后建立。',
    webRtcPath: 'Control Agent /ws/v2/daemon-webrtc',
    webRtcRuntimeUnavailable: 'Flutter Windows 当前尚未接入 WebRTC 播放运行时。',
    webRtcRuntimeStatus: 'WebRTC 运行时',
    webRtcRuntimeChecking: '正在检查 Flutter WebRTC 运行时',
    webRtcRuntimeAvailable: 'Flutter WebRTC 运行时可用',
    webRtcDeferred: '第 6 阶段先迁移媒体状态和显式入口；真实视频播放拆到第 6B 阶段处理。',
    webRtcConnecting: '正在连接 daemon WebRTC',
    webRtcSignalling: '正在进行 WebRTC 信令',
    webRtcSession: 'WebRTC 会话已请求',
    webRtcLive: 'WebRTC 实时视频已启动',
    webRtcClosed: 'WebRTC 连接已关闭',
    webRtcError: 'WebRTC 视频错误',
    webRtcNoProducer: 'daemon 未上报 WebRTC 视频生产者',
    webRtcAudio: 'WebRTC 双向语音',
    webRtcAudioReady: '麦克风已接入，默认保持静音',
    webRtcAudioError: 'WebRTC 音频错误',
    audioMode: '语音模式',
    listenOnly: '监听模式',
    pushToTalk: '按住说话',
    headsetConversation: '耳机通话',
    pushToTalkHint: '默认只监听；按住说话时才把电脑麦克风发送到 Reachy。',
    holdToTalk: '按住说话',
    remoteAudio: '远端音频',
    muteRemoteAudio: '静音远端',
    unmuteRemoteAudio: '取消静音',
    micMuted: '麦克风静音',
    micLive: '麦克风发送中',
    echoCancellation: '回声消除',
    noiseSuppression: '噪声抑制',
    autoGain: '自动增益',
    startCameraLive: '启动实时画面',
    stopCameraLive: '停止实时画面',
    captureStill: '截图',
    cameraSources: '摄像头源',
    daemonMediaStatus: 'Daemon 媒体状态',
    daemonCameraSpecs: 'Daemon 摄像头规格',
    signalUrl: '信令地址',
    stats: '统计',
    libraryStatus: '媒体库状态',
    libraryFiles: '媒体文件',
    libraryEmpty: '暂无媒体文件',
    libraryEmptyDetail: 'Agent 返回文件列表后会显示在这里；下载和导出留到第 8 阶段桌面桥。',
    libraryDownloadDeferred: '下载/导出需要桌面文件边界，已延后到第 8 阶段。',
    audioRoutes: '音频路由',
    audioBackend: '音频后端',
    playback: '播放',
    outputVolume: '输出音量',
    microphoneVolume: '麦克风音量',
    bluetoothController: '蓝牙控制器',
    pairing: '配对',
    connectedDevices: '已连接设备',
    knownDevices: '已知设备',
    compatibility: '兼容性',
    readOnlyNotice: '本阶段只读展示状态，不执行配对、连接、修复或音频测试动作。',
    controlNotice:
        '本页通过 Control Agent /api/v2/commands 执行明确的音频和蓝牙操作，不直接调用系统命令。',
    currentVolume: '当前音量',
    volumeNotReported: '暂未上报',
    apply: '应用',
    setDefaultRoute: '设为默认路由',
    repairAudio: '修复音频服务',
    daemonAudioMixer: 'Daemon 音频混音器',
    mixerReady: '混音器可用',
    mixerRunning: '混音器运行中',
    mixerUnavailable: '混音器不可用',
    startBluetoothAudio: '启动蓝牙音频源',
    stopBluetoothAudio: '停止蓝牙音频源',
    refreshBluetoothAudio: '刷新蓝牙音频源',
    bluetoothAudioSource: '蓝牙音频源',
    speakerSink: '扬声器输出',
    clearAudioMixer: '清空音频混音器',
    speakerPriority: '扬声器优先级',
    ducking: '语音优先，蓝牙音频已压低',
    startPairing: '开启配对',
    stopPairing: '关闭配对',
    powered: '已开启',
    off: '关闭',
    pairingActive: '配对中',
    pairingIdle: '空闲',
    connected: '已连接',
    paired: '已配对',
    trusted: '已信任',
    trustDevice: '信任',
    connectDevice: '连接',
    disconnectDevice: '断开',
    forgetDevice: '忘记',
    deviceActions: '设备操作',
    issues: '问题',
    noKnownDevices: '暂无已知蓝牙设备',
    commandUnavailable: 'Agent 命令不可用',
    blockedDeepStandby: '深度待机下不可执行此操作',
    refreshMedia: '刷新媒体',
    noPayload: '暂无数据',
  ),
  appTitle: 'Reachy Mini',
  windowsControl: 'Windows 控制台',
  privateNote: '仅限 LAN/VPN。不要公开 8000、8042、8044 或 8443 端口。',
  pollingPaused: '未连接',
  phaseOne: '阶段 1 壳体',
  phaseTwo: '阶段 2 服务',
  phaseThree: '阶段 3 总览',
  refresh: '刷新',
  refreshLocalMessage: '本地刷新已记录。第 1 阶段不请求 Reachy。',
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
  recovering: '恢复中',
  degraded: '部分在线',
  staleData: '旧数据',
  recoveryBannerDetail: '服务正在恢复，页面保留最后一次稳定读数。',
  controlsLockedDetail: '服务恢复中，控制暂不可用',
  unknown: '未知',
  unavailable: '不可用',
  safety: '安全',
  stopAll: '停止全部',
  stopDisabledDetail: '命令服务将在第 5 阶段接入。当前按钮保持可见但禁用。',
  phaseNote: '此页面是第 1 阶段占位。后续阶段会替换为真实数据和控制逻辑。',
  noNetworkTitle: '没有网络请求',
  noNetworkDetail: '当前阶段只搭建 Windows 应用壳、路由和共享组件。',
  servicesReadyTitle: '核心服务已接入',
  servicesReadyDetail: '启动时会读取本地配置，并对 Agent、Daemon、Testbench 做只读探测。',
  eventLogTitle: '事件日志',
  eventLogEmpty: '暂无事件',
  lastProbe: '上次探测',
  lastUpdated: '更新时间',
  placeholderAction: '等待后续阶段',
  overviewSubtitle: '监控 · Flutter Windows 壳体已就绪，真实数据从第 2/3 阶段开始接入。',
  routeSubtitles: {
    DesktopRouteId.overview: '监控 · 总览、状态卡、安全快捷控制',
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
    disableMotors: 'Disable motors',
    reconnectDaemon: 'Start daemon',
    restartDaemon: 'Restart daemon',
    restartAgent: 'Restart Agent',
    deepStandby: 'Deep standby',
    resume: 'Wake robot',
    blocked: 'Blocked',
    resumeBeforeMotorMode: 'Wake robot before changing motor mode',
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
  media: MediaCopy(
    camera: 'Camera',
    library: 'Media Library',
    audio: 'Audio',
    bluetooth: 'Bluetooth',
    manualTraffic: 'Video traffic starts only after an explicit Start action.',
    webRtcPath: 'Control Agent /ws/v2/daemon-webrtc',
    webRtcRuntimeUnavailable:
        'Flutter Windows does not yet have a WebRTC playback runtime wired in.',
    webRtcRuntimeStatus: 'WebRTC runtime',
    webRtcRuntimeChecking: 'Checking Flutter WebRTC runtime',
    webRtcRuntimeAvailable: 'Flutter WebRTC runtime is available',
    webRtcDeferred:
        'Phase 6 migrates media status and the explicit entry point; live video playback is tracked as Phase 6B.',
    webRtcConnecting: 'Connecting to daemon WebRTC',
    webRtcSignalling: 'WebRTC signalling in progress',
    webRtcSession: 'WebRTC session requested',
    webRtcLive: 'WebRTC live video is active',
    webRtcClosed: 'WebRTC connection closed',
    webRtcError: 'WebRTC video error',
    webRtcNoProducer: 'No daemon WebRTC video producer was reported',
    webRtcAudio: 'WebRTC two-way voice',
    webRtcAudioReady: 'Microphone is attached and muted by default',
    webRtcAudioError: 'WebRTC audio error',
    audioMode: 'Voice mode',
    listenOnly: 'Listen only',
    pushToTalk: 'Push to talk',
    headsetConversation: 'Headset call',
    pushToTalkHint:
        'Default mode only listens; hold the talk button to send the PC microphone to Reachy.',
    holdToTalk: 'Hold to talk',
    remoteAudio: 'Remote audio',
    muteRemoteAudio: 'Mute remote',
    unmuteRemoteAudio: 'Unmute remote',
    micMuted: 'Mic muted',
    micLive: 'Mic sending',
    echoCancellation: 'Echo cancellation',
    noiseSuppression: 'Noise suppression',
    autoGain: 'Auto gain',
    startCameraLive: 'Start live',
    stopCameraLive: 'Stop live',
    captureStill: 'Capture still',
    cameraSources: 'Camera sources',
    daemonMediaStatus: 'Daemon media status',
    daemonCameraSpecs: 'Daemon camera specs',
    signalUrl: 'Signal URL',
    stats: 'Stats',
    libraryStatus: 'Library status',
    libraryFiles: 'Media files',
    libraryEmpty: 'No media files',
    libraryEmptyDetail:
        'Files returned by the Agent will appear here. Download/export stays in the Phase 8 desktop bridge.',
    libraryDownloadDeferred:
        'Download/export needs the desktop file boundary and is deferred to Phase 8.',
    audioRoutes: 'Audio routes',
    audioBackend: 'Audio backend',
    playback: 'Playback',
    outputVolume: 'Output volume',
    microphoneVolume: 'Microphone volume',
    bluetoothController: 'Bluetooth controller',
    pairing: 'Pairing',
    connectedDevices: 'Connected devices',
    knownDevices: 'Known devices',
    compatibility: 'Compatibility',
    readOnlyNotice:
        'This phase is read-only: no pairing, connect, repair, or audio test action is executed.',
    controlNotice:
        'This page sends explicit audio and Bluetooth actions through Control Agent /api/v2/commands and does not call host system commands directly.',
    currentVolume: 'Current volume',
    volumeNotReported: 'Not reported yet',
    apply: 'Apply',
    setDefaultRoute: 'Set default route',
    repairAudio: 'Repair audio service',
    daemonAudioMixer: 'Daemon audio mixer',
    mixerReady: 'Mixer ready',
    mixerRunning: 'Mixer running',
    mixerUnavailable: 'Mixer unavailable',
    startBluetoothAudio: 'Start Bluetooth audio',
    stopBluetoothAudio: 'Stop Bluetooth audio',
    refreshBluetoothAudio: 'Refresh Bluetooth audio',
    bluetoothAudioSource: 'Bluetooth audio source',
    speakerSink: 'Speaker sink',
    clearAudioMixer: 'Clear audio mixer',
    speakerPriority: 'Speaker priority',
    ducking: 'Voice priority, Bluetooth audio ducked',
    startPairing: 'Start pairing',
    stopPairing: 'Stop pairing',
    powered: 'Powered',
    off: 'Off',
    pairingActive: 'Pairing active',
    pairingIdle: 'Idle',
    connected: 'Connected',
    paired: 'Paired',
    trusted: 'Trusted',
    trustDevice: 'Trust',
    connectDevice: 'Connect',
    disconnectDevice: 'Disconnect',
    forgetDevice: 'Forget',
    deviceActions: 'Device actions',
    issues: 'Issues',
    noKnownDevices: 'No known Bluetooth devices',
    commandUnavailable: 'Agent commands unavailable',
    blockedDeepStandby: 'This action is blocked in deep standby',
    refreshMedia: 'Refresh media',
    noPayload: 'No payload',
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
  recovering: 'Recovering',
  degraded: 'Degraded',
  staleData: 'Stale data',
  recoveryBannerDetail:
      'Services are recovering; pages keep the last stable readings.',
  controlsLockedDetail: 'Service recovery in progress; controls unavailable',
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
  placeholderAction: 'Waiting for later phase',
  overviewSubtitle:
      'Monitor · Flutter Windows shell is ready; real data starts in Phase 2/3.',
  routeSubtitles: {
    DesktopRouteId.overview: 'Monitor · overview, status cards, safety controls',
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
