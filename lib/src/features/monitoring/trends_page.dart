import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../services/metrics/metrics_models.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'trends_controller.dart';

class TrendsPage extends StatelessWidget {
  const TrendsPage({super.key, required this.copy, required this.controller});

  final AppCopy copy;
  final TrendsController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final state = controller.state;
        final payload =
            state.activePayload ??
            MetricsPayload.empty(
              view: state.view,
              range: state.range,
              error: state.error,
            );
        final hasViewData = _viewHasData(payload, state.view);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TrendToolbar(
              copy: copy,
              range: state.range,
              view: state.view,
              onRangeChanged: controller.setRange,
              onViewChanged: controller.setView,
            ),
            const SizedBox(height: 14),
            if (state.stale) ...[
              _StaleMetricsBanner(copy: copy, state: state),
              const SizedBox(height: 14),
            ],
            if (state.loading && !hasViewData && payload.error == null)
              _LoadingPanel(copy: copy)
            else if (!hasViewData)
              _MetricsUnavailablePanel(copy: copy, payload: payload)
            else
              switch (state.view) {
                MetricsView.overview => _OverviewMetricsTab(
                  copy: copy,
                  payload: payload,
                ),
                MetricsView.disk => _DiskMetricsTab(
                  copy: copy,
                  payload: payload,
                ),
                MetricsView.network => _NetworkMetricsTab(
                  copy: copy,
                  payload: payload,
                ),
                MetricsView.processes => _ProcessGroupMetricsTab(
                  copy: copy,
                  payload: payload,
                ),
              },
            const SizedBox(height: 14),
            _SourcePanel(copy: copy, loading: state.loading, payload: payload),
          ],
        );
      },
    );
  }
}

class _StaleMetricsBanner extends StatelessWidget {
  const _StaleMetricsBanner({required this.copy, required this.state});

  final AppCopy copy;
  final TrendsState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final lastSuccess = state.lastSuccessfulAt?.toLocal().toIso8601String();
    final detail = [
      if (state.errorCode?.isNotEmpty == true) state.errorCode!,
      if (state.error?.isNotEmpty == true) state.error!,
      if (lastSuccess != null) 'last success: $lastSuccess',
    ].join(' · ');
    return AppPanel(
      child: Row(
        children: [
          Icon(Icons.schedule_rounded, color: StatusTone.warn.color(colors)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_localized(copy, '数据暂时陈旧', 'Metrics temporarily stale')} — $detail',
              style: TextStyle(color: colors.textMuted),
            ),
          ),
          StatusPill(
            label: _localized(copy, '连续失败', 'Failures'),
            value: '${state.consecutiveFailures}',
            tone: StatusTone.warn,
          ),
        ],
      ),
    );
  }
}

class _TrendToolbar extends StatelessWidget {
  const _TrendToolbar({
    required this.copy,
    required this.onRangeChanged,
    required this.onViewChanged,
    required this.range,
    required this.view,
  });

  final AppCopy copy;
  final MetricsRange range;
  final MetricsView view;
  final ValueChanged<MetricsRange> onRangeChanged;
  final ValueChanged<MetricsView> onViewChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 900;
        final tabs = AppPanel(
          padding: const EdgeInsets.all(0),
          child: SegmentedTabs<MetricsView>(
            selected: view,
            values: MetricsView.values,
            labelBuilder: (value) => _viewLabel(copy, value),
            onChanged: onViewChanged,
          ),
        );
        final ranges = AppPanel(
          padding: const EdgeInsets.all(0),
          child: SegmentedTabs<MetricsRange>(
            selected: range,
            values: MetricsRange.values,
            labelBuilder: (value) => _rangeLabel(copy, value),
            onChanged: onRangeChanged,
          ),
        );
        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [tabs, const SizedBox(height: 10), ranges],
          );
        }
        return Row(
          children: [
            Expanded(child: tabs),
            const SizedBox(width: 14),
            SizedBox(width: 620, child: ranges),
          ],
        );
      },
    );
  }
}

class _OverviewMetricsTab extends StatelessWidget {
  const _OverviewMetricsTab({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetricCardsGrid(cards: _overviewCards(copy, payload)),
        const SizedBox(height: 14),
        _TwoColumnLayout(
          left: _ChartPanel(
            copy: copy,
            title: _localized(copy, '系统资源趋势', 'System resource trends'),
            series: _seriesByIds(payload, const [
              'cpu_percent',
              'memory_percent',
              'disk_percent',
            ]),
            min: 0,
            max: 100,
          ),
          right: _ChartPanel(
            copy: copy,
            title: _localized(copy, '磁盘等待与 IO', 'Disk wait and IO'),
            series: _seriesByPrefix(payload, const ['disk_']),
          ),
        ),
        const SizedBox(height: 14),
        _RecentSamplesTable(copy: copy, payload: payload),
      ],
    );
  }
}

class _DiskMetricsTab extends StatelessWidget {
  const _DiskMetricsTab({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    final events = _diskEvents(payload);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetricCardsGrid(cards: _diskCards(copy, payload)),
        const SizedBox(height: 14),
        _TwoColumnLayout(
          leftFlex: 7,
          rightFlex: 5,
          left: _ChartPanel(
            copy: copy,
            title: _localized(copy, '磁盘 IO 趋势', 'Disk IO trends'),
            series: _seriesByPrefix(payload, const ['disk_read', 'disk_write']),
          ),
          right: _StorageDistribution(copy: copy, payload: payload),
        ),
        const SizedBox(height: 14),
        _TwoColumnLayout(
          leftFlex: 7,
          rightFlex: 4,
          left: _DiskTable(copy: copy, payload: payload),
          right: _EventList(
            copy: copy,
            empty: _localized(copy, '暂无真实 IO 事件。', 'No real IO events.'),
            events: events,
            title: _localized(copy, '最近 IO 事件', 'Recent IO events'),
          ),
        ),
      ],
    );
  }
}

class _NetworkMetricsTab extends StatelessWidget {
  const _NetworkMetricsTab({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetricCardsGrid(cards: _networkCards(copy, payload)),
        const SizedBox(height: 14),
        _TwoColumnLayout(
          leftFlex: 7,
          rightFlex: 5,
          left: _ChartPanel(
            copy: copy,
            title: _localized(copy, '网络流量趋势', 'Network traffic trends'),
            series: _seriesByPrefix(payload, const ['network_']),
          ),
          right: _ConnectionQuality(copy: copy, payload: payload),
        ),
        const SizedBox(height: 14),
        _NetworkDetailsPanel(copy: copy, payload: payload),
      ],
    );
  }
}

