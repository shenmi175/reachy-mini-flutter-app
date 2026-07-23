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
    required this.edgeServiceOffline,
    required this.captureMaster,
    required this.captureOnDemand,
    required this.captureDisabled,
    required this.videoIdle,
    required this.videoStarting,
    required this.videoLiveState,
    required this.videoFaulted,
    required this.validatedVideoRequired,
    required this.edgeMediaRuntime,
    required this.currentResolution,
    required this.mediaOperationFailed,
    required this.recentRecording,
    required this.recoveredRecordingUnverified,
    required this.startRecording,
    required this.stopRecording,
    required this.imageSaved,
    required this.recordingStarting,
    required this.recordingStarted,
    required this.recordingEnding,
    required this.recordingEnded,
    required this.recordingSaved,
    required this.recording,
    required this.cameraControl,
    required this.streamSource,
    required this.statusOverview,
    required this.edgeServiceOnline,
    required this.liveVideoVisible,
    required this.liveVideoStopped,
    required this.localVideoRendered,
    required this.recentEvents,
    required this.mediaControlErrors,
    required this.daemonCameraOffline,
    required this.liveKitReadyHint,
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
    required this.edgeOperationBusy,
    required this.bluetoothDeviceNotConnected,
    required this.bluetoothAlreadyRunning,
    required this.bluetoothOfficialPathUnsupported,
    required this.bluetoothDisconnected,
    required this.bluetoothWaitingAudio,
    required this.bluetoothPlaying,
    required this.bluetoothDegraded,
    required this.bluetoothFaulted,
    required this.bluetoothMetricsIdle,
    required this.bluetoothDecoderUnexpected,
    required this.blockedDeepStandby,
    required this.refreshMedia,
    required this.noPayload,
  });

  final String camera;
  final String library;
  final String audio;
  final String bluetooth;
  final String manualTraffic;
  final String edgeServiceOffline;
  final String captureMaster;
  final String captureOnDemand;
  final String captureDisabled;
  final String videoIdle;
  final String videoStarting;
  final String videoLiveState;
  final String videoFaulted;
  final String validatedVideoRequired;
  final String edgeMediaRuntime;
  final String currentResolution;
  final String mediaOperationFailed;
  final String recentRecording;
  final String recoveredRecordingUnverified;
  final String startRecording;
  final String stopRecording;
  final String imageSaved;
  final String recordingStarting;
  final String recordingStarted;
  final String recordingEnding;
  final String recordingEnded;
  final String recordingSaved;
  final String recording;
  final String cameraControl;
  final String streamSource;
  final String statusOverview;
  final String edgeServiceOnline;
  final String liveVideoVisible;
  final String liveVideoStopped;
  final String localVideoRendered;
  final String recentEvents;
  final String mediaControlErrors;
  final String daemonCameraOffline;
  final String liveKitReadyHint;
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
  final String edgeOperationBusy;
  final String bluetoothDeviceNotConnected;
  final String bluetoothAlreadyRunning;
  final String bluetoothOfficialPathUnsupported;
  final String bluetoothDisconnected;
  final String bluetoothWaitingAudio;
  final String bluetoothPlaying;
  final String bluetoothDegraded;
  final String bluetoothFaulted;
  final String bluetoothMetricsIdle;
  final String bluetoothDecoderUnexpected;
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
    required this.settings,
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
    required this.startEdgeService,
    required this.startingEdgeService,
    required this.edgeServiceRecoveryDetail,
    required this.edgeServiceRecoveryUnsupported,
    required this.edgeServiceStarted,
    required this.edgeServiceStartFailed,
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
  final SettingsCopy settings;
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
  final String startEdgeService;
  final String startingEdgeService;
  final String edgeServiceRecoveryDetail;
  final String edgeServiceRecoveryUnsupported;
  final String edgeServiceStarted;
  final String edgeServiceStartFailed;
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

