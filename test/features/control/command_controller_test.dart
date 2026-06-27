import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/core/logging/event_log.dart';
import 'package:reachy_mini_flutter/src/features/control/command_controller.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_client.dart';
import 'package:reachy_mini_flutter/src/services/commands/reachy_command_models.dart';

void main() {
  test('executes command and records success state', () async {
    final callbackResults = <ReachyCommandResult>[];
    final controller = CommandController(
      client: _FakeCommandClient(),
      eventLog: EventLogController(),
      onCommandFinished: callbackResults.add,
    );

    final result = await controller.execute(
      defaultAppConfig,
      buildDaemonStartCommand(),
    );

    expect(result?.ok, isTrue);
    expect(controller.state.status, CommandExecutionStatus.success);
    expect(controller.state.resultFor('daemon.start')?.ok, isTrue);
    expect(callbackResults, hasLength(1));
    controller.dispose();
  });

  test('records failure state', () async {
    final controller = CommandController(
      client: _FakeCommandClient(ok: false, error: 'blocked'),
      eventLog: EventLogController(),
    );

    final result = await controller.execute(
      defaultAppConfig,
      buildDeepStandbyCommand(buildSleepPolicyParams(defaultAppConfig)),
    );

    expect(result?.ok, isFalse);
    expect(controller.state.status, CommandExecutionStatus.failed);
    expect(controller.state.lastError, 'blocked');
    controller.dispose();
  });

  test('stop all can run while another command is in flight', () async {
    final pendingClient = _PendingCommandClient();
    final controller = CommandController(
      client: pendingClient,
      eventLog: EventLogController(),
    );

    final first = controller.execute(defaultAppConfig, buildResumeCommand(60));
    await Future<void>.delayed(Duration.zero);

    final stop = controller.execute(
      defaultAppConfig,
      buildStopAllCommand(),
      allowWhileBusy: true,
    );
    await Future<void>.delayed(Duration.zero);

    expect(controller.state.isBusy('robot.resume'), isTrue);
    expect(controller.state.isBusy('safety.stop_all'), isTrue);

    pendingClient.complete('safety.stop_all');
    await stop;
    expect(controller.state.isBusy('robot.resume'), isTrue);

    pendingClient.complete('robot.resume');
    await first;
    expect(controller.state.busy, isFalse);
    controller.dispose();
  });

  test('dispose ignores late responses', () async {
    final pendingClient = _PendingCommandClient();
    final controller = CommandController(
      client: pendingClient,
      eventLog: EventLogController(),
    );

    final future = controller.execute(defaultAppConfig, buildResumeCommand(60));
    await Future<void>.delayed(Duration.zero);
    controller.dispose();
    pendingClient.complete('robot.resume');
    await future;

    expect(controller.state.isBusy('robot.resume'), isTrue);
  });
}

class _FakeCommandClient implements ReachyCommandClient {
  const _FakeCommandClient({this.ok = true, this.error});

  final bool ok;
  final String? error;

  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) async {
    return ReachyCommandResult(
      ok: ok,
      commandId: command.id,
      timestamp: DateTime(2026, 6, 27, 10),
      latencyMs: 10,
      error: error,
    );
  }
}

class _PendingCommandClient implements ReachyCommandClient {
  final _completers = <String, Completer<ReachyCommandResult>>{};

  @override
  Future<ReachyCommandResult> execute(
    AppConfig config,
    ReachyCommandRequest command,
  ) {
    final completer = Completer<ReachyCommandResult>();
    _completers[command.id] = completer;
    return completer.future;
  }

  void complete(String commandId) {
    _completers
        .remove(commandId)
        ?.complete(
          ReachyCommandResult(
            ok: true,
            commandId: commandId,
            timestamp: DateTime(2026, 6, 27, 10),
            latencyMs: 10,
          ),
        );
  }
}
