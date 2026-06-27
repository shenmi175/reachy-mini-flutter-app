import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../features/overview/overview_controller.dart';
import '../../services/monitoring/live_models.dart';
import '../../services/monitoring/telemetry_models.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'live_monitoring_controller.dart';

enum TrendTab { overview, diskNas, networkWifi, processes }

class TrendsPage extends StatefulWidget {
  const TrendsPage({
    super.key,
    required this.copy,
    required this.liveState,
    required this.overviewState,
  });

  final AppCopy copy;
  final LiveMonitoringState liveState;
  final OverviewState overviewState;

  @override
  State<TrendsPage> createState() => _TrendsPageState();
}

class _TrendsPageState extends State<TrendsPage> {
  TrendTab _tab = TrendTab.overview;
  ProcessSortKey _sortBy = ProcessSortKey.cpu;
  ProcessRow? _selectedProcess;
  final TextEditingController _queryController = TextEditingController();

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final history = widget.liveState.history.isNotEmpty
        ? widget.liveState.history
        : _fallbackHistory(widget.overviewState);
    final metrics = _latestMetrics(widget.liveState, history);
    final processes = _processRows(widget.liveState, widget.overviewState);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppPanel(
          child: SegmentedTabs<TrendTab>(
            selected: _tab,
            values: TrendTab.values,
            labelBuilder: (tab) => _tabLabel(copy, tab),
            onChanged: (tab) => setState(() => _tab = tab),
          ),
        ),
        const SizedBox(height: 14),
        switch (_tab) {
          TrendTab.overview => _OverviewTab(
            copy: copy,
            history: history,
            liveState: widget.liveState,
            metrics: metrics,
          ),
          TrendTab.diskNas => _DiskNasTab(
            copy: copy,
            history: history,
            metrics: metrics,
          ),
          TrendTab.networkWifi => _NetworkWifiTab(
            copy: copy,
            history: history,
            metrics: metrics,
          ),
          TrendTab.processes => _ProcessesTab(
            copy: copy,
            queryController: _queryController,
            rows: processes,
            selected: _selectedProcess,
            sortBy: _sortBy,
            onSelected: (row) => setState(() => _selectedProcess = row),
            onSortByChanged: (sortBy) => setState(() => _sortBy = sortBy),
          ),
        },
        const SizedBox(height: 14),
        StatusPill(
          icon: Icons.sync_rounded,
          label: _localizedText(copy, '轮询', 'Polling'),
          value: widget.liveState.isLive
              ? _localizedText(copy, '30 秒校准', '30s reconcile')
              : widget.overviewState.lastUpdated == null
              ? _localizedText(copy, '等待备用轮询', 'fallback waiting')
              : _localizedText(copy, '备用轮询已启用', 'fallback active'),
          tone: widget.liveState.isLive ? StatusTone.good : StatusTone.warn,
          expanded: true,
        ),
      ],
    );
  }
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({
    required this.copy,
    required this.history,
    required this.liveState,
    required this.metrics,
  });

  final AppCopy copy;
  final List<TrendPoint> history;
  final LiveMonitoringState liveState;
  final SystemMetrics? metrics;

  @override
  Widget build(BuildContext context) {
    final metricV2 = metrics?.v2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetricGrid(copy: copy, metrics: metrics, liveState: liveState),
        const SizedBox(height: 14),
        if (history.isEmpty)
          AppPanel(
            child: EmptyState(
              icon: Icons.show_chart_rounded,
              title: copy.monitoring.waitingSamples,
              description: copy.monitoring.waitingSamplesDetail,
              action: StatusPill(
                label: copy.liveStateLabel,
                value: _connectionLabel(liveState.connection, copy),
                tone: _connectionTone(liveState.connection),
              ),
            ),
          )
        else
          _ChartGrid(
            children: [
              _ChartPanel(
                copy: copy,
                title: copy.monitoring.systemTrends,
                history: history,
                min: 0,
                max: 100,
                unit: '%',
                series: [
                  TrendSeries(
                    copy.monitoring.cpu,
                    const Color(0xFF7DD3FC),
                    (p) => p.cpuPercent,
                  ),
                  TrendSeries(
                    copy.monitoring.memory,
                    const Color(0xFF35D07F),
                    (p) => p.memoryPercent,
                  ),
                  TrendSeries(
                    copy.monitoring.disk,
                    const Color(0xFFF8B84E),
                    (p) => p.diskPercent,
                  ),
                  TrendSeries(
                    copy.monitoring.signal,
                    const Color(0xFFA78BFA),
                    (p) => p.wifiSignalPercent,
                  ),
                ],
              ),
              _ChartPanel(
                copy: copy,
                title: copy.monitoring.motionLatency,
                history: history,
                series: [
                  TrendSeries(
                    'poll ms',
                    const Color(0xFFA78BFA),
                    (p) => p.pollLatencyMs?.toDouble(),
                  ),
                  TrendSeries(
                    'motor',
                    const Color(0xFFFB7185),
                    (p) => p.motorMean,
                  ),
                  TrendSeries('yaw', const Color(0xFF22D3EE), (p) => p.headYaw),
                  TrendSeries(
                    'pitch',
                    const Color(0xFF84CC16),
                    (p) => p.headPitch,
                  ),
                ],
              ),
              _ChartPanel(
                copy: copy,
                title: copy.monitoring.coreLoad,
                history: history,
                min: 0,
                max: 100,
                unit: '%',
                series: _coreSeries(metricV2),
                emptyMessage: metricV2?.cpuCores.isEmpty == true
                    ? copy.monitoring.notProvided
                    : null,
              ),
            ],
          ),
        const SizedBox(height: 14),
        _RecentSamples(copy: copy, history: history),
      ],
    );
  }
}

