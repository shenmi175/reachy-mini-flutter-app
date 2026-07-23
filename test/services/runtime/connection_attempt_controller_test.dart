import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/services/runtime/connection_attempt_controller.dart';

void main() {
  test(
    'creates the five ordered stages and persists terminal timeout',
    () async {
      final store = _MemoryStore();
      final clock = _Clock(DateTime.utc(2026, 7, 22, 12));
      final controller = ConnectionAttemptController(
        store: store,
        now: clock.call,
        totalTimeout: const Duration(seconds: 90),
      );

      await controller.begin(
        hardwareId: 'reachy-001',
        networkFingerprint: 'reachy-001|192.168.1.108|192.168.1.104',
      );

      expect(
        controller.state.stages.map((stage) => stage.id),
        ConnectionStageId.values,
      );
      expect(
        controller.state.stage(ConnectionStageId.livekit).status,
        ConnectionStageStatus.active,
      );
      expect(controller.state.deadlineAt, DateTime.utc(2026, 7, 22, 12, 1, 30));

      await controller.failStage(
        ConnectionStageId.livekit,
        code: 'backend_livekit_connection_timeout',
        timedOut: true,
      );

      expect(controller.state.status, ConnectionAttemptStatus.timedOut);
      expect(controller.state.manualRetryRequired, isTrue);
      expect(controller.allows(ConnectionStageId.livekit), isFalse);
      expect(store.saved?.failedStage, ConnectionStageId.livekit);
      controller.dispose();
    },
  );

  test(
    'retry keeps successful predecessors and resets failed downstream',
    () async {
      final controller = ConnectionAttemptController(store: _MemoryStore());
      await controller.begin();
      await controller.succeedStage(ConnectionStageId.livekit);
      await controller.startStage(ConnectionStageId.edge);
      await controller.failStage(
        ConnectionStageId.edge,
        code: 'backend_edge_connection_timeout',
        timedOut: true,
      );

      await controller.retryFrom(ConnectionStageId.edge);

      expect(controller.state.status, ConnectionAttemptStatus.active);
      expect(
        controller.state.stage(ConnectionStageId.livekit).status,
        ConnectionStageStatus.succeeded,
      );
      expect(
        controller.state.stage(ConnectionStageId.edge).status,
        ConnectionStageStatus.active,
      );
      expect(
        controller.state.stage(ConnectionStageId.agent).status,
        ConnectionStageStatus.pending,
      );
      expect(controller.state.manualRetryRequired, isFalse);
      controller.dispose();
    },
  );

  test('interrupted attempt restores as manual retry required', () async {
    final store = _MemoryStore();
    final first = ConnectionAttemptController(store: store);
    await first.begin();
    await first.succeedStage(ConnectionStageId.livekit);
    await first.startStage(ConnectionStageId.edge);
    first.dispose();

    final restored = ConnectionAttemptController(store: store);
    await restored.initialize();

    expect(restored.state.status, ConnectionAttemptStatus.timedOut);
    expect(restored.state.failedStage, ConnectionStageId.edge);
    expect(restored.state.errorCode, 'connection_manual_retry_required');
    expect(restored.state.manualRetryRequired, isTrue);
    restored.dispose();
  });

  test(
    'thirty second recovery preserves timeout latch once it expires',
    () async {
      final clock = _Clock(DateTime.utc(2026, 7, 22, 12));
      final controller = ConnectionAttemptController(
        store: _MemoryStore(),
        now: clock.call,
      );
      await controller.begin();
      for (final stage in ConnectionStageId.values) {
        if (controller.state.stage(stage).status !=
            ConnectionStageStatus.active) {
          await controller.startStage(stage);
        }
        await controller.succeedStage(stage);
      }

      await controller.beginRecovery(ConnectionStageId.agent);

      expect(controller.state.status, ConnectionAttemptStatus.recovering);
      expect(
        controller.state.recoveryDeadlineAt,
        DateTime.utc(2026, 7, 22, 12, 0, 30),
      );
      await controller.failStage(
        ConnectionStageId.agent,
        code: 'agent_connection_timeout',
        timedOut: true,
      );
      await controller.beginRecovery(ConnectionStageId.agent);
      expect(controller.state.status, ConnectionAttemptStatus.timedOut);
      controller.dispose();
    },
  );

  test('a failed stage gates only itself and downstream stages', () async {
    final controller = ConnectionAttemptController(store: _MemoryStore());
    await controller.begin();
    await controller.succeedStage(ConnectionStageId.livekit);
    await controller.startStage(ConnectionStageId.edge);
    await controller.succeedStage(ConnectionStageId.edge);
    await controller.startStage(ConnectionStageId.robotDiscovery);
    await controller.failStage(
      ConnectionStageId.robotDiscovery,
      code: 'robot_discovery_timeout',
      timedOut: true,
    );

    expect(controller.allows(ConnectionStageId.livekit), isTrue);
    expect(controller.allows(ConnectionStageId.edge), isTrue);
    expect(controller.allows(ConnectionStageId.robotDiscovery), isFalse);
    expect(controller.allows(ConnectionStageId.daemon), isFalse);
    controller.dispose();
  });
}

class _MemoryStore implements ConnectionAttemptStore {
  ConnectionAttemptSnapshot? saved;

  @override
  Future<ConnectionAttemptSnapshot?> load() async => saved;

  @override
  Future<void> save(ConnectionAttemptSnapshot snapshot) async {
    saved = ConnectionAttemptSnapshot.fromJson(snapshot.toJson());
  }
}

class _Clock {
  _Clock(this.value);
  DateTime value;
  DateTime call() => value;
}
