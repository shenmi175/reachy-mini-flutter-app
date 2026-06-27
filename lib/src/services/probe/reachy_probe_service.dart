import '../../core/config/app_config.dart';
import '../../core/result/api_result.dart';
import '../endpoints/endpoint_catalog.dart';
import '../http/reachy_http_client.dart';

enum ReachyProbeStatus { idle, probing, online, degraded, offline }

abstract interface class ReachyProbeService {
  Future<ReachyProbeSummary> probe(AppConfig config);
}

class ReachyProbeTargetResult {
  const ReachyProbeTargetResult({required this.endpoint, required this.result});

  final EndpointSpec endpoint;
  final ApiResult<Object?> result;

  bool get online => result.ok;
}

class ReachyProbeSummary {
  const ReachyProbeSummary({
    required this.status,
    required this.results,
    this.startedAt,
    this.finishedAt,
    this.errorMessage,
  });

  factory ReachyProbeSummary.idle() {
    return const ReachyProbeSummary(
      status: ReachyProbeStatus.idle,
      results: [],
    );
  }

  factory ReachyProbeSummary.probing({DateTime? startedAt}) {
    return ReachyProbeSummary(
      status: ReachyProbeStatus.probing,
      results: const [],
      startedAt: startedAt ?? DateTime.now(),
    );
  }

  factory ReachyProbeSummary.failed(String message, {DateTime? startedAt}) {
    return ReachyProbeSummary(
      status: ReachyProbeStatus.offline,
      results: const [],
      startedAt: startedAt,
      finishedAt: DateTime.now(),
      errorMessage: message,
    );
  }

  final ReachyProbeStatus status;
  final List<ReachyProbeTargetResult> results;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String? errorMessage;

  bool get hasResults => results.isNotEmpty;

  int get onlineCount => results.where((result) => result.online).length;

  ReachyProbeTargetResult? resultFor(EndpointSource source) {
    for (final result in results) {
      if (result.endpoint.source == source) return result;
    }
    return null;
  }
}

class HttpReachyProbeService implements ReachyProbeService {
  HttpReachyProbeService(
    this.httpClient, {
    this.timeout = const Duration(milliseconds: 2500),
  });

  final ReachyHttpClient httpClient;
  final Duration timeout;

  static final startupEndpointIds = <String>[
    'agent.health',
    'daemon.status',
    'testbench.connection',
  ];

  @override
  Future<ReachyProbeSummary> probe(AppConfig config) async {
    final startedAt = DateTime.now();
    final specs = startupEndpointIds.map(endpointById).toList(growable: false);
    final results = await Future.wait(
      specs.map((spec) async {
        final result = await httpClient.requestEndpoint(
          config,
          spec,
          timeout: timeout,
        );
        return ReachyProbeTargetResult(endpoint: spec, result: result);
      }),
    );
    final onlineCount = results.where((result) => result.online).length;
    final status = onlineCount == results.length
        ? ReachyProbeStatus.online
        : onlineCount > 0
        ? ReachyProbeStatus.degraded
        : ReachyProbeStatus.offline;

    return ReachyProbeSummary(
      status: status,
      results: results,
      startedAt: startedAt,
      finishedAt: DateTime.now(),
    );
  }
}