class SettingsCopy {
  const SettingsCopy({
    required this.deviceAndConnection,
    required this.audio,
    required this.motors,
    required this.deviceInfo,
    required this.serviceStatus,
    required this.robotName,
    required this.hardwareId,
    required this.wlanIp,
    required this.version,
    required this.endpoint,
    required this.edge,
    required this.agent,
    required this.daemon,
    required this.state,
    required this.latency,
    required this.observedAt,
    required this.readOnly,
    required this.liveData,
    required this.outputVolume,
    required this.microphoneVolume,
    required this.testSound,
    required this.testingSound,
    required this.testSoundHint,
    required this.volumeApplyHint,
    required this.motorMode,
    required this.enableMotors,
    required this.disableMotors,
    required this.motorSafetyHint,
    required this.motorSelfTest,
    required this.motorSelfTesting,
    required this.motorSelfTestHint,
    required this.stopMotorSelfTest,
    required this.commandBlocked,
    required this.activeApp,
    required this.runningMove,
    required this.controlLock,
    required this.testSoundSuccess,
    required this.connectionChecking,
    required this.connectionConnected,
    required this.connectionDegraded,
    required this.connectionDisconnected,
    required this.connectionFaulted,
    required this.lastConfirmed,
    required this.lastResult,
    required this.backendDisconnectedDiscovery,
    required this.reachyBackendProcesses,
    required this.externalRuntimeProcesses,
    required this.developmentProcesses,
    required this.backendProcessesStopped,
    required this.backendProcessesHint,
    required this.externalProcessesHint,
    required this.developmentProcessesHint,
    required this.noProcesses,
    required this.liveKitServiceRole,
    required this.liveKitRuntimeRole,
    required this.edgeServiceRole,
    required this.edgeRuntimeRole,
    required this.externalRuntimeRole,
    required this.developmentToolRole,
    required this.managedByReachy,
    required this.notManagedByReachy,
    required this.developmentOnly,
  });

