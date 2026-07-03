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
  static const moves = '/api/v2/moves';
  static const bluetoothStatus = '/api/v2/bluetooth/status';
  static const bluetoothDevices = '/api/v2/bluetooth/devices';
  static const audioRoutes = '/api/v2/audio/routes';
  static const audioDiagnostics = '/api/v2/audio/diagnostics';
  static const wsLive = '/ws/v2/live';
  static const wsDaemonWebrtc = '/ws/v2/daemon-webrtc';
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
