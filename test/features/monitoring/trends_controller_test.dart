import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/features/monitoring/trends_controller.dart';
import 'package:reachy_mini_flutter/src/services/metrics/metrics_models.dart';
import 'package:reachy_mini_flutter/src/services/metrics/metrics_repository.dart';

void main() {
  test(
    'one metrics failure preserves the last valid payload as stale',
    () async {
      final good = _payload(42);
      final repository = _QueueMetricsRepository([
        good,
        MetricsPayload.empty(
          error: 'Robot agent endpoint is unavailable',
          errorCode: 'edge_robot_proxy_unavailable',
        ),
        _payload(43),
      ]);
      final controller = TrendsController(repository: repository);
      addTearDown(controller.dispose);

      await controller.refresh();
      final firstSuccessAt = controller.state.lastSuccessfulAt;
      await controller.refresh();

      expect(controller.state.activePayload, same(good));
      expect(controller.state.stale, isTrue);
      expect(controller.state.consecutiveFailures, 1);
      expect(controller.state.errorCode, 'edge_robot_proxy_unavailable');
      expect(controller.state.lastSuccessfulAt, firstSuccessAt);

      await controller.refresh();

      expect(controller.state.stale, isFalse);
      expect(controller.state.consecutiveFailures, 0);
      expect(controller.state.error, isNull);
      expect(controller.state.activePayload?.cards.single.value, 43);
    },
  );
}

MetricsPayload _payload(double value) {
  return MetricsPayload(
    view: MetricsView.overview,
    range: MetricsRange.live,
    sourceReachable: true,
    sourceComponents: const ['netdata_history'],
    series: const <MetricSeries>[],
    cards: [
      MetricCardData(
        id: 'cpu',
        label: 'CPU',
        unit: '%',
        icon: 'memory',
        value: value,
      ),
    ],
    diskMounts: const <DiskMountMetric>[],
    networkInterfaces: const <NetworkInterfaceMetric>[],
    processGroups: const <ProcessGroupMetric>[],
    recentSamples: const <Map<String, Object?>>[],
    events: const <MetricsEvent>[],
    missingCharts: const <String>[],
  );
}

class _QueueMetricsRepository implements MetricsRepository {
  _QueueMetricsRepository(this.payloads);

  final List<MetricsPayload> payloads;
  int _index = 0;

  @override
  Future<MetricsPayload> fetchRecent(
    AppConfig config, {
    required MetricsView view,
    required MetricsRange range,
    String step = 'auto',
  }) async {
    return payloads[_index++];
  }

  @override
  Future<MetricsPayload> fetchSummary(AppConfig config) async {
    return payloads[_index++];
  }
}
