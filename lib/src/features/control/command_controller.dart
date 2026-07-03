import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../services/commands/reachy_command_client.dart';
import '../../services/commands/reachy_command_models.dart';

enum CommandExecutionStatus { idle, running, success, failed }

class CommandState {
  const CommandState({
    this.status = CommandExecutionStatus.idle,
    this.busyCommandId,
    this.activeCommandIds = const <String>{},
    this.results = const <String, ReachyCommandResult>{},
    this.lastError,
    this.lastSuccessAt,
  });

  final CommandExecutionStatus status;
  final String? busyCommandId;
  final Set<String> activeCommandIds;
  final Map<String, ReachyCommandResult> results;
  final String? lastError;
  final DateTime? lastSuccessAt;

  bool get busy => activeCommandIds.isNotEmpty;

  bool isBusy(String commandId) => activeCommandIds.contains(commandId);

  ReachyCommandResult? resultFor(String commandId) => results[commandId];

  ReachyCommandResult? get lastResult =>
      results.isEmpty ? null : results.values.last;

  CommandState copyWith({
    CommandExecutionStatus? status,
    String? busyCommandId,
    Set<String>? activeCommandIds,
    Map<String, ReachyCommandResult>? results,
    String? lastError,
    DateTime? lastSuccessAt,
    bool clearBusyCommand = false,
    bool clearError = false,
  }) {
    return CommandState(
      status: status ?? this.status,
      busyCommandId: clearBusyCommand
          ? null
          : busyCommandId ?? this.busyCommandId,
      activeCommandIds: activeCommandIds ?? this.activeCommandIds,
      results: results ?? this.results,
      lastError: clearError ? null : lastError ?? this.lastError,
      lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
    );
  }
}

class CommandController extends ChangeNotifier {
  CommandController({
    required this.client,
    required this.eventLog,
    this.onCommandFinished,
  });

  final ReachyCommandClient client;
  final EventLogController eventLog;
  final FutureOr<void> Function(ReachyCommandResult result)? onCommandFinished;

  bool _disposed = false;
  CommandState _state = const CommandState();

  CommandState get state => _state;

  bool canExecute(ReachyCommandId commandId, {required bool agentOnline}) {
    if (!agentOnline) return false;
    if (_state.isBusy(commandId.value)) return false;
    if (commandId == ReachyCommandId.stopAll) return true;
    return !_state.busy;
  }

  Future<ReachyCommandResult?> execute(
    AppConfig config,
    ReachyCommandRequest command, {
    bool allowWhileBusy = false,
  }) async {
    if (_disposed) return null;
    if (_state.isBusy(command.id)) return _state.resultFor(command.id);
    if (_state.busy &&
        !allowWhileBusy &&
        command.commandId != ReachyCommandId.stopAll) {
      eventLog.warn(
        'Command skipped while another command is running',
        tags: ['commands', command.id],
      );
      return null;
    }

    _markStarted(command.id);
    eventLog.info(
      'Command sent: ${command.id}',
      source: 'flutter',
      category: 'command',
      commandId: command.id,
      parameters: command.params,
      tags: ['commands', command.id],
      details: {'params': command.params},
    );

    try {
      final result = await client.execute(config, command);
      if (_disposed) return result;
      _markFinished(command.id, result);
      if (result.ok) {
        eventLog.info(
          'Command completed: ${command.id}',
          source: 'flutter',
          category: 'command',
          requestId: result.requestId,
          commandId: command.id,
          state: 'completed',
          tags: ['commands', command.id],
          details: _resultDetails(result),
        );
      } else {
        eventLog.error(
          'Command failed: ${command.id} - ${result.error ?? 'unknown error'}',
          source: 'flutter',
          category: 'command',
          requestId: result.requestId,
          commandId: command.id,
          state: 'failed',
          tags: ['commands', command.id],
          details: _resultDetails(result),
        );
      }
      await onCommandFinished?.call(result);
      return result;
    } catch (error) {
      final result = ReachyCommandResult(
        ok: false,
        commandId: command.id,
        timestamp: DateTime.now(),
        latencyMs: 0,
        error: error.toString(),
      );
      if (_disposed) return result;
      _markFinished(command.id, result);
      eventLog.error(
        'Command failed: ${command.id} - $error',
        source: 'flutter',
        category: 'command',
        commandId: command.id,
        state: 'failed',
        tags: ['commands', command.id],
        details: _resultDetails(result),
      );
      await onCommandFinished?.call(result);
      return result;
    }
  }

  void _markStarted(String commandId) {
    final active = {..._state.activeCommandIds, commandId};
    _setState(
      _state.copyWith(
        status: CommandExecutionStatus.running,
        busyCommandId: commandId,
        activeCommandIds: active,
        clearError: true,
      ),
    );
  }

  void _markFinished(String commandId, ReachyCommandResult result) {
    final active = {..._state.activeCommandIds}..remove(commandId);
    final results = {..._state.results, commandId: result};
    final nextBusy = active.isEmpty ? null : active.last;
    _setState(
      CommandState(
        status: active.isNotEmpty
            ? CommandExecutionStatus.running
            : result.ok
            ? CommandExecutionStatus.success
            : CommandExecutionStatus.failed,
        busyCommandId: nextBusy,
        activeCommandIds: active,
        results: results,
        lastError: result.ok ? null : result.error,
        lastSuccessAt: result.ok ? result.timestamp : _state.lastSuccessAt,
      ),
    );
  }

  void _setState(CommandState state) {
    _state = state;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

Map<String, Object?> _resultDetails(ReachyCommandResult result) {
  return {
    'commandId': result.commandId,
    'requestId': result.requestId,
    'ok': result.ok,
    'status': result.status,
    'latencyMs': result.latencyMs,
    'message': result.message,
    'error': result.error,
  };
}