class _DiskNasTab extends StatelessWidget {
  const _DiskNasTab({
    required this.copy,
    required this.history,
    required this.metrics,
  });

  final AppCopy copy;
  final List<TrendPoint> history;
  final SystemMetrics? metrics;

  @override
  Widget build(BuildContext context) {
    final disks = metrics?.v2?.disks ?? const <DiskMetric>[];
    return _ChartGrid(
      children: [
        _ChartPanel(
          copy: copy,
          title: copy.monitoring.diskIo,
          history: history,
          series: [
            TrendSeries(
              copy.monitoring.read,
              const Color(0xFF7DD3FC),
              (p) => p.diskReadKbps,
            ),
            TrendSeries(
              copy.monitoring.write,
              const Color(0xFFF8B84E),
              (p) => p.diskWriteKbps,
            ),
          ],
        ),
        AppPanel(
          child: _SimpleTable(
            copy: copy,
            title: copy.monitoring.diskNas,
            empty: copy.monitoring.notProvided,
            headers: [
              copy.control.name,
              copy.monitoring.mount,
              copy.monitoring.disk,
              copy.monitoring.totalUsed,
            ],
            rows: [
              for (final disk in disks)
                [
                  disk.name,
                  disk.mount ?? '-',
                  _percent(disk.percent, copy),
                  '${_gb(disk.usedGb)} / ${_gb(disk.totalGb)} GB',
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _NetworkWifiTab extends StatelessWidget {
  const _NetworkWifiTab({
    required this.copy,
    required this.history,
    required this.metrics,
  });

  final AppCopy copy;
  final List<TrendPoint> history;
  final SystemMetrics? metrics;

  @override
  Widget build(BuildContext context) {
    final networks = metrics?.v2?.network ?? const <NetworkMetric>[];
    return _ChartGrid(
      children: [
        _ChartPanel(
          copy: copy,
          title: copy.monitoring.networkTraffic,
          history: history,
          series: [
            TrendSeries(
              copy.monitoring.rx,
              const Color(0xFF35D07F),
              (p) => p.networkRxKbps,
            ),
            TrendSeries(
              copy.monitoring.tx,
              const Color(0xFFA78BFA),
              (p) => p.networkTxKbps,
            ),
            TrendSeries(
              copy.monitoring.signal,
              const Color(0xFFF8B84E),
              (p) => p.wifiSignalPercent,
            ),
          ],
        ),
        AppPanel(
          child: _SimpleTable(
            copy: copy,
            title: copy.monitoring.networkWifi,
            empty: copy.monitoring.notProvided,
            headers: [
              copy.control.name,
              'IP',
              copy.monitoring.rx,
              copy.monitoring.tx,
              copy.monitoring.signal,
            ],
            rows: [
              for (final network in networks)
                [
                  network.name,
                  network.address ?? network.ssid ?? '-',
                  _rate(network.rxKbps),
                  _rate(network.txKbps),
                  _percent(network.signalPercent, copy),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ProcessesTab extends StatefulWidget {
  const _ProcessesTab({
    required this.copy,
    required this.onSelected,
    required this.onSortByChanged,
    required this.queryController,
    required this.rows,
    required this.selected,
    required this.sortBy,
  });

  final AppCopy copy;
  final ValueChanged<ProcessRow?> onSelected;
  final ValueChanged<ProcessSortKey> onSortByChanged;
  final TextEditingController queryController;
  final List<ProcessRow> rows;
  final ProcessRow? selected;
  final ProcessSortKey sortBy;

  @override
  State<_ProcessesTab> createState() => _ProcessesTabState();
}

class _ProcessesTabState extends State<_ProcessesTab> {
  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final rows = filterAndSortProcessRows(
      widget.rows,
      widget.queryController.text,
      widget.sortBy,
    );
    final topCpu = topProcessByCpu(widget.rows);
    final topMemory = topProcessByMemory(widget.rows);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 980
                ? 4
                : constraints.maxWidth > 640
                ? 2
                : 1;
            return GridView.count(
              crossAxisCount: columns,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              childAspectRatio: columns == 1 ? 2.9 : 1.85,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                MetricCard(
                  icon: Icons.format_list_numbered_rounded,
                  label: copy.monitoring.processCount,
                  value: widget.rows.isEmpty ? '-' : '${widget.rows.length}',
                  detail: copy.status.agentApi,
                  tone: widget.rows.isEmpty ? StatusTone.idle : StatusTone.good,
                ),
                MetricCard(
                  icon: Icons.speed_rounded,
                  label: copy.monitoring.topCpuProcess,
                  value: topCpu?.name ?? '-',
                  detail: topCpu == null
                      ? copy.unavailable
                      : '${_percent(topCpu.cpuPercent, copy)} / PID ${topCpu.pid}',
                  tone: topCpu == null ? StatusTone.idle : StatusTone.warn,
                ),
                MetricCard(
                  icon: Icons.memory_rounded,
                  label: copy.monitoring.topMemoryProcess,
                  value: topMemory?.name ?? '-',
                  detail: topMemory == null
                      ? copy.unavailable
                      : '${_mb(topMemory.memoryRssMb)} / ${_percent(topMemory.memoryPercent, copy)}',
                  tone: topMemory == null ? StatusTone.idle : StatusTone.warn,
                ),
                MetricCard(
                  icon: Icons.source_rounded,
                  label: copy.monitoring.processDataSource,
                  value: widget.rows.isEmpty ? copy.unavailable : copy.online,
                  detail: copy.monitoring.processReadOnlyNote,
                  tone: widget.rows.isEmpty ? StatusTone.idle : StatusTone.good,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                copy.monitoring.processAnalysis,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                copy.monitoring.processAnalysisSubtitle,
                style: TextStyle(color: context.consoleColors.textMuted),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 320,
                    child: TextField(
                      controller: widget.queryController,
                      decoration: InputDecoration(
                        labelText: copy.monitoring.searchProcess,
                        hintText: copy.monitoring.searchProcessPlaceholder,
                        prefixIcon: const Icon(Icons.search_rounded),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  DropdownButton<ProcessSortKey>(
                    value: widget.sortBy,
                    items: [
                      for (final key in ProcessSortKey.values)
                        DropdownMenuItem(
                          value: key,
                          child: Text(_sortLabel(copy, key)),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) widget.onSortByChanged(value);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (rows.isEmpty)
                EmptyState(
                  icon: Icons.list_alt_rounded,
                  title: copy.monitoring.noProcessRows,
                  description: copy.monitoring.processReadOnlyNote,
                )
              else
                _ProcessTable(
                  copy: copy,
                  rows: rows,
                  selected: widget.selected,
                  onSelected: widget.onSelected,
                ),
              const SizedBox(height: 12),
              _ProcessDetail(copy: copy, row: widget.selected),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({
    required this.copy,
    required this.liveState,
    required this.metrics,
  });

  final AppCopy copy;
  final LiveMonitoringState liveState;
  final SystemMetrics? metrics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 980
            ? 4
            : constraints.maxWidth > 640
            ? 2
            : 1;
        return GridView.count(
          crossAxisCount: columns,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: columns == 1
              ? 2.8
              : columns == 2
              ? 1.7
              : 1.5,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            MetricCard(
              icon: Icons.memory_rounded,
              label: copy.monitoring.cpu,
              value: _percent(metrics?.cpuPercent, copy),
              detail: _metricDetail(metrics, copy),
              tone: _loadTone(metrics?.cpuPercent),
            ),
            MetricCard(
              icon: Icons.storage_rounded,
              label: copy.monitoring.memory,
              value: _percent(metrics?.memoryPercent, copy),
              detail: _metricDetail(metrics, copy),
              tone: _loadTone(metrics?.memoryPercent),
            ),
            MetricCard(
              icon: Icons.disc_full_rounded,
              label: copy.monitoring.disk,
              value: _percent(metrics?.diskPercent, copy),
              detail: _metricDetail(metrics, copy),
              tone: _loadTone(metrics?.diskPercent),
            ),
            MetricCard(
              icon: Icons.network_ping_rounded,
              label: copy.monitoring.latency,
              value: metrics?.latencyMs == null
                  ? copy.probing
                  : '${metrics!.latencyMs}ms',
              detail: _connectionLabel(liveState.connection, copy),
              tone: _latencyTone(metrics?.latencyMs),
            ),
          ],
        );
      },
    );
  }
}

class _ChartGrid extends StatelessWidget {
  const _ChartGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 1080 ? 2 : 1;
        return GridView.count(
          crossAxisCount: columns,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: columns == 1 ? 2.2 : 1.35,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: children,
        );
      },
    );
  }
}

class _ChartPanel extends StatelessWidget {
  const _ChartPanel({
    required this.copy,
    required this.history,
    required this.series,
    required this.title,
    this.emptyMessage,
    this.max,
    this.min,
    this.unit = '',
  });

  final AppCopy copy;
  final String? emptyMessage;
  final List<TrendPoint> history;
  final double? max;
  final double? min;
  final List<TrendSeries> series;
  final String title;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final hasData = history.any(
      (point) => series.any((item) => item.value(point) != null),
    );
    return AppPanel(
      child: hasData
          ? Column(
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
                  child: CustomPaint(
                    painter: _TrendChartPainter(
                      history: history,
                      max: max,
                      min: min,
                      series: series,
                      unit: unit,
                      colors: context.consoleColors,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in series)
                      _LegendItem(color: item.color, label: item.label),
                  ],
                ),
              ],
            )
          : EmptyState(
              icon: Icons.show_chart_rounded,
              title: title,
              description: emptyMessage ?? copy.monitoring.waitingSamplesDetail,
            ),
    );
  }
}

class TrendSeries {
  const TrendSeries(this.label, this.color, this.value);

  final String label;
  final Color color;
  final double? Function(TrendPoint point) value;
}

class _TrendChartPainter extends CustomPainter {
  const _TrendChartPainter({
    required this.colors,
    required this.history,
    required this.series,
    required this.unit,
    this.max,
    this.min,
  });

  final ConsoleColors colors;
  final List<TrendPoint> history;
  final double? max;
  final double? min;
  final List<TrendSeries> series;
  final String unit;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTWH(42, 8, size.width - 50, size.height - 30);
    final values = [
      for (final point in history)
        for (final item in series)
          if (item.value(point) != null) item.value(point)!,
    ];
    if (values.isEmpty || plot.width <= 0 || plot.height <= 0) return;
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
      ..color = colors.border.withValues(alpha: 0.65)
      ..strokeWidth = 1;

    for (final step in const [0, 0.25, 0.5, 0.75, 1.0]) {
      final y = plot.bottom - plot.height * step;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final label = '${(minValue + span * step).toStringAsFixed(0)}$unit';
      _drawText(canvas, label, Offset(0, y - 8), colors.textDim);
    }

    for (final item in series) {
      _drawSeries(canvas, plot, item, minValue, span);
    }
  }

  void _drawSeries(
    Canvas canvas,
    Rect plot,
    TrendSeries item,
    double minValue,
    double span,
  ) {
    final points = <Offset>[];
    for (var i = 0; i < history.length; i += 1) {
      final value = item.value(history[i]);
      if (value == null) continue;
      final x = history.length == 1
          ? plot.center.dx
          : plot.left + (plot.width * i / (history.length - 1));
      final normalized = ((value - minValue) / span).clamp(0, 1).toDouble();
      points.add(Offset(x, plot.bottom - plot.height * normalized));
    }
    if (points.isEmpty) return;
    final paint = Paint()
      ..color = item.color
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dotPaint = Paint()..color = item.color;
    if (points.length == 1) {
      canvas.drawCircle(points.single, 5, dotPaint);
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, paint);
    for (final point in points) {
      canvas.drawCircle(point, 3, dotPaint);
    }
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
  bool shouldRepaint(covariant _TrendChartPainter oldDelegate) {
    return oldDelegate.history != history ||
        oldDelegate.series != series ||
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
    final colors = context.consoleColors;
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
            color: colors.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _RecentSamples extends StatelessWidget {
  const _RecentSamples({required this.copy, required this.history});

  final AppCopy copy;
  final List<TrendPoint> history;

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) return const SizedBox.shrink();
    final colors = context.consoleColors;
    final samples = history.reversed.take(10).toList(growable: false);
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            copy.monitoring.recentSamples,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          for (final point in samples)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 74,
                    child: Text(
                      TimeOfDay.fromDateTime(point.timestamp).format(context),
                      style: TextStyle(color: colors.textDim, fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: _SampleBar(
                      copy: copy,
                      label: 'CPU',
                      value: point.cpuPercent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SampleBar(
                      copy: copy,
                      label: 'MEM',
                      value: point.memoryPercent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  StatusPill(
                    label: copy.status.agentApi,
                    value: point.agentOnline == true
                        ? 'OK'
                        : copy.status.pollingFallback,
                    tone: point.agentOnline == true
                        ? StatusTone.good
                        : StatusTone.warn,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SampleBar extends StatelessWidget {
  const _SampleBar({
    required this.copy,
    required this.label,
    required this.value,
  });

  final AppCopy copy;
  final String label;
  final double? value;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final progress = value == null ? 0.0 : value!.clamp(0, 100) / 100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: colors.textDim,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Spacer(),
            Text(
              _percent(value, copy),
              style: TextStyle(color: colors.textMuted, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            minHeight: 8,
            value: progress,
            backgroundColor: colors.surfaceAlt,
          ),
        ),
      ],
    );
  }
}

class _SimpleTable extends StatelessWidget {
  const _SimpleTable({
    required this.copy,
    required this.empty,
    required this.headers,
    required this.rows,
    required this.title,
  });

  final AppCopy copy;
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
            title: empty,
            description: copy.monitoring.waitingSamplesDetail,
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

class _ProcessTable extends StatelessWidget {
  const _ProcessTable({
    required this.copy,
    required this.onSelected,
    required this.rows,
    required this.selected,
  });

  final AppCopy copy;
  final ValueChanged<ProcessRow?> onSelected;
  final List<ProcessRow> rows;
  final ProcessRow? selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingTextStyle: TextStyle(
          color: colors.textDim,
          fontWeight: FontWeight.w800,
        ),
        dataTextStyle: TextStyle(color: colors.textMuted),
        columns: [
          const DataColumn(label: Text('PID')),
          DataColumn(label: Text(copy.control.name)),
          DataColumn(label: Text(copy.monitoring.cpu)),
          DataColumn(label: Text(copy.monitoring.memory)),
          DataColumn(label: Text(_localizedText(copy, '用户', 'User'))),
          DataColumn(label: Text(copy.control.state)),
        ],
        rows: [
          for (final row in rows.take(80))
            DataRow(
              selected: selected?.pid == row.pid,
              onSelectChanged: (_) => onSelected(row),
              cells: [
                DataCell(Text('${row.pid}')),
                DataCell(Text(row.name)),
                DataCell(Text(_percent(row.cpuPercent, copy))),
                DataCell(Text(_percent(row.memoryPercent, copy))),
                DataCell(Text(row.username ?? '-')),
                DataCell(Text(row.status ?? '-')),
              ],
            ),
        ],
      ),
    );
  }
}

class _ProcessDetail extends StatelessWidget {
  const _ProcessDetail({required this.copy, required this.row});

  final AppCopy copy;
  final ProcessRow? row;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: row == null
            ? Text(
                copy.monitoring.noProcessSelected,
                style: TextStyle(color: colors.textMuted),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    copy.monitoring.processDetail,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: [
                      _DetailText(label: 'PID', value: '${row!.pid}'),
                      _DetailText(label: copy.control.name, value: row!.name),
                      _DetailText(
                        label: copy.monitoring.cpu,
                        value: _percent(row!.cpuPercent, copy),
                      ),
                      _DetailText(
                        label: copy.monitoring.memory,
                        value: _percent(row!.memoryPercent, copy),
                      ),
                      _DetailText(label: 'RSS', value: _mb(row!.memoryRssMb)),
                      _DetailText(
                        label: _localizedText(copy, '线程', 'Threads'),
                        value: row!.threads?.toString() ?? '-',
                      ),
                    ],
                  ),
                  if (row!.command != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      row!.command!,
                      style: TextStyle(color: colors.textMuted, fontSize: 12),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _DetailText extends StatelessWidget {
  const _DetailText({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return RichText(
      text: TextSpan(
        style: TextStyle(color: colors.textMuted),
        children: [
          TextSpan(
            text: '$label ',
            style: TextStyle(
              color: colors.textDim,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(text: value),
        ],
      ),
    );
  }
}

String _tabLabel(AppCopy copy, TrendTab tab) {
  return switch (tab) {
    TrendTab.overview => copy.monitoring.systemOverview,
    TrendTab.diskNas => copy.monitoring.diskNas,
    TrendTab.networkWifi => copy.monitoring.networkWifi,
    TrendTab.processes => copy.monitoring.processes,
  };
}

SystemMetrics? _latestMetrics(
  LiveMonitoringState liveState,
  List<TrendPoint> history,
) {
  return liveState.metrics ?? (history.isEmpty ? null : history.last.metrics);
}

List<ProcessRow> _processRows(
  LiveMonitoringState liveState,
  OverviewState overviewState,
) {
  for (final data in [
    liveState.snapshot?.result('agent.processes')?.data,
    liveState.snapshot?.result('agent.live.processes')?.data,
    overviewState.snapshot?.result('agent.processes')?.data,
    overviewState.snapshot?.result('agent.snapshot')?.data,
  ]) {
    final rows = normalizeProcessRows(data);
    if (rows.isNotEmpty) return rows;
  }
  return const <ProcessRow>[];
}

List<TrendPoint> _fallbackHistory(OverviewState state) {
  final snapshot = state.snapshot;
  if (snapshot == null) return const [];
  final point = snapshotToTrendPoint(snapshot);
  return point.hasSample ? [point] : const [];
}

List<TrendSeries> _coreSeries(SystemMetricsV2? metrics) {
  final colors = const [
    Color(0xFF7DD3FC),
    Color(0xFF35D07F),
    Color(0xFFF8B84E),
    Color(0xFFA78BFA),
    Color(0xFFFB7185),
    Color(0xFF22D3EE),
    Color(0xFF84CC16),
    Color(0xFFC084FC),
  ];
  final cores = metrics?.cpuCores ?? const <CpuCoreMetric>[];
  return [
    for (var index = 0; index < cores.length; index += 1)
      TrendSeries(
        cores[index].label,
        colors[index % colors.length],
        (point) => point.cpuCores?[cores[index].id],
      ),
  ];
}

String _percent(double? value, AppCopy copy) {
  if (value == null) return copy.probing;
  return '${value.clamp(0, 999).toStringAsFixed(0)}%';
}

String _metricDetail(SystemMetrics? metrics, AppCopy copy) {
  if (metrics == null) return copy.unavailable;
  if (metrics.temperatureC != null) {
    return '${copy.control.temperature} ${metrics.temperatureC!.toStringAsFixed(1)} C';
  }
  return _localizedText(copy, '实时/备用样本', 'Live/fallback sample');
}

String _connectionLabel(LiveConnectionState state, AppCopy copy) {
  return switch (state.status) {
    LiveConnectionStatus.idle => copy.pollingPaused,
    LiveConnectionStatus.connecting => copy.status.waitingLiveFrame,
    LiveConnectionStatus.live => copy.status.live,
    LiveConnectionStatus.fallback => copy.status.pollingFallback,
    LiveConnectionStatus.offline => copy.offline,
    LiveConnectionStatus.error => copy.degraded,
  };
}

String _localizedText(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}

String _gb(double? value) => value == null ? '-' : value.toStringAsFixed(1);

String _mb(double? value) =>
    value == null ? '-' : '${value.toStringAsFixed(1)} MB';

String _rate(double? value) =>
    value == null ? '-' : '${value.toStringAsFixed(1)} KB/s';

String _sortLabel(AppCopy copy, ProcessSortKey key) {
  return switch (key) {
    ProcessSortKey.cpu => copy.monitoring.cpu,
    ProcessSortKey.memory => copy.monitoring.memory,
    ProcessSortKey.rss => 'RSS',
    ProcessSortKey.pid => 'PID',
    ProcessSortKey.name => copy.control.name,
  };
}

StatusTone _connectionTone(LiveConnectionState state) {
  return switch (state.status) {
    LiveConnectionStatus.live => StatusTone.good,
    LiveConnectionStatus.connecting => StatusTone.info,
    LiveConnectionStatus.fallback => StatusTone.warn,
    LiveConnectionStatus.error ||
    LiveConnectionStatus.offline => StatusTone.bad,
    LiveConnectionStatus.idle => StatusTone.idle,
  };
}

StatusTone _loadTone(double? value) {
  if (value == null) return StatusTone.idle;
  if (value >= 90) return StatusTone.bad;
  if (value >= 75) return StatusTone.warn;
  return StatusTone.good;
}

StatusTone _latencyTone(int? value) {
  if (value == null) return StatusTone.idle;
  if (value >= 1500) return StatusTone.bad;
  if (value >= 500) return StatusTone.warn;
  return StatusTone.good;
}
