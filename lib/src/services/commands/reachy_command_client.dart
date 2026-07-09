import '../../core/config/app_config.dart';
import '../endpoints/agent_catalog.dart';
import '../endpoints/endpoint_spec.dart';
import '../http/reachy_http_client.dart';
import 'reachy_command_models.dart';

abstract interface class ReachyCommandClient {
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  );
}

class HttpReachyCommandClient implements ReachyCommandClient {
  HttpReachyCommandClient(
    this.httpClient, {
    this.timeout = const Duration(seconds: 15),
  });

  final ReachyHttpClient httpClient;
  final Duration timeout;

  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) async {
    final result = await httpClient.requestEndpoint(
      config,
      EndpointSpec(
        id: 'agent.command.${command.id}',
        source: EndpointSource.agent,
        method: HttpVerb.post,
        path: AgentEndpoints.commands,
        label: command.id,
        group: 'Agent command',
        risk: EndpointRisk.control,
        poll: PollKind.manual,
      ),
      body: command.toJson(),
      timeout: _timeoutFor(command.commandId),
    );
    return commandResultFromApi(command, result);
  }

  Duration _timeoutFor(ReachyCommandId commandId) {
    return switch (commandId) {
      ReachyCommandId.daemonRestart => const Duration(seconds: 210),
      ReachyCommandId.mediaCameraRuntimeStart => const Duration(seconds: 30),
      _ => timeout,
    };
  }
}