class _ProcessGroupMetricsTab extends StatelessWidget {
  const _ProcessGroupMetricsTab({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    final topCpu = payload.processGroups.take(8).toList(growable: false);
    final topMemory = payload.processGroups.toList()
      ..sort((a, b) => (b.memoryMb ?? 0).compareTo(a.memoryMb ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetricCardsGrid(cards: _processCards(copy, payload)),
        const SizedBox(height: 14),
        _TwoColumnLayout(
          left: _BarPanel(
            copy: copy,
            title: _localized(
              copy,
              'CPU 占用 Top 进程组',
              'Top process groups by CPU',
            ),
            unit: '%',
            rows: [
              for (final group in topCpu)
                _BarRow(group.label, group.cpuPercent, group.cpuChart),
            ],
            color: const Color(0xFFA78BFA),
          ),
          right: _BarPanel(
            copy: copy,
            title: _localized(
              copy,
              '内存占用 Top 进程组',
              'Top process groups by memory',
            ),
            unit: 'MB',
            rows: [
              for (final group in topMemory.take(8))
                _BarRow(group.label, group.memoryMb, group.memoryChart),
            ],
            color: const Color(0xFF35D07F),
          ),
        ),
        const SizedBox(height: 14),
        _ChartPanel(
          copy: copy,
          title: _localized(copy, '进程组 CPU 趋势', 'Process group CPU trends'),
          series: payload.series.take(10).toList(growable: false),
          min: 0,
        ),
        const SizedBox(height: 14),
        _ProcessGroupTable(copy: copy, payload: payload),
      ],
    );
  }
}

class _LoadingPanel extends StatelessWidget {
  const _LoadingPanel({required this.copy});

  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      child: SizedBox(
        height: 260,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(
                _localized(copy, '正在读取 Netdata 指标', 'Reading Netdata metrics'),
                style: TextStyle(color: context.consoleColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricsUnavailablePanel extends StatelessWidget {
  const _MetricsUnavailablePanel({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final title = payload.sourceReachable
        ? _localized(copy, '当前视图暂无 Netdata 数据', 'No Netdata data for this view')
        : _localized(copy, 'Netdata 指标不可用', 'Netdata metrics unavailable');
    final description = payload.error?.isNotEmpty == true
        ? payload.error!
        : payload.missingCharts.isNotEmpty
        ? '${_localized(copy, '缺少图表', 'Missing charts')}: ${payload.missingCharts.take(6).join(', ')}'
        : _localized(
            copy,
            'Control Agent 正在等待 Netdata 指标接口返回真实数据。',
            'Control Agent is waiting for real Netdata metrics.',
          );
    return AppPanel(
      child: SizedBox(
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.monitor_heart_outlined,
                  color: StatusTone.warn.color(colors),
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              description,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 14,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                StatusPill(
                  label: _localized(copy, '数据来源', 'Source'),
                  value: payload.sourceReachable
                      ? 'Netdata Agent'
                      : _localized(copy, '不可达', 'Unavailable'),
                  tone: payload.sourceReachable
                      ? StatusTone.good
                      : StatusTone.warn,
                ),
                StatusPill(
                  label: _localized(copy, '接口', 'Endpoint'),
                  value: '/api/v2/metrics/recent',
                  tone: StatusTone.info,
                ),
                if (payload.missingCharts.isNotEmpty)
                  StatusPill(
                    label: _localized(copy, '缺少图表', 'Missing charts'),
                    value: payload.missingCharts.take(3).join(', '),
                    tone: StatusTone.warn,
                  ),
              ],
            ),
            const Spacer(),
            Text(
              _localized(
                copy,
                '没有真实指标时不显示占位卡片；部署新版 Control Agent 和 Netdata collector 后，此处会自动恢复。',
                'Placeholder cards are hidden until real metrics are available.',
              ),
              style: TextStyle(color: colors.textDim, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCardsGrid extends StatelessWidget {
  const _MetricCardsGrid({required this.cards});

  final List<_TrendCard> cards;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 1120
            ? 4
            : constraints.maxWidth > 720
            ? 2
            : 1;
        return GridView.count(
          crossAxisCount: columns,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: columns == 1
              ? 2.6
              : columns == 2
              ? 1.75
              : 1.55,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final card in cards)
              MetricCard(
                icon: card.icon,
                label: card.label,
                value: card.value,
                detail: card.detail,
                tone: card.tone,
              ),
          ],
        );
      },
    );
  }
}

class _TwoColumnLayout extends StatelessWidget {
  const _TwoColumnLayout({
    required this.left,
    required this.right,
    this.leftFlex = 1,
    this.rightFlex = 1,
  });

  final int leftFlex;
  final int rightFlex;
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 980) {
          return Column(children: [left, const SizedBox(height: 14), right]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: leftFlex, child: left),
            const SizedBox(width: 14),
            Expanded(flex: rightFlex, child: right),
          ],
        );
      },
    );
  }
}

class _ChartPanel extends StatelessWidget {
  const _ChartPanel({
    required this.copy,
    required this.series,
    required this.title,
    this.max,
    this.min,
  });

  final AppCopy copy;
  final double? max;
  final double? min;
  final List<MetricSeries> series;
  final String title;

