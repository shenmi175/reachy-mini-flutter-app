import 'agent_catalog.dart';
import 'daemon_catalog.dart';
import 'endpoint_spec.dart';
import 'testbench_catalog.dart';

export 'agent_catalog.dart';
export 'daemon_catalog.dart';
export 'endpoint_spec.dart';
export 'testbench_catalog.dart';

const readEndpointCatalog = <EndpointSpec>[
  ...agentReadEndpoints,
  ...daemonReadEndpoints,
  ...testbenchReadEndpoints,
];

EndpointSpec endpointById(String id) {
  return readEndpointCatalog.firstWhere((endpoint) => endpoint.id == id);
}

EndpointSpec? maybeEndpointById(String id) {
  for (final endpoint in readEndpointCatalog) {
    if (endpoint.id == id) return endpoint;
  }
  return null;
}
