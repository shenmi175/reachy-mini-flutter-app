import 'endpoint_spec.dart';

abstract final class AgentEndpoints {
  static const health = '/api/v2/health';
  static const snapshot = '/api/v2/snapshot';
  static const modules = '/api/v2/modules';
  static const metricsCatalog = '/api/v2/metrics/catalog';
  static const metricsSummary = '/api/v2/metrics/summary';
  static const metricsRecent = '/api/v2/metrics/recent';
  static const commands = '/api/v2/commands';
  static const cameras = '/api/v2/cameras';
  static const mediaLibraryStatus = '/api/v2/media/library/status';
  static const mediaLibraryFiles = '/api/v2/media/library/files?limit=100';
  static const mediaCameraCapture = '/api/v2/media/camera/captures';
  static const mediaCameraFrame = '/api/v2/media/camera/frame';
  static const mediaRecordingsStart = '/api/v2/media/recordings/start';
  static const mediaRecordingsStop = '/api/v2/media/recordings/stop';
  static const mediaRecordingsStatus = '/api/v2/media/recordings/status';
  static const mediaStreamQuality = '/api/v2/media/stream-quality';
  static const nasConfig = '/api/v2/nas/config';
  static const nasStatus = '/api/v2/nas/status';
  static const nasDiscover = '/api/v2/nas/discover';
  static const nasMount = '/api/v2/nas/mount';
  static const nasUnmount = '/api/v2/nas/unmount';
  static const nasTest = '/api/v2/nas/test';
  static const moves = '/api/v2/moves';
  static const bluetoothStatus = '/api/v2/bluetooth/status';
  static const bluetoothDevices = '/api/v2/bluetooth/devices';
  static const audioRoutes = '/api/v2/audio/routes';
  static const audioDiagnostics = '/api/v2/audio/diagnostics';
  static const wsLive = '/ws/v2/live';
  static const wsDaemonWebrtc = '/ws/v2/daemon-webrtc';

  static String operationStatus(String operationId) {
    return '/api/v2/operations/${Uri.encodeComponent(operationId)}';
  }

  static String mediaLibraryThumbnail(String fileId) {
    return '/api/v2/media/library/files/${Uri.encodeComponent(fileId)}/thumbnail';
  }

  static String mediaLibraryArchive(String fileId) {
    return '/api/v2/media/library/files/${Uri.encodeComponent(fileId)}/archive';
  }

  static String mediaLibraryDelete(String fileId) {
    return '/api/v2/media/library/files/${Uri.encodeComponent(fileId)}';
  }
}

const agentReadEndpoints = <EndpointSpec>[
  EndpointSpec(
    id: 'agent.health',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.health,
    label: 'Control agent health',
    group: 'Agent',
    risk: EndpointRisk.read,
    poll: PollKind.core,
  ),
  EndpointSpec(
    id: 'agent.snapshot',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.snapshot,
    label: 'Control agent snapshot',
    group: 'Agent',
    risk: EndpointRisk.read,
    poll: PollKind.core,
  ),
  EndpointSpec(
    id: 'agent.modules',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.modules,
    label: 'Control agent modules',
    group: 'Agent',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
  ),
  EndpointSpec(
    id: 'agent.cameras',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.cameras,
    label: 'Camera catalog',
    group: 'Agent',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
  ),
  EndpointSpec(
    id: 'agent.media_library_status',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.mediaLibraryStatus,
    label: 'Media library status',
    group: 'Media',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.media_library_files',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.mediaLibraryFiles,
    label: 'Media library files',
    group: 'Media',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.media_camera_capture',
    source: EndpointSource.agent,
    method: HttpVerb.post,
    path: AgentEndpoints.mediaCameraCapture,
    label: 'Media camera capture',
    group: 'Media',
    risk: EndpointRisk.control,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.media_recordings_start',
    source: EndpointSource.agent,
    method: HttpVerb.post,
    path: AgentEndpoints.mediaRecordingsStart,
    label: 'Media recording start',
    group: 'Media',
    risk: EndpointRisk.control,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.media_recordings_stop',
    source: EndpointSource.agent,
    method: HttpVerb.post,
    path: AgentEndpoints.mediaRecordingsStop,
    label: 'Media recording stop',
    group: 'Media',
    risk: EndpointRisk.control,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.media_recordings_status',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.mediaRecordingsStatus,
    label: 'Media recording status',
    group: 'Media',
    risk: EndpointRisk.read,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.media_stream_quality',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.mediaStreamQuality,
    label: 'Media stream quality',
    group: 'Media',
    risk: EndpointRisk.read,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.nas_config',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.nasConfig,
    label: 'NAS config',
    group: 'NAS',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.nas_config_update',
    source: EndpointSource.agent,
    method: HttpVerb.put,
    path: AgentEndpoints.nasConfig,
    label: 'NAS config update',
    group: 'NAS',
    risk: EndpointRisk.control,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.nas_status',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.nasStatus,
    label: 'NAS status',
    group: 'NAS',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.nas_discover',
    source: EndpointSource.agent,
    method: HttpVerb.post,
    path: AgentEndpoints.nasDiscover,
    label: 'NAS discovery',
    group: 'NAS',
    risk: EndpointRisk.control,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.nas_mount',
    source: EndpointSource.agent,
    method: HttpVerb.post,
    path: AgentEndpoints.nasMount,
    label: 'NAS mount',
    group: 'NAS',
    risk: EndpointRisk.control,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.nas_unmount',
    source: EndpointSource.agent,
    method: HttpVerb.post,
    path: AgentEndpoints.nasUnmount,
    label: 'NAS unmount',
    group: 'NAS',
    risk: EndpointRisk.control,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.nas_test',
    source: EndpointSource.agent,
    method: HttpVerb.post,
    path: AgentEndpoints.nasTest,
    label: 'NAS read/write test',
    group: 'NAS',
    risk: EndpointRisk.control,
    poll: PollKind.manual,
    optional: true,
  ),
  EndpointSpec(
    id: 'agent.moves',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.moves,
    label: 'Move catalog',
    group: 'Agent',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
  ),
  EndpointSpec(
    id: 'agent.bluetooth_status',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.bluetoothStatus,
    label: 'Bluetooth status',
    group: 'Audio',
    risk: EndpointRisk.read,
    poll: PollKind.core,
  ),
  EndpointSpec(
    id: 'agent.bluetooth_devices',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.bluetoothDevices,
    label: 'Bluetooth devices',
    group: 'Audio',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
  ),
  EndpointSpec(
    id: 'agent.audio_routes',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.audioRoutes,
    label: 'Audio routes',
    group: 'Audio',
    risk: EndpointRisk.read,
    poll: PollKind.core,
  ),
  EndpointSpec(
    id: 'agent.audio_diagnostics',
    source: EndpointSource.agent,
    method: HttpVerb.get,
    path: AgentEndpoints.audioDiagnostics,
    label: 'Audio diagnostics',
    group: 'Audio',
    risk: EndpointRisk.read,
    poll: PollKind.inventory,
  ),
];