  @override
  Widget build(BuildContext context) {
    final effectiveSeries = series
        .where((item) => item.points.isNotEmpty)
        .toList(growable: false);
    return AppPanel(
      child: SizedBox(
        height: 300,
        child: effectiveSeries.isEmpty
            ? EmptyState(
                icon: Icons.show_chart_rounded,
                title: title,
                description: _localized(
                  copy,
                  'Netdata 当前未上报这组指标。',
                  'Netdata is not reporting this metric set.',
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (
                        var index = 0;
                        index < effectiveSeries.length;
                        index += 1
                      )
                        _LegendItem(
                          color: _seriesColor(index),
                          label: effectiveSeries[index].label,
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: CustomPaint(
                      painter: _MetricsChartPainter(
                        colors: context.consoleColors,
                        max: max,
                        min: min,
                        series: effectiveSeries,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _MetricsChartPainter extends CustomPainter {
  const _MetricsChartPainter({
    required this.colors,
    required this.series,
    this.max,
    this.min,
  });

  final ConsoleColors colors;
  final double? max;
  final double? min;
  final List<MetricSeries> series;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTWH(44, 8, size.width - 54, size.height - 28);
    if (plot.width <= 0 || plot.height <= 0) return;
    final values = [
      for (final item in series)
        for (final point in item.points) point.value,
    ];
    if (values.isEmpty) return;
    final minValue =
        min ??
        values
            .reduce((a, b) => a < b ? a : b)
            .clamp(0, double.infinity)
            .toDouble();
    final maxValue =
        max ??
        values
            .reduce((a, b) => a > b ? a : b)
            .clamp(1, double.infinity)
            .toDouble();
    final span = maxValue == minValue ? 1.0 : maxValue - minValue;
    final gridPaint = Paint()
      ..color = colors.border.withValues(alpha: 0.72)
      ..strokeWidth = 1;
    for (final step in const [0.0, 0.25, 0.5, 0.75, 1.0]) {
      final y = plot.bottom - plot.height * step;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      _drawText(
        canvas,
        (minValue + span * step).toStringAsFixed(0),
        Offset(0, y - 8),
        colors.textDim,
      );
    }
    for (var index = 0; index < series.length; index += 1) {
      _drawSeries(
        canvas,
        plot,
        series[index],
        _seriesColor(index),
        minValue,
        span,
      );
    }
  }

  void _drawSeries(
    Canvas canvas,
    Rect plot,
    MetricSeries item,
    Color color,
    double minValue,
    double span,
  ) {
    if (item.points.isEmpty) return;
    final points = <Offset>[];
    for (var i = 0; i < item.points.length; i += 1) {
      final x = item.points.length == 1
          ? plot.center.dx
          : plot.left + plot.width * i / (item.points.length - 1);
      final normalized = ((item.points[i].value - minValue) / span)
          .clamp(0, 1)
          .toDouble();
      points.add(Offset(x, plot.bottom - plot.height * normalized));
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dotPaint = Paint()..color = color;
    if (points.length == 1) {
      canvas.drawCircle(points.single, 4, dotPaint);
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, paint);
  }

  void _drawText(Canvas canvas, String text, Offset offset, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _MetricsChartPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.min != min ||
        oldDelegate.max != max;
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: const SizedBox(width: 9, height: 9),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: context.consoleColors.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _StorageDistribution extends StatelessWidget {
  const _StorageDistribution({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    final root = _primaryDiskMount(payload);
    final used = root?.usedGb;
    final available = root?.availableGb;
    final total = root?.totalGb ?? _sumNullable([used, available]);
    final reserved = total == null || used == null || available == null
        ? null
        : (total - used - available).clamp(0, double.infinity).toDouble();
    return AppPanel(
      child: SizedBox(
        height: 300,
        child:
            root == null || used == null || available == null || total == null
            ? EmptyState(
                icon: Icons.donut_large_rounded,
                title: _localized(copy, '存储分布', 'Storage distribution'),
                description: _localized(
                  copy,
                  'Netdata 未上报可计算的磁盘容量字段。',
                  'Netdata did not report enough disk capacity fields.',
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _localized(copy, '存储分布', 'Storage distribution'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: Center(
                            child: SizedBox.square(
                              dimension: 172,
                              child: CustomPaint(
                                painter: _StorageDonutPainter(
                                  used: used,
                                  available: available,
                                  reserved: reserved ?? 0,
                                  colors: context.consoleColors,
                                ),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${total.toStringAsFixed(1)} GB',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w900,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _localized(copy, '总容量', 'Total'),
                                        style: TextStyle(
                                          color:
                                              context.consoleColors.textMuted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _DistributionLegendRow(
                                color: context.consoleColors.warn,
                                label: _localized(copy, '已用', 'Used'),
                                value:
                                    '${used.toStringAsFixed(1)} GB (${_percent(root.percent)})',
                              ),
                              _DistributionLegendRow(
                                color: const Color(0xFF2EA8FF),
                                label: _localized(copy, '可用', 'Available'),
                                value: '${available.toStringAsFixed(1)} GB',
                              ),
                              if (reserved != null && reserved > 0)
                                _DistributionLegendRow(
                                  color: context.consoleColors.accent,
                                  label: _localized(copy, '预留', 'Reserved'),
                                  value: '${reserved.toStringAsFixed(1)} GB',
                                ),
                              const SizedBox(height: 10),
                              _KeyValue(
                                label: _localized(copy, '文件系统', 'Filesystem'),
                                value: root.filesystem ?? _notReported(copy),
                              ),
                              _KeyValue(
                                label: _localized(copy, '更新时间', 'Updated'),
                                value: _latestPointTime(payload),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _StorageDonutPainter extends CustomPainter {
  const _StorageDonutPainter({
    required this.available,
    required this.colors,
    required this.reserved,
    required this.used,
  });

  final double available;
  final ConsoleColors colors;
  final double reserved;
  final double used;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.13;
    final rect = Offset.zero & size;
    final bg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = colors.surfaceAlt;
    canvas.drawArc(rect.deflate(stroke), -1.5708, 6.283, false, bg);
    final total = used + available + reserved;
    if (total <= 0) return;
    var start = -1.5708;
    for (final segment in [
      (value: used, color: colors.warn),
      (value: available, color: const Color(0xFF2EA8FF)),
      (value: reserved, color: colors.accent),
    ]) {
      if (segment.value <= 0) continue;
      final sweep = 6.283 * segment.value / total;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = segment.color;
      canvas.drawArc(rect.deflate(stroke), start, sweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _StorageDonutPainter oldDelegate) {
    return oldDelegate.used != used ||
        oldDelegate.available != available ||
        oldDelegate.reserved != reserved ||
        oldDelegate.colors != colors;
  }
}

class _DistributionLegendRow extends StatelessWidget {
  const _DistributionLegendRow({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: const SizedBox(width: 10, height: 10),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: context.consoleColors.textMuted),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: context.consoleColors.text,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionQuality extends StatelessWidget {
  const _ConnectionQuality({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    final iface = _primaryNetworkInterface(payload);
    final qualityInputs = [
      iface?.signalPercent,
      iface?.latencyMs,
      iface?.linkSpeedMbps,
      iface?.packetLossPercent,
    ].whereType<double>().length;
    final canScore = iface != null && qualityInputs >= 2;
    final score = canScore ? _connectionScore(iface) : null;
    return AppPanel(
      child: SizedBox(
        height: 300,
        child: iface == null
            ? EmptyState(
                icon: Icons.wifi_off_rounded,
                title: _localized(copy, '连接质量', 'Connection quality'),
                description: _localized(
                  copy,
                  'Netdata 未上报网络接口图表。',
                  'Netdata did not report network interface charts.',
                ),
              )
            : !canScore
            ? EmptyState(
                icon: Icons.wifi_find_rounded,
                title: _localized(copy, '连接质量', 'Connection quality'),
                description: _localized(
                  copy,
                  'WiFi 信号、网关延迟或链路速率未上报，无法计算质量。',
                  'WiFi signal, gateway latency, or link speed was not reported.',
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _localized(copy, '连接质量', 'Connection quality'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: Center(
                            child: SizedBox.square(
                              dimension: 162,
                              child: CustomPaint(
                                painter: _GaugePainter(
                                  colors: context.consoleColors,
                                  value: score!,
                                ),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${score.round()}%',
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w900,
                                            ),
                                      ),
                                      Text(
                                        _qualityLabel(copy, score),
                                        style: TextStyle(
                                          color: _qualityTone(
                                            score,
                                          ).color(context.consoleColors),
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _KeyValue(
                                label: _localized(copy, '延迟', 'Latency'),
                                value: iface.latencyMs == null
                                    ? _notReported(copy)
                                    : '${iface.latencyMs!.toStringAsFixed(0)}ms',
                              ),
                              _KeyValue(
                                label: _localized(copy, '丢包率', 'Packet loss'),
                                value: iface.packetLossPercent == null
                                    ? _notReported(copy)
                                    : _percent(iface.packetLossPercent),
                              ),
                              _KeyValue(
                                label: _localized(copy, '信号强度', 'Signal'),
                                value: iface.signalDbm == null
                                    ? _notReported(copy)
                                    : '${iface.signalDbm!.toStringAsFixed(0)} dBm',
                              ),
                              _KeyValue(
                                label: _localized(copy, '链路速率', 'Link speed'),
                                value: iface.linkSpeedMbps == null
                                    ? _notReported(copy)
                                    : '${iface.linkSpeedMbps!.toStringAsFixed(0)} Mbps',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({required this.colors, required this.value});

  final ConsoleColors colors;
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.08;
    final rect = Rect.fromLTWH(
      stroke,
      stroke,
      size.width - stroke * 2,
      size.height - stroke * 2,
    );
    final bg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = colors.surfaceAlt;
    final fg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = _qualityTone(value).color(colors);
    canvas.drawArc(rect, 2.35, 4.7, false, bg);
    canvas.drawArc(rect, 2.35, 4.7 * value.clamp(0, 100) / 100, false, fg);
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) {
    return oldDelegate.value != value || oldDelegate.colors != colors;
  }
}

class _BarRow {
  const _BarRow(this.label, this.value, this.source);

  final String label;
  final double? value;
  final String? source;
}

class _BarPanel extends StatelessWidget {
  const _BarPanel({
    required this.color,
    required this.copy,
    required this.rows,
    required this.title,
    required this.unit,
  });

  final Color color;
  final AppCopy copy;
  final List<_BarRow> rows;
  final String title;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final values = rows.map((row) => row.value ?? 0).toList(growable: false);
    final max = values.isEmpty ? 0.0 : values.reduce((a, b) => a > b ? a : b);
    return AppPanel(
      child: SizedBox(
        height: 300,
        child: rows.isEmpty
            ? EmptyState(
                icon: Icons.stacked_bar_chart_rounded,
                title: title,
                description: _localized(
                  copy,
                  'Netdata apps.plugin 未上报进程组。',
                  'Netdata apps.plugin did not report process groups.',
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: Column(
                      children: [
                        for (final row in rows)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: _HorizontalBar(
                              row: row,
                              max: max,
                              color: color,
                              unit: unit,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _HorizontalBar extends StatelessWidget {
  const _HorizontalBar({
    required this.color,
    required this.max,
    required this.row,
    required this.unit,
  });

  final Color color;
  final double max;
  final _BarRow row;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final value = row.value ?? 0;
    final progress = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return Row(
      children: [
        SizedBox(
          width: 150,
          child: Text(
            row.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.consoleColors.textMuted,
              fontSize: 12,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              color: color,
              backgroundColor: context.consoleColors.surfaceAlt,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 68,
          child: Text(
            _value(value, unit),
            textAlign: TextAlign.end,
            style: TextStyle(
              color: context.consoleColors.text,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }
}

class _RecentSamplesTable extends StatelessWidget {
  const _RecentSamplesTable({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    final rows = payload.recentSamples.take(8).toList(growable: false);
    return _TablePanel(
      title: _localized(copy, '最近样本', 'Recent samples'),
      empty: _localized(copy, 'Netdata 暂无最近样本。', 'No recent Netdata samples.'),
      headers: ['time', 'CPU', 'MEM', 'DISK', 'RX', 'TX'],
      rows: [
        for (final row in rows)
          [
            _time(row['ts']),
            _percent(_asDouble(row['cpu_percent'])),
            _percent(_asDouble(row['memory_percent'])),
            _percent(_asDouble(row['disk_percent'])),
            _rate(_asDouble(row['network_rx_kbps'])),
            _rate(_asDouble(row['network_tx_kbps'])),
          ],
      ],
    );
  }
}

class _DiskTable extends StatelessWidget {
  const _DiskTable({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    return _TablePanel(
      title: _localized(copy, '磁盘与 NAS', 'Disk and NAS'),
      empty: _localized(
        copy,
        'Netdata 未上报磁盘挂载。',
        'Netdata did not report disk mounts.',
      ),
      headers: [
        _localized(copy, '名称', 'Name'),
        _localized(copy, '挂载点', 'Mount'),
        _localized(copy, '类型', 'Type'),
        _localized(copy, '已用 / 总量', 'Used / total'),
        _localized(copy, '使用率', 'Usage'),
        _localized(copy, '状态', 'Status'),
      ],
      rows: [
        for (final disk in payload.diskMounts)
          [
            disk.name,
            disk.mount,
            _diskKind(copy, disk),
            _capacityPair(copy, disk.usedGb, disk.totalGb),
            _percent(disk.percent),
            _diskStatus(copy, disk),
          ],
      ],
    );
  }
}

class _NetworkDetailsPanel extends StatelessWidget {
  const _NetworkDetailsPanel({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    final iface = _primaryNetworkInterface(payload);
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _NetworkTable(copy: copy, payload: payload),
          if (iface != null && _hasWifiDetails(iface)) ...[
            const SizedBox(height: 12),
            _WifiDetailsStrip(copy: copy, iface: iface),
          ],
        ],
      ),
    );
  }
}

class _NetworkTable extends StatelessWidget {
  const _NetworkTable({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    return _InlineTable(
      title: _localized(copy, '网络与 WiFi', 'Network and WiFi'),
      empty: _localized(
        copy,
        'Netdata 未上报网络接口。',
        'Netdata did not report network interfaces.',
      ),
      headers: [
        _localized(copy, '名称', 'Name'),
        'IP',
        _localized(copy, '接收', 'RX'),
        _localized(copy, '发送', 'TX'),
        _localized(copy, '信号', 'Signal'),
        _localized(copy, '状态', 'Status'),
      ],
      rows: [
        for (final iface in payload.networkInterfaces)
          [
            iface.name,
            iface.ip ?? _notReported(copy),
            _rateOrMissing(copy, iface.rxKbps),
            _rateOrMissing(copy, iface.txKbps),
            _signalLabel(copy, iface),
            _interfaceStatus(copy, iface),
          ],
      ],
    );
  }
}

class _WifiDetailsStrip extends StatelessWidget {
  const _WifiDetailsStrip({required this.copy, required this.iface});

  final AppCopy copy;
  final NetworkInterfaceMetric iface;

  @override
  Widget build(BuildContext context) {
    final items = [
      _DetailItem(Icons.wifi_rounded, 'SSID', iface.ssid),
      _DetailItem(
        Icons.graphic_eq_rounded,
        _localized(copy, '频段', 'Band'),
        iface.band,
      ),
      _DetailItem(
        Icons.speed_rounded,
        _localized(copy, '信道', 'Channel'),
        iface.channel?.toString(),
      ),
      _DetailItem(
        Icons.router_rounded,
        _localized(copy, '网关', 'Gateway'),
        iface.gateway,
      ),
      _DetailItem(
        Icons.public_rounded,
        'DNS',
        iface.dns.isEmpty ? null : iface.dns.join(', '),
      ),
    ].where((item) => item.value != null && item.value!.isNotEmpty).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: context.consoleColors.border),
        borderRadius: BorderRadius.circular(14),
        color: context.consoleColors.surfaceAlt.withValues(alpha: 0.45),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / items.length.clamp(1, 5);
            return Wrap(
              runSpacing: 12,
              children: [
                for (final item in items)
                  SizedBox(
                    width: width < 190 ? 190 : width,
                    child: Row(
                      children: [
                        Icon(
                          item.icon,
                          color: context.consoleColors.accent,
                          size: 20,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.label,
                                style: TextStyle(
                                  color: context.consoleColors.textDim,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.value!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.consoleColors.text,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DetailItem {
  const _DetailItem(this.icon, this.label, this.value);

  final IconData icon;
  final String label;
  final String? value;
}

class _ProcessGroupTable extends StatelessWidget {
  const _ProcessGroupTable({required this.copy, required this.payload});

  final AppCopy copy;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    return _TablePanel(
      title: _localized(copy, 'Netdata 进程组', 'Netdata process groups'),
      empty: _localized(
        copy,
        'Netdata apps.plugin 未上报进程组。',
        'Netdata apps.plugin did not report process groups.',
      ),
      headers: [
        _localized(copy, '进程组', 'Group'),
        'CPU',
        _localized(copy, '内存', 'Memory'),
        _localized(copy, 'CPU 图表', 'CPU chart'),
        _localized(copy, '内存图表', 'Memory chart'),
      ],
      rows: [
        for (final group in payload.processGroups)
          [
            group.label,
            _percent(group.cpuPercent),
            group.memoryMb == null
                ? '-'
                : '${group.memoryMb!.toStringAsFixed(1)} MB',
            group.cpuChart ?? '-',
            group.memoryChart ?? '-',
          ],
      ],
    );
  }
}

class _TablePanel extends StatelessWidget {
  const _TablePanel({
    required this.empty,
    required this.headers,
    required this.rows,
    required this.title,
  });

  final String empty;
  final List<String> headers;
  final List<List<String>> rows;
  final String title;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      child: _InlineTable(
        empty: empty,
        headers: headers,
        rows: rows,
        title: title,
      ),
    );
  }
}

class _InlineTable extends StatelessWidget {
  const _InlineTable({
    required this.empty,
    required this.headers,
    required this.rows,
    required this.title,
  });

  final String empty;
  final List<String> headers;
  final List<List<String>> rows;
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          EmptyState(
            icon: Icons.table_rows_rounded,
            title: title,
            description: empty,
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingTextStyle: TextStyle(
                color: colors.textDim,
                fontWeight: FontWeight.w800,
              ),
              dataTextStyle: TextStyle(color: colors.textMuted),
              columns: [
                for (final header in headers) DataColumn(label: Text(header)),
              ],
              rows: [
                for (final row in rows)
                  DataRow(
                    cells: [for (final cell in row) DataCell(Text(cell))],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _EventList extends StatelessWidget {
  const _EventList({
    required this.copy,
    required this.empty,
    required this.events,
    required this.title,
  });

  final AppCopy copy;
  final String empty;
  final List<MetricsEvent> events;
  final String title;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          if (events.isEmpty)
            EmptyState(
              icon: Icons.event_available_rounded,
              title: title,
              description: empty,
            )
          else
            for (final event in events)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  event.level == 'warn'
                      ? Icons.warning_rounded
                      : Icons.info_rounded,
                ),
                title: Text(
                  event.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(event.source),
              ),
        ],
      ),
    );
  }
}

class _SourcePanel extends StatelessWidget {
  const _SourcePanel({
    required this.copy,
    required this.loading,
    required this.payload,
  });

  final AppCopy copy;
  final bool loading;
  final MetricsPayload payload;

  @override
  Widget build(BuildContext context) {
    final tone = payload.sourceReachable ? StatusTone.good : StatusTone.warn;
    final missing = payload.missingCharts.take(6).join(', ');
    return AppPanel(
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          StatusPill(
            label: _localized(copy, '数据来源', 'Source'),
            value: payload.sourceReachable
                ? 'Netdata Agent'
                : _localized(copy, 'Netdata 不可达', 'Netdata unreachable'),
            tone: tone,
            busy: loading,
          ),
          if (payload.sourceComponents.contains('host_mount_snapshot'))
            StatusPill(
              label: _localized(copy, '容量来源', 'Capacity source'),
              value: _localized(copy, '主机挂载快照', 'Host mount snapshot'),
              tone: StatusTone.info,
            ),
          if (payload.sourceComponents.contains('host_network_snapshot'))
            StatusPill(
              label: _localized(copy, '接口来源', 'Interface source'),
              value: _localized(copy, '主机网络快照', 'Host network snapshot'),
              tone: StatusTone.info,
            ),
          if (payload.sourceLatencyMs != null)
            StatusPill(
              label: _localized(copy, '代理延迟', 'Proxy latency'),
              value: '${payload.sourceLatencyMs}ms',
              tone: StatusTone.info,
            ),
          if (missing.isNotEmpty)
            StatusPill(
              label: _localized(copy, '缺少图表', 'Missing charts'),
              value: missing,
              tone: StatusTone.warn,
            ),
          if (payload.error != null)
            StatusPill(
              label: _localized(copy, '错误', 'Error'),
              value: payload.error!,
              tone: StatusTone.bad,
            ),
        ],
      ),
    );
  }
}

class _KeyValue extends StatelessWidget {
  const _KeyValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Text(label, style: TextStyle(color: context.consoleColors.textDim)),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: context.consoleColors.text,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendCard {
  const _TrendCard({
    required this.detail,
    required this.icon,
    required this.label,
    required this.tone,
    required this.value,
  });

  final String label;
  final String value;
  final String detail;
  final IconData icon;
  final StatusTone tone;
}

bool _viewHasData(MetricsPayload payload, MetricsView view) {
  return switch (view) {
    MetricsView.overview =>
      payload.cards.isNotEmpty ||
          _seriesByIds(payload, const [
            'cpu_percent',
            'memory_percent',
            'disk_percent',
          ]).isNotEmpty ||
          payload.recentSamples.isNotEmpty,
    MetricsView.disk =>
      payload.diskMounts.isNotEmpty ||
          _seriesByPrefix(payload, const [
            'disk_read',
            'disk_write',
            'disk_await',
          ]).isNotEmpty,
    MetricsView.network =>
      payload.networkInterfaces.isNotEmpty ||
          _seriesByPrefix(payload, const ['network_']).isNotEmpty,
    MetricsView.processes =>
      payload.processGroups.isNotEmpty || payload.series.isNotEmpty,
  };
}

List<_TrendCard> _overviewCards(AppCopy copy, MetricsPayload payload) {
  return [
    ?_card(
      copy,
      payload.card('cpu'),
      Icons.memory_rounded,
      'CPU',
      _localized(copy, 'Netdata system.cpu', 'Netdata system.cpu'),
    ),
    ?_card(
      copy,
      payload.card('memory'),
      Icons.storage_rounded,
      _localized(copy, '内存', 'Memory'),
      _localized(copy, 'Netdata system.ram', 'Netdata system.ram'),
    ),
    ?_card(
      copy,
      payload.card('disk'),
      Icons.disc_full_rounded,
      _localized(copy, '磁盘', 'Disk'),
      _localized(copy, 'Netdata disk_space./', 'Netdata disk_space./'),
    ),
    ?_card(
      copy,
      payload.card('latency'),
      Icons.network_ping_rounded,
      _localized(copy, '代理延迟', 'Proxy latency'),
      _localized(copy, 'Control Agent 到 Netdata', 'Control Agent to Netdata'),
    ),
  ];
}

List<_TrendCard> _diskCards(AppCopy copy, MetricsPayload payload) {
  final root = _primaryDiskMount(payload);
  final nasMounts = payload.diskMounts.where((mount) => mount.isNas).toList();
  final hasMountMetadata = payload.diskMounts.any(
    (mount) =>
        mount.kind != null || mount.filesystem != null || mount.status != null,
  );
  final total =
      root?.totalGb ?? _sumNullable([root?.usedGb, root?.availableGb]);
  return [
    if (root?.percent != null)
      _TrendCard(
        label: _localized(copy, '磁盘占用', 'Disk usage'),
        value: _percent(root?.percent),
        detail: _capacityPair(copy, root?.usedGb, total),
        icon: Icons.disc_full_rounded,
        tone: _loadTone(root?.percent),
      ),
    if (root?.usedGb != null)
      _TrendCard(
        label: _localized(copy, '已用容量', 'Used capacity'),
        value: total == null
            ? '${root!.usedGb!.toStringAsFixed(1)} GB'
            : '${root!.usedGb!.toStringAsFixed(1)} / ${total.toStringAsFixed(1)} GB',
        detail:
            '${_localized(copy, '可用', 'Available')} ${root.availableGb == null ? _notReported(copy) : '${root.availableGb!.toStringAsFixed(1)} GB'}',
        icon: Icons.pie_chart_rounded,
        tone: StatusTone.info,
      ),
    if (nasMounts.isNotEmpty || hasMountMetadata)
      _TrendCard(
        label: _localized(copy, 'NAS 挂载状态', 'NAS mount status'),
        value: nasMounts.isEmpty
            ? _localized(copy, '未挂载', 'Not mounted')
            : _localized(copy, '正常', 'Healthy'),
        detail: nasMounts.isEmpty
            ? _localized(copy, '未检测到 NAS 挂载', 'No NAS mount detected')
            : _localized(copy, '所有挂载点运行正常', 'All mount points are mounted'),
        icon: Icons.dns_rounded,
        tone: nasMounts.isEmpty ? StatusTone.idle : StatusTone.good,
      ),
    if (_seriesByIds(payload, const ['disk_await_read_ms']).isNotEmpty)
      _TrendCard(
        label: _localized(copy, 'IO 延迟', 'IO await'),
        value: _latestSeriesValue(payload, 'disk_await_read_ms', 'ms'),
        detail: 'disk_await.*',
        icon: Icons.speed_rounded,
        tone: StatusTone.info,
      ),
  ];
}

List<_TrendCard> _networkCards(AppCopy copy, MetricsPayload payload) {
  final iface = _primaryNetworkInterface(payload);
  return [
    if (iface?.signalPercent != null)
      _TrendCard(
        label: _localized(copy, 'Wi-Fi 信号', 'Wi-Fi signal'),
        value: _percent(iface?.signalPercent),
        detail: iface!.signalDbm == null
            ? iface.name
            : '${iface.name} · ${iface.signalDbm!.toStringAsFixed(0)} dBm',
        icon: Icons.wifi_rounded,
        tone: _loadTone(100 - (iface.signalPercent ?? 0)),
      )
    else if (iface != null)
      _TrendCard(
        label: _localized(copy, '接口', 'Interface'),
        value: iface.name,
        detail: iface.sourceChart ?? _notReported(copy),
        icon: Icons.wifi_rounded,
        tone: iface.sourceChart == null ? StatusTone.idle : StatusTone.good,
      ),
    if (iface?.txKbps != null)
      _TrendCard(
        label: _localized(copy, '上传', 'Upload'),
        value: _rate(iface?.txKbps),
        detail: iface!.sourceChart ?? 'net.*',
        icon: Icons.arrow_upward_rounded,
        tone: StatusTone.info,
      ),
    if (iface?.rxKbps != null)
      _TrendCard(
        label: _localized(copy, '下载', 'Download'),
        value: _rate(iface?.rxKbps),
        detail: iface!.sourceChart ?? 'net.*',
        icon: Icons.arrow_downward_rounded,
        tone: StatusTone.info,
      ),
    if (iface?.latencyMs != null)
      _TrendCard(
        label: _localized(copy, '连接延迟', 'Connection latency'),
        value: '${iface!.latencyMs!.toStringAsFixed(0)}ms',
        detail: iface.gateway == null
            ? _localized(copy, '网关 ping', 'Gateway ping')
            : '${_localized(copy, '网关', 'Gateway')} ${iface.gateway}',
        icon: Icons.network_ping_rounded,
        tone: StatusTone.info,
      ),
  ];
}

List<_TrendCard> _processCards(AppCopy copy, MetricsPayload payload) {
  final topCpu = payload.processGroups.isEmpty
      ? null
      : payload.processGroups.first;
  final topMem = payload.processGroups.toList()
    ..sort((a, b) => (b.memoryMb ?? 0).compareTo(a.memoryMb ?? 0));
  return [
    if (payload.processGroups.isNotEmpty)
      _TrendCard(
        label: _localized(copy, '进程组数', 'Process groups'),
        value: '${payload.processGroups.length}',
        detail: _localized(copy, 'Netdata apps.plugin', 'Netdata apps.plugin'),
        icon: Icons.format_list_numbered_rounded,
        tone: StatusTone.good,
      ),
    if (topCpu?.cpuPercent != null)
      _TrendCard(
        label: _localized(copy, 'CPU 最高进程组', 'Top CPU group'),
        value: topCpu!.label,
        detail: _percent(topCpu.cpuPercent),
        icon: Icons.speed_rounded,
        tone: StatusTone.warn,
      ),
    if (topMem.isNotEmpty && topMem.first.memoryMb != null)
      _TrendCard(
        label: _localized(copy, '内存最高进程组', 'Top memory group'),
        value: topMem.first.label,
        detail: '${topMem.first.memoryMb!.toStringAsFixed(1)} MB',
        icon: Icons.memory_rounded,
        tone: StatusTone.warn,
      ),
  ];
}

_TrendCard? _card(
  AppCopy copy,
  MetricCardData? data,
  IconData icon,
  String label,
  String detail,
) {
  if (data?.value == null) return null;
  return _TrendCard(
    label: label,
    value: _value(data!.value, data.unit),
    detail: detail,
    icon: icon,
    tone: _loadTone(data.unit == '%' ? data.value : null),
  );
}

List<MetricSeries> _seriesByIds(MetricsPayload payload, List<String> ids) {
  return [
    for (final id in ids)
      for (final item in payload.series)
        if (item.id == id) item,
  ];
}

List<MetricSeries> _seriesByPrefix(
  MetricsPayload payload,
  List<String> prefixes,
) {
  return [
    for (final item in payload.series)
      if (prefixes.any(item.id.startsWith)) item,
  ];
}

String _latestSeriesValue(MetricsPayload payload, String id, String unit) {
  for (final item in payload.series) {
    if (item.id == id) return _value(item.latest, unit);
  }
  return '-';
}

DiskMountMetric? _primaryDiskMount(MetricsPayload payload) {
  for (final mount in payload.diskMounts) {
    if (mount.mount == '/') return mount;
  }
  for (final mount in payload.diskMounts) {
    if (mount.percent != null || mount.usedGb != null) return mount;
  }
  return payload.diskMounts.isEmpty ? null : payload.diskMounts.first;
}

NetworkInterfaceMetric? _primaryNetworkInterface(MetricsPayload payload) {
  for (final iface in payload.networkInterfaces) {
    if (iface.name.startsWith('wl') &&
        (iface.status == 'connected' || iface.sourceChart != null)) {
      return iface;
    }
  }
  for (final iface in payload.networkInterfaces) {
    if (iface.rxKbps != null || iface.txKbps != null) return iface;
  }
  return payload.networkInterfaces.isEmpty
      ? null
      : payload.networkInterfaces.first;
}

List<MetricsEvent> _diskEvents(MetricsPayload payload) {
  return payload.events
      .where(
        (event) =>
            event.source == 'netdata' ||
            event.source == 'mount' ||
            event.message.toLowerCase().contains('disk') ||
            event.message.toLowerCase().contains('nas'),
      )
      .toList(growable: false);
}

double? _sumNullable(List<double?> values) {
  var total = 0.0;
  var found = false;
  for (final value in values) {
    if (value == null) continue;
    total += value;
    found = true;
  }
  return found ? total : null;
}

String _capacityPair(AppCopy copy, double? used, double? total) {
  if (used == null && total == null) return _notReported(copy);
  if (used == null) {
    return '${_notReported(copy)} / ${total!.toStringAsFixed(1)} GB';
  }
  if (total == null) return '${used.toStringAsFixed(1)} GB';
  return '${used.toStringAsFixed(1)} / ${total.toStringAsFixed(1)} GB';
}

String _diskKind(AppCopy copy, DiskMountMetric disk) {
  final parts = [
    if (disk.kind != null) disk.kind,
    if (disk.filesystem != null) disk.filesystem,
  ].whereType<String>().toList(growable: false);
  return parts.isEmpty ? _notReported(copy) : parts.join(' · ');
}

String _diskStatus(AppCopy copy, DiskMountMetric disk) {
  if (disk.status == null) return _notReported(copy);
  if (disk.status == 'mounted') return _localized(copy, '正常', 'Healthy');
  return disk.status!;
}

String _rateOrMissing(AppCopy copy, double? value) {
  return value == null ? _notReported(copy) : _rate(value);
}

String _signalLabel(AppCopy copy, NetworkInterfaceMetric iface) {
  if (iface.signalPercent == null && iface.signalDbm == null) {
    return _notReported(copy);
  }
  if (iface.signalPercent == null) {
    return '${iface.signalDbm!.toStringAsFixed(0)} dBm';
  }
  if (iface.signalDbm == null) return _percent(iface.signalPercent);
  return '${_percent(iface.signalPercent)} (${iface.signalDbm!.toStringAsFixed(0)} dBm)';
}

String _interfaceStatus(AppCopy copy, NetworkInterfaceMetric iface) {
  if (iface.status == null) return _notReported(copy);
  if (iface.status == 'connected') return _localized(copy, '已连接', 'Connected');
  if (iface.status == 'up') return _localized(copy, '在线', 'Online');
  return iface.status!;
}

bool _hasWifiDetails(NetworkInterfaceMetric iface) {
  return iface.ssid != null ||
      iface.band != null ||
      iface.channel != null ||
      iface.gateway != null ||
      iface.dns.isNotEmpty;
}

double _connectionScore(NetworkInterfaceMetric iface) {
  final scores = <double>[];
  if (iface.signalPercent != null) {
    scores.add(iface.signalPercent!.clamp(0, 100).toDouble());
  }
  if (iface.latencyMs != null) {
    scores.add((100 - iface.latencyMs! / 2).clamp(0, 100).toDouble());
  }
  if (iface.packetLossPercent != null) {
    scores.add((100 - iface.packetLossPercent! * 5).clamp(0, 100).toDouble());
  }
  if (iface.linkSpeedMbps != null) {
    scores.add((iface.linkSpeedMbps! / 150 * 100).clamp(0, 100).toDouble());
  }
  if (scores.isEmpty) return 0;
  return scores.reduce((a, b) => a + b) / scores.length;
}

String _qualityLabel(AppCopy copy, double score) {
  if (score >= 90) return _localized(copy, '极佳', 'Excellent');
  if (score >= 75) return _localized(copy, '优秀', 'Great');
  if (score >= 55) return _localized(copy, '良好', 'Good');
  return _localized(copy, '较差', 'Poor');
}

StatusTone _qualityTone(double score) {
  if (score >= 75) return StatusTone.good;
  if (score >= 55) return StatusTone.warn;
  return StatusTone.bad;
}

String _latestPointTime(MetricsPayload payload) {
  DateTime? latest;
  for (final series in payload.series) {
    for (final point in series.points) {
      if (latest == null || point.timestamp.isAfter(latest)) {
        latest = point.timestamp;
      }
    }
  }
  if (latest == null) return '-';
  return '${latest.hour.toString().padLeft(2, '0')}:${latest.minute.toString().padLeft(2, '0')}:${latest.second.toString().padLeft(2, '0')}';
}

String _notReported(AppCopy copy) => _localized(copy, '未上报', 'Not reported');

String _viewLabel(AppCopy copy, MetricsView view) {
  return switch (view) {
    MetricsView.overview => _localized(copy, '系统概览', 'System overview'),
    MetricsView.disk => _localized(copy, '磁盘与 NAS', 'Disk & NAS'),
    MetricsView.network => _localized(copy, '网络与 WiFi', 'Network & WiFi'),
    MetricsView.processes => _localized(copy, '进程', 'Processes'),
  };
}

String _rangeLabel(AppCopy copy, MetricsRange range) {
  if (copy.language == AppLanguage.zh) return range.zhLabel;
  return switch (range) {
    MetricsRange.live => 'Live',
    MetricsRange.fiveMinutes => '5 minutes',
    MetricsRange.thirtyMinutes => '30 minutes',
    MetricsRange.oneHour => '1 hour',
    MetricsRange.sixHours => '6 hours',
    MetricsRange.day => '24 hours',
  };
}

String _localized(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}

String _value(double? value, String unit) {
  if (value == null) return '-';
  if (unit == '%') return _percent(value);
  if (unit.toLowerCase() == 'ms') return '${value.toStringAsFixed(0)}ms';
  if (unit.toUpperCase() == 'MB') return '${value.toStringAsFixed(1)} MB';
  if (unit.isEmpty) return value.toStringAsFixed(1);
  return '${value.toStringAsFixed(1)} $unit';
}

String _percent(double? value) =>
    value == null ? '-' : '${value.clamp(0, 999).toStringAsFixed(0)}%';

String _rate(double? value) =>
    value == null ? '-' : '${value.toStringAsFixed(1)} KB/s';

String _time(Object? value) {
  final number = _asDouble(value);
  if (number == null) return '-';
  final ms = number < 100000000000 ? number * 1000 : number;
  final date = DateTime.fromMillisecondsSinceEpoch(ms.round());
  return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}:${date.second.toString().padLeft(2, '0')}';
}

double? _asDouble(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

StatusTone _loadTone(double? percent) {
  if (percent == null) return StatusTone.idle;
  if (percent >= 90) return StatusTone.bad;
  if (percent >= 75) return StatusTone.warn;
  return StatusTone.good;
}

Color _seriesColor(int index) {
  const colors = [
    Color(0xFF7C6CFF),
    Color(0xFF35D07F),
    Color(0xFFF8B84E),
    Color(0xFF22D3EE),
    Color(0xFFFB7185),
    Color(0xFFA78BFA),
    Color(0xFF60A5FA),
    Color(0xFF84CC16),
    Color(0xFFF472B6),
    Color(0xFF2DD4BF),
  ];
  return colors[index % colors.length];
}
