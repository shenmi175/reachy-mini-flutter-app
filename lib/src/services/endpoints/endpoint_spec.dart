enum EndpointSource {
  agent,
  testbench,
  daemon;

  String get value => name;
}

enum HttpVerb {
  get('GET'),
  post('POST'),
  put('PUT'),
  delete('DELETE');

  const HttpVerb(this.value);

  final String value;
}

enum EndpointRisk { read, control }

enum PollKind { core, inventory, manual }

class EndpointSpec {
  const EndpointSpec({
    required this.id,
    required this.source,
    required this.method,
    required this.path,
    required this.label,
    required this.group,
    required this.risk,
    required this.poll,
    this.optional = false,
    this.unsupportedStatuses = const [404, 501],
  });

  final String id;
  final EndpointSource source;
  final HttpVerb method;
  final String path;
  final String label;
  final String group;
  final EndpointRisk risk;
  final PollKind poll;
  final bool optional;
  final List<int> unsupportedStatuses;
}