  final String deviceAndConnection;
  final String audio;
  final String motors;
  final String deviceInfo;
  final String serviceStatus;
  final String robotName;
  final String hardwareId;
  final String wlanIp;
  final String version;
  final String endpoint;
  final String edge;
  final String agent;
  final String daemon;
  final String state;
  final String latency;
  final String observedAt;
  final String readOnly;
  final String liveData;
  final String outputVolume;
  final String microphoneVolume;
  final String testSound;
  final String testingSound;
  final String testSoundHint;
  final String volumeApplyHint;
  final String motorMode;
  final String enableMotors;
  final String disableMotors;
  final String motorSafetyHint;
  final String motorSelfTest;
  final String motorSelfTesting;
  final String motorSelfTestHint;
  final String stopMotorSelfTest;
  final String commandBlocked;
  final String activeApp;
  final String runningMove;
  final String controlLock;
  final String testSoundSuccess;
  final String connectionChecking;
  final String connectionConnected;
  final String connectionDegraded;
  final String connectionDisconnected;
  final String connectionFaulted;
  final String lastConfirmed;
  final String lastResult;
  final String backendDisconnectedDiscovery;
  final String reachyBackendProcesses;
  final String externalRuntimeProcesses;
  final String developmentProcesses;
  final String backendProcessesStopped;
  final String backendProcessesHint;
  final String externalProcessesHint;
  final String developmentProcessesHint;
  final String noProcesses;
  final String liveKitServiceRole;
  final String liveKitRuntimeRole;
  final String edgeServiceRole;
  final String edgeRuntimeRole;
  final String externalRuntimeRole;
  final String developmentToolRole;
  final String managedByReachy;
  final String notManagedByReachy;
  final String developmentOnly;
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
    edgeServiceOffline: 'Edge 服务未运行',
    captureMaster: '实时视频主开关',
    captureOnDemand: '按需启用；没有观看端时不取流',
    captureDisabled: '已禁用实时取流',
    videoIdle: '实时视频空闲',
    videoStarting: '正在启动实时视频',
    videoLiveState: '实时视频已连接',
    videoFaulted: '实时视频故障',
    validatedVideoRequired: '需要已验证的实时视频画面',
    edgeMediaRuntime: 'Edge 媒体运行时',
    currentResolution: '当前分辨率',
    mediaOperationFailed: '媒体操作失败',
    recentRecording: '最近录制',
    recoveredRecordingUnverified: '已恢复录像 · 来源未验证',
    startRecording: '开始录制',
    stopRecording: '停止录制',
    imageSaved: '已经保存图像',
    recordingStarting: '正在开始录像',
    recordingStarted: '开始录像',
    recordingEnding: '正在结束录像',
    recordingEnded: '结束录像',
    recordingSaved: '录像已保存',
    recording: '录像',
    cameraControl: '摄像头控制',
    streamSource: '流媒体源',
    statusOverview: '状态概览',
    edgeServiceOnline: 'Edge 服务在线',
    liveVideoVisible: '实时视频状态',
    liveVideoStopped: '实时画面已停止',
    localVideoRendered: '本地渲染状态',
    recentEvents: '最近事件',
    mediaControlErrors: '媒体控制与后端错误',
    daemonCameraOffline: 'Reachy daemon 摄像头当前离线',
    liveKitReadyHint: 'LiveKit 已就绪，启动后将等待机器人视频轨道',
    camera: '摄像头',
    library: '媒体库',
    audio: '音频',
    bluetooth: '蓝牙',
    manualTraffic: '视频流量只会在手动点击“启动实时画面”后建立。',
    webRtcPath: 'Edge 原生 LiveKit 视频发布',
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
    webRtcError: '实时视频错误',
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
    controlNotice: '蓝牙播放由 Edge 统一编排；配对和设备管理命令由 Control Agent 执行。',
    currentVolume: '当前音量',
    volumeNotReported: '暂未上报',
    apply: '应用',
    setDefaultRoute: '设为默认路由',
    daemonAudioMixer: '媒体音频诊断',
    mixerReady: '诊断可用',
    mixerRunning: '音频路径运行中',
    mixerUnavailable: '官方音频路径不可用',
    startBluetoothAudio: '启动蓝牙音频源',
    stopBluetoothAudio: '停止蓝牙音频源',
    refreshBluetoothAudio: '刷新蓝牙音频源',
    bluetoothAudioSource: '蓝牙音频源',
    speakerSink: '扬声器输出',
    clearAudioMixer: '清空传入音频',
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
    edgeOperationBusy: 'Edge 媒体操作执行中',
    bluetoothDeviceNotConnected: '没有已连接的蓝牙 A2DP 设备',
    bluetoothAlreadyRunning: '蓝牙音频已在播放',
    bluetoothOfficialPathUnsupported: '官方 daemon 暂不支持纯音频 WebRTC，蓝牙扬声器功能已停用',
    bluetoothDisconnected: '未连接',
    bluetoothWaitingAudio: '等待手机音频',
    bluetoothPlaying: '播放中',
    bluetoothDegraded: '播放质量下降',
    bluetoothFaulted: '蓝牙音频故障',
    bluetoothMetricsIdle: '音频桥未运行',
    bluetoothDecoderUnexpected: '检测到不应运行的视频解码器',
    blockedDeepStandby: '深度待机下不可执行此操作',
    refreshMedia: '刷新媒体',
    noPayload: '暂无数据',
  ),
  settings: SettingsCopy(
    deviceAndConnection: '设备与连接',
    audio: '音频',
    motors: '电机',
    deviceInfo: '机器人信息',
    serviceStatus: '服务状态',
    robotName: '机器人名称',
    hardwareId: '硬件 ID',
    wlanIp: 'WLAN 地址',
    version: '版本',
    endpoint: '只读地址',
    edge: 'Windows Edge',
    agent: 'Control Agent',
    daemon: '官方 daemon',
    state: '状态',
    latency: '延迟',
    observedAt: '更新时间',
    readOnly: '只读',
    liveData: '数据来自 Edge 统一状态，页面不会直连机器人。',
    outputVolume: '机器人扬声器音量',
    microphoneVolume: '机器人麦克风音量',
    testSound: '播放测试声音',
    testingSound: '正在播放测试声音…',
    testSoundHint: 'Edge 会临时协调媒体所有权，并调用官方 daemon 播放测试音。',
    volumeApplyHint: '松开滑块后立即通过官方 daemon 应用。',
    motorMode: '当前电机模式',
    enableMotors: '启用电机',
    disableMotors: '禁用电机',
    motorSafetyHint: '启用会让机器人保持当前位置；请确认机器人周围安全。',
    motorSelfTest: '运行轻量自检',
    motorSelfTesting: '正在运行轻量自检…',
    motorSelfTestHint: '约 6–10 秒：身体、头部和两根天线会依次进行小幅平滑运动，正常结束后恢复原姿态和原电机模式。',
    stopMotorSelfTest: '立即停止并禁用电机',
    commandBlocked: '当前状态不允许执行机器人设置。',
    activeApp: '官方 App 正在占用机器人',
    runningMove: '机器人已有运动正在执行',
    controlLock: '机器人控制锁已被占用',
    testSoundSuccess: '测试声音请求已完成',
    connectionChecking: '检查中',
    connectionConnected: '已连接',
    connectionDegraded: '连接降级',
    connectionDisconnected: '连接断开',
    connectionFaulted: '连接异常',
    lastConfirmed: '上次确认',
    lastResult: '上次结果',
    backendDisconnectedDiscovery: '电脑后端连接断开，启动后可扫描机器人。',
    reachyBackendProcesses: 'Reachy 后端进程',
    externalRuntimeProcesses: '外部运行环境',
    developmentProcesses: '开发工具',
    backendProcessesStopped: 'Reachy 后端进程已全部停止',
    backendProcessesHint: '这些进程由 Reachy 电脑后端启动、停止和管理。',
    externalProcessesHint: 'Docker 与 WSL 独立运行，不受 Reachy 管理，也不代表 Reachy 后端在线。',
    developmentProcessesHint: 'Dart 与 Flutter 工具仅用于开发调试，不受 Reachy 后端操作影响。',
    noProcesses: '没有发现此类进程。',
    liveKitServiceRole: 'LiveKit 服务',
    liveKitRuntimeRole: 'LiveKit 运行时',
    edgeServiceRole: 'Edge 服务',
    edgeRuntimeRole: 'Edge 运行时',
    externalRuntimeRole: '外部运行环境',
    developmentToolRole: '开发工具',
    managedByReachy: 'Reachy 管理',
    notManagedByReachy: '不受 Reachy 管理',
    developmentOnly: '仅用于开发',
  ),
  appTitle: 'Reachy Mini',
  windowsControl: 'Windows 控制台',
  privateNote: '仅限 LAN/VPN。不要公开 8000、8044 或 8443 端口。',
  pollingPaused: '未连接',
  phaseOne: '阶段 1 壳体',
  phaseTwo: '阶段 2 服务',
  phaseThree: '阶段 3 总览',
  refresh: '刷新',
  refreshLocalMessage: '本地刷新已记录。第 1 阶段不请求 Reachy。',
  refreshProbeMessage: '正在重新探测 Reachy 只读状态。',
  startEdgeService: '启动电脑后端',
  startingEdgeService: '正在启动电脑后端',
  edgeServiceRecoveryDetail: '电脑后端由原生 LiveKit 和 Edge 组成；只有全部健康后机器人状态和媒体控制才会启用。',
  edgeServiceRecoveryUnsupported: '当前平台不能控制 Windows 电脑后端。',
  edgeServiceStarted: '电脑后端已开启，正在刷新机器人状态。',
  edgeServiceStartFailed: '电脑后端操作失败',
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
  servicesReadyDetail: '启动时会读取本地配置，并对 Edge、Agent 和 Daemon 做只读探测。',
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
    DesktopRouteId.media: '控制 · 摄像头、实时音频和蓝牙',
    DesktopRouteId.files: '资源 · 本地媒体文件与归档管理',
    DesktopRouteId.apps: '资源 · App 管理',
    DesktopRouteId.nas: '资源 · NAS 配置',
    DesktopRouteId.settings: '系统 · 设备连接、音频和电机设置',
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
    edgeServiceOffline: 'Edge service is not running',
    captureMaster: 'Live capture master switch',
    captureOnDemand: 'On demand; no capture without an active viewer',
    captureDisabled: 'Live capture is disabled',
    videoIdle: 'Live video idle',
    videoStarting: 'Starting live video',
    videoLiveState: 'Live video connected',
    videoFaulted: 'Live video faulted',
    validatedVideoRequired: 'A validated live video frame is required',
    edgeMediaRuntime: 'Edge media runtime',
    currentResolution: 'Current resolution',
    mediaOperationFailed: 'Media operation failed',
    recentRecording: 'Last recording',
    recoveredRecordingUnverified: 'Recovered recording · source unverified',
    startRecording: 'Start recording',
    stopRecording: 'Stop recording',
    imageSaved: 'Image saved',
    recordingStarting: 'Starting recording',
    recordingStarted: 'Recording started',
    recordingEnding: 'Ending recording',
    recordingEnded: 'Recording ended',
    recordingSaved: 'Recording saved',
    recording: 'Recording',
    cameraControl: 'Camera control',
    streamSource: 'Stream source',
    statusOverview: 'Status overview',
    edgeServiceOnline: 'Edge service online',
    liveVideoVisible: 'Live video status',
    liveVideoStopped: 'Live video stopped',
    localVideoRendered: 'Local renderer status',
    recentEvents: 'Recent events',
    mediaControlErrors: 'Media control and backend errors',
    daemonCameraOffline: 'Reachy daemon camera is offline',
    liveKitReadyHint:
        'LiveKit is ready and will wait for the robot video track after start',
    webRtcPath: 'Edge native LiveKit video publishing',
    webRtcRuntimeUnavailable: 'LiveKit preview is unavailable.',
    webRtcRuntimeStatus: 'LiveKit runtime',
    webRtcRuntimeChecking: 'Checking LiveKit runtime',
    webRtcRuntimeAvailable: 'LiveKit runtime is available',
    webRtcDeferred: 'Video starts after you click Start live video.',
    webRtcConnecting: 'Starting Edge media bridge',
    webRtcSignalling: 'Connecting LiveKit room',
    webRtcSession: 'LiveKit room connected',
    webRtcLive: 'LiveKit video is active',
    webRtcClosed: 'LiveKit preview stopped',
    webRtcError: 'LiveKit preview error',
    webRtcNoProducer: 'Edge media bridge did not report video frames',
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
        'Edge orchestrates Bluetooth playback; Control Agent handles pairing and device management commands.',
    currentVolume: 'Current volume',
    volumeNotReported: 'Not reported yet',
    apply: 'Apply',
    setDefaultRoute: 'Set default route',
    daemonAudioMixer: 'Media audio diagnostics',
    mixerReady: 'Diagnostics available',
    mixerRunning: 'Audio path running',
    mixerUnavailable: 'Official audio path unavailable',
    startBluetoothAudio: 'Start Bluetooth audio',
    stopBluetoothAudio: 'Stop Bluetooth audio',
    refreshBluetoothAudio: 'Refresh Bluetooth audio',
    bluetoothAudioSource: 'Bluetooth audio source',
    speakerSink: 'Speaker sink',
    clearAudioMixer: 'Clear incoming audio',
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
    edgeOperationBusy: 'Edge media operation in progress',
    bluetoothDeviceNotConnected: 'No connected Bluetooth A2DP device',
    bluetoothAlreadyRunning: 'Bluetooth audio is already playing',
    bluetoothOfficialPathUnsupported:
        'The official daemon does not yet support audio-only WebRTC; Bluetooth speaker playback is disabled',
    bluetoothDisconnected: 'Disconnected',
    bluetoothWaitingAudio: 'Waiting for phone audio',
    bluetoothPlaying: 'Playing',
    bluetoothDegraded: 'Playback degraded',
    bluetoothFaulted: 'Bluetooth audio faulted',
    bluetoothMetricsIdle: 'Audio bridge is idle',
    bluetoothDecoderUnexpected: 'Unexpected video decoder detected',
    blockedDeepStandby: 'This action is blocked in deep standby',
    refreshMedia: 'Refresh media',
    noPayload: 'No payload',
  ),
  settings: SettingsCopy(
    deviceAndConnection: 'Device & connection',
    audio: 'Audio',
    motors: 'Motors',
    deviceInfo: 'Robot information',
    serviceStatus: 'Service status',
    robotName: 'Robot name',
    hardwareId: 'Hardware ID',
    wlanIp: 'WLAN address',
    version: 'Version',
    endpoint: 'Read-only endpoint',
    edge: 'Windows Edge',
    agent: 'Control Agent',
    daemon: 'Official daemon',
    state: 'State',
    latency: 'Latency',
    observedAt: 'Observed at',
    readOnly: 'Read only',
    liveData:
        'Data comes from the Edge unified status; this page never connects to the robot directly.',
    outputVolume: 'Robot speaker volume',
    microphoneVolume: 'Robot microphone volume',
    testSound: 'Play test sound',
    testingSound: 'Playing test sound…',
    testSoundHint:
        'Edge temporarily coordinates media ownership, then asks the official daemon to play the test sound.',
    volumeApplyHint:
        'Applied through the official daemon when the slider is released.',
    motorMode: 'Current motor mode',
    enableMotors: 'Enable motors',
    disableMotors: 'Disable motors',
    motorSafetyHint:
        'Enabling holds the current pose. Make sure the robot has clear space.',
    motorSelfTest: 'Run gentle self-test',
    motorSelfTesting: 'Running gentle self-test…',
    motorSelfTestHint:
        'About 6–10 seconds: the body, head, and both antennas move gently in sequence. Normal completion restores the original pose and motor mode.',
    stopMotorSelfTest: 'Stop now and disable motors',
    commandBlocked: 'Robot settings are blocked by the current runtime state.',
    activeApp: 'An official app currently owns the robot',
    runningMove: 'Another robot move is already running',
    controlLock: 'The robot control lock is occupied',
    testSoundSuccess: 'Test sound request completed',
    connectionChecking: 'Checking',
    connectionConnected: 'Connected',
    connectionDegraded: 'Connection degraded',
    connectionDisconnected: 'Connection disconnected',
    connectionFaulted: 'Connection fault',
    lastConfirmed: 'Last confirmed',
    lastResult: 'Previous result',
    backendDisconnectedDiscovery:
        'The computer backend is disconnected. Start it to scan for robots.',
    reachyBackendProcesses: 'Reachy backend processes',
    externalRuntimeProcesses: 'External runtime environment',
    developmentProcesses: 'Development tools',
    backendProcessesStopped: 'All Reachy backend processes are stopped',
    backendProcessesHint:
        'These processes are started, stopped, and managed by the Reachy computer backend.',
    externalProcessesHint:
        'Docker and WSL run independently. Reachy does not manage them, and their presence does not mean the backend is online.',
    developmentProcessesHint:
        'Dart and Flutter tools are for development only and are not affected by backend operations.',
    noProcesses: 'No processes in this group were found.',
    liveKitServiceRole: 'LiveKit service',
    liveKitRuntimeRole: 'LiveKit runtime',
    edgeServiceRole: 'Edge service',
    edgeRuntimeRole: 'Edge runtime',
    externalRuntimeRole: 'External runtime',
    developmentToolRole: 'Development tool',
    managedByReachy: 'Managed by Reachy',
    notManagedByReachy: 'Not managed by Reachy',
    developmentOnly: 'Development only',
  ),
  appTitle: 'Reachy Mini',
  windowsControl: 'Windows console',
  privateNote:
      'LAN/VPN only. Do not expose ports 8000, 8044, or 8443 publicly.',
  pollingPaused: 'Disconnected',
  phaseOne: 'Phase 1 shell',
  phaseTwo: 'Phase 2 services',
  phaseThree: 'Phase 3 overview',
  refresh: 'Refresh',
  refreshLocalMessage:
      'Local refresh recorded. Phase 1 does not request Reachy.',
  refreshProbeMessage: 'Refreshing read-only Reachy probe.',
  startEdgeService: 'Start computer backend',
  startingEdgeService: 'Starting computer backend',
  edgeServiceRecoveryDetail:
      'The computer backend includes native LiveKit and Edge. Robot status and media controls are enabled only when both components are healthy.',
  edgeServiceRecoveryUnsupported:
      'This platform cannot control the Windows computer backend.',
  edgeServiceStarted:
      'The computer backend is online. Refreshing robot status.',
  edgeServiceStartFailed: 'Computer backend operation failed',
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
      'Startup loads local config and probes Edge, Agent, and Daemon with read-only requests.',
  eventLogTitle: 'Event log',
  eventLogEmpty: 'No events yet',
  lastProbe: 'Last probe',
  lastUpdated: 'Updated',
  placeholderAction: 'Waiting for later phase',
  overviewSubtitle:
      'Monitor · Flutter Windows shell is ready; real data starts in Phase 2/3.',
  routeSubtitles: {
    DesktopRouteId.overview:
        'Monitor · overview, status cards, safety controls',
    DesktopRouteId.trends: 'Monitor · trend charts and live samples',
    DesktopRouteId.diagnostics: 'Monitor · diagnostics and endpoint checks',
    DesktopRouteId.motors: 'Control · motors and runtime state',
    DesktopRouteId.moves: 'Control · move library and playback controls',
    DesktopRouteId.media: 'Control · camera, live audio, and Bluetooth',
    DesktopRouteId.files: 'Resources · local media files and archives',
    DesktopRouteId.apps: 'Resources · app manager',
    DesktopRouteId.nas: 'Resources · NAS setup',
    DesktopRouteId.settings: 'System · device, audio, and motor settings',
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
