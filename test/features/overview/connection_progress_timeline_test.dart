import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/app/app_copy.dart';
import 'package:reachy_mini_flutter/src/features/overview/overview_page.dart';
import 'package:reachy_mini_flutter/src/services/runtime/connection_attempt_controller.dart';
import 'package:reachy_mini_flutter/src/shared/theme/console_theme.dart';

void main() {
  testWidgets('renders five ordered connection stages and progress', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildConsoleTheme(Brightness.dark),
        home: Scaffold(
          body: SizedBox(
            width: 1000,
            child: ConnectionProgressTimeline(
              attempt: ConnectionAttemptSnapshot(
                status: ConnectionAttemptStatus.active,
                deadlineAt: DateTime.now().add(const Duration(seconds: 90)),
                stages: const [
                  ConnectionStageSnapshot(
                    id: ConnectionStageId.livekit,
                    status: ConnectionStageStatus.succeeded,
                  ),
                  ConnectionStageSnapshot(
                    id: ConnectionStageId.edge,
                    status: ConnectionStageStatus.active,
                  ),
                  ConnectionStageSnapshot(id: ConnectionStageId.robotDiscovery),
                  ConnectionStageSnapshot(id: ConnectionStageId.agent),
                  ConnectionStageSnapshot(id: ConnectionStageId.daemon),
                ],
              ),
              copy: appCopyZh,
              onRetry: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('连接中 1/5'), findsOneWidget);
    expect(find.text('LiveKit'), findsOneWidget);
    expect(find.text('Edge'), findsOneWidget);
    expect(find.text('机器人发现'), findsOneWidget);
    expect(find.text('Agent'), findsOneWidget);
    expect(find.text('Daemon'), findsOneWidget);
  });

  testWidgets('terminal timeout exposes one explicit stage retry', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildConsoleTheme(Brightness.dark),
        home: Scaffold(
          body: SizedBox(
            width: 620,
            child: ConnectionProgressTimeline(
              attempt: ConnectionAttemptSnapshot(
                status: ConnectionAttemptStatus.timedOut,
                failedStage: ConnectionStageId.edge,
                manualRetryRequired: true,
                errorCode: 'backend_edge_connection_timeout',
                stages: const [
                  ConnectionStageSnapshot(
                    id: ConnectionStageId.livekit,
                    status: ConnectionStageStatus.succeeded,
                  ),
                  ConnectionStageSnapshot(
                    id: ConnectionStageId.edge,
                    status: ConnectionStageStatus.timedOut,
                  ),
                  ConnectionStageSnapshot(id: ConnectionStageId.robotDiscovery),
                  ConnectionStageSnapshot(id: ConnectionStageId.agent),
                  ConnectionStageSnapshot(id: ConnectionStageId.daemon),
                ],
              ),
              copy: appCopyZh,
              onRetry: () => retries += 1,
            ),
          ),
        ),
      ),
    );

    expect(find.text('连接超时：Edge'), findsOneWidget);
    expect(find.text('重试 Edge'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('connection-manual-retry')));
    expect(retries, 1);
  });
}
