import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/insights_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_palette.dart';

/// Analytics dashboard built from locally analyzed games in SQLite.
class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);
    final activeUsername = ref.watch(activeUsernameProvider);
    final summaryAsync = ref.watch(insightsSummaryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: palette.emerald.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: palette.emerald.withValues(alpha: 0.4),
                ),
              ),
              child: Icon(
                Icons.insights_rounded,
                size: 18,
                color: palette.emeraldLight,
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'Insights',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (activeUsername.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    activeUsername,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palette.emeraldLight,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: summaryAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Failed to load insights: $error',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.errorText),
                ),
              ),
            ),
            data: (summary) {
              if (activeUsername.isEmpty || summary.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const SizedBox(height: 24),
                    _EmptyInsightsState(activeUsername: activeUsername),
                  ],
                );
              }

              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 760;

                  return ListView(
                    key: const Key('insights_list_view'),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      _KpiSummaryGrid(
                        summary: summary,
                        isWide: constraints.maxWidth >= 620,
                      ),
                      const SizedBox(height: 16),
                      _AccuracyTrendCard(points: summary.accuracyTrend),
                      const SizedBox(height: 16),
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 5,
                              child: _PhaseBreakdownCard(
                                stats: summary.phaseStats,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 5,
                              child: _OpeningBreakdownCard(
                                stats: summary.openingStats,
                              ),
                            ),
                          ],
                        )
                      else ...[
                        _PhaseBreakdownCard(stats: summary.phaseStats),
                        const SizedBox(height: 16),
                        _OpeningBreakdownCard(stats: summary.openingStats),
                      ],
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _EmptyInsightsState extends StatelessWidget {
  const _EmptyInsightsState({required this.activeUsername});

  final String activeUsername;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final hasUser = activeUsername.isNotEmpty;
    return Container(
      key: const Key('insights_empty_state'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: palette.emerald.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.auto_graph_rounded,
              size: 28,
              color: palette.emeraldLight,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            hasUser
                ? 'No Analyzed Games Yet'
                : 'Sync & Analyze to Unlock Insights',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasUser
                ? 'Analyze at least one game for "$activeUsername" on the Games tab to track your accuracy trend, blunder hotspots, and personal mistake puzzles.'
                : 'Enter a Chess.com username on the Games tab, sync your games, and run Analyze to populate your analytics and personal puzzle trainer.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: palette.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiSummaryGrid extends StatelessWidget {
  const _KpiSummaryGrid({
    required this.summary,
    required this.isWide,
  });

  final InsightsSummary summary;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final cards = [
      _KpiCard(
        key: const Key('kpi_analyzed_games'),
        label: 'Analyzed Games',
        value: '${summary.analyzedGamesCount}',
        icon: Icons.check_circle_outline_rounded,
        accentColor: palette.sky,
      ),
      _KpiCard(
        key: const Key('kpi_avg_accuracy'),
        label: 'Avg Accuracy',
        value: '${summary.averageAccuracy.toStringAsFixed(1)}%',
        icon: Icons.track_changes_rounded,
        accentColor: palette.emerald,
      ),
      _KpiCard(
        key: const Key('kpi_blunders_misses'),
        label: 'Blunders & Misses',
        value: '${summary.totalBlundersAndMisses}',
        icon: Icons.warning_amber_rounded,
        accentColor: palette.blunderRed,
      ),
      _KpiCard(
        key: const Key('kpi_puzzles_ready'),
        label: 'Puzzles Ready',
        value: '${summary.puzzlesCount}',
        icon: Icons.extension_rounded,
        accentColor: palette.amber,
      ),
    ];

    if (isWide) {
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: cards[i]),
          ],
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 10),
            Expanded(child: cards[1]),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: cards[2]),
            const SizedBox(width: 10),
            Expanded(child: cards[3]),
          ],
        ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: accentColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: palette.textPrimary,
              letterSpacing: -0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _AccuracyTrendCard extends StatelessWidget {
  const _AccuracyTrendCard({required this.points});

  final List<AccuracyTrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].accuracy.clamp(0.0, 100.0)),
    ];
    final maxX = points.length <= 1 ? 1.0 : (points.length - 1).toDouble();
    final showDots = points.length <= 20;

    return Semantics(
      label: 'Accuracy trend chart across ${points.length} analyzed games',
      child: Container(
        key: const Key('accuracy_trend_chart'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Accuracy Trend',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '${points.length} ${points.length == 1 ? 'game' : 'games'}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Your accuracy percentage across analyzed games (oldest to newest).',
              style: TextStyle(fontSize: 12, color: palette.textMuted),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 190,
              child: spots.isEmpty
                  ? Center(
                      child: Text(
                        'No accuracy data recorded yet.',
                        style:
                            TextStyle(fontSize: 13, color: palette.textMuted),
                      ),
                    )
                  : LineChart(
                      LineChartData(
                        minX: 0,
                        maxX: maxX,
                        minY: 0,
                        maxY: 100,
                        clipData: const FlClipData.all(),
                        backgroundColor: palette.background,
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: 25,
                          getDrawingHorizontalLine: (_) => FlLine(
                            color: palette.surface,
                            strokeWidth: 1,
                          ),
                        ),
                        borderData: FlBorderData(
                          show: true,
                          border: Border.all(color: palette.border),
                        ),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 38,
                              interval: 25,
                              getTitlesWidget: (value, meta) {
                                return SideTitleWidget(
                                  axisSide: meta.axisSide,
                                  child: Text(
                                    '${value.toInt()}%',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: palette.textMuted,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 24,
                              interval: math
                                  .max(1, (points.length / 5).ceil())
                                  .toDouble(),
                              getTitlesWidget: (value, meta) {
                                if ((value - value.round()).abs() > 0.01) {
                                  return const SizedBox.shrink();
                                }
                                final idx = value.round();
                                if (idx < 0 || idx >= points.length) {
                                  return const SizedBox.shrink();
                                }
                                return SideTitleWidget(
                                  axisSide: meta.axisSide,
                                  child: Text(
                                    '#${idx + 1}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: palette.textMuted,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineTouchData: LineTouchData(
                          enabled: true,
                          touchTooltipData: LineTouchTooltipData(
                            fitInsideHorizontally: true,
                            fitInsideVertically: true,
                            getTooltipColor: (_) => palette.background,
                            getTooltipItems: (touchedSpots) {
                              return touchedSpots.map((spot) {
                                final idx = spot.x.round();
                                if (idx < 0 || idx >= points.length) {
                                  return null;
                                }
                                final pt = points[idx];
                                return LineTooltipItem(
                                  '${pt.accuracy.toStringAsFixed(1)}%\nvs ${pt.opponentName}',
                                  TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: palette.emeraldLight,
                                  ),
                                );
                              }).toList();
                            },
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: spots,
                            isCurved: points.length >= 3,
                            curveSmoothness: 0.25,
                            color: palette.emerald,
                            barWidth: 2.8,
                            isStrokeCapRound: true,
                            belowBarData: BarAreaData(
                              show: true,
                              color: palette.emerald.withValues(alpha: 0.18),
                            ),
                            dotData: FlDotData(
                              show: showDots,
                              getDotPainter: (spot, percent, barData, index) {
                                return FlDotCirclePainter(
                                  radius: 4,
                                  color: palette.emeraldLight,
                                  strokeWidth: 2,
                                  strokeColor: palette.background,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhaseBreakdownCard extends StatelessWidget {
  const _PhaseBreakdownCard({required this.stats});

  final List<PhaseBlunderStat> stats;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final maxCount = stats.fold<int>(
      1,
      (best, s) => math.max(
        best,
        math.max(s.blunders, math.max(s.misses, s.mistakes)),
      ),
    );
    final maxY = math.max(4.0, (maxCount + 1).toDouble());

    return Semantics(
      label: 'Errors by game phase bar chart',
      child: Container(
        key: const Key('phase_breakdown_chart'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Errors by Game Phase',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Opening (1–20) · Middlegame (21–50) · Endgame (51+)',
              style: TextStyle(fontSize: 12, color: palette.textMuted),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _LegendDot(color: palette.blunderRed, label: 'Blunders'),
                _LegendDot(color: palette.missOrange, label: 'Misses'),
                _LegendDot(color: palette.mistakeAmber, label: 'Mistakes'),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 170,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  alignment: BarChartAlignment.spaceAround,
                  backgroundColor: palette.background,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval:
                        math.max(1, (maxY / 4).ceil()).toDouble(),
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: palette.surface,
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(
                    show: true,
                    border: Border.all(color: palette.border),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        interval: math.max(1, (maxY / 4).ceil()).toDouble(),
                        getTitlesWidget: (value, meta) {
                          if ((value - value.round()).abs() > 0.01) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            child: Text(
                              '${value.round()}',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: palette.textMuted,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 26,
                        getTitlesWidget: (value, meta) {
                          if ((value - value.round()).abs() > 0.01) {
                            return const SizedBox.shrink();
                          }
                          final idx = value.round();
                          if (idx < 0 || idx >= stats.length) {
                            return const SizedBox.shrink();
                          }
                          final label = switch (stats[idx].phase) {
                            'Opening' => 'Opening',
                            'Middlegame' => 'Middle',
                            _ => 'Endgame',
                          };
                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: palette.textSubtle,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipColor: (_) => palette.background,
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final phase = stats[group.x].phase;
                        final metric = switch (rodIndex) {
                          0 => 'Blunders',
                          1 => 'Misses',
                          _ => 'Mistakes',
                        };
                        return BarTooltipItem(
                          '$phase\n$metric: ${rod.toY.toInt()}',
                          TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        );
                      },
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < stats.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: 4,
                        barRods: [
                          BarChartRodData(
                            toY: stats[i].blunders.toDouble(),
                            width: 10,
                            color: palette.blunderRed,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3),
                            ),
                          ),
                          BarChartRodData(
                            toY: stats[i].misses.toDouble(),
                            width: 10,
                            color: palette.missOrange,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3),
                            ),
                          ),
                          BarChartRodData(
                            toY: stats[i].mistakes.toDouble(),
                            width: 10,
                            color: palette.mistakeAmber,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final stat in stats) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        stat.phase,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                    _MiniStatPill(
                      symbol: '??',
                      count: stat.blunders,
                      color: palette.blunderRed,
                    ),
                    const SizedBox(width: 6),
                    _MiniStatPill(
                      symbol: '✕',
                      count: stat.misses,
                      color: palette.missOrange,
                    ),
                    const SizedBox(width: 6),
                    _MiniStatPill(
                      symbol: '?',
                      count: stat.mistakes,
                      color: palette.mistakeAmber,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OpeningBreakdownCard extends StatelessWidget {
  const _OpeningBreakdownCard({required this.stats});

  final List<OpeningBlunderStat> stats;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final visibleStats = stats.take(8).toList(growable: false);
    return Container(
      key: const Key('opening_breakdown_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Errors by Opening',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Sorted by total user errors across analyzed games.',
            style: TextStyle(fontSize: 12, color: palette.textMuted),
          ),
          const SizedBox(height: 12),
          if (visibleStats.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No opening statistics available yet.',
                  style: TextStyle(fontSize: 13, color: palette.textMuted),
                ),
              ),
            )
          else
            for (var i = 0; i < visibleStats.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 16,
                  color: palette.border,
                ),
              _OpeningStatRow(stat: visibleStats[i]),
            ],
        ],
      ),
    );
  }
}

class _OpeningStatRow extends StatelessWidget {
  const _OpeningStatRow({required this.stat});

  final OpeningBlunderStat stat;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: palette.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: palette.border),
              ),
              child: Text(
                stat.ecoCode,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: palette.emeraldLight,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                stat.openingName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(
              '${stat.gamesCount} ${stat.gamesCount == 1 ? 'game' : 'games'}',
              style: TextStyle(
                fontSize: 11.5,
                color: palette.textMuted,
              ),
            ),
            const Spacer(),
            _MiniStatPill(
              symbol: '??',
              count: stat.blunders,
              color: palette.blunderRed,
            ),
            const SizedBox(width: 5),
            _MiniStatPill(
              symbol: '✕',
              count: stat.misses,
              color: palette.missOrange,
            ),
            const SizedBox(width: 5),
            _MiniStatPill(
              symbol: '?',
              count: stat.mistakes,
              color: palette.mistakeAmber,
            ),
          ],
        ),
      ],
    );
  }
}


class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: palette.textSubtle,
          ),
        ),
      ],
    );
  }
}

class _MiniStatPill extends StatelessWidget {
  const _MiniStatPill({
    required this.symbol,
    required this.count,
    required this.color,
  });

  final String symbol;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: count > 0 ? 0.16 : 0.06),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withValues(alpha: count > 0 ? 0.45 : 0.18),
        ),
      ),
      child: Text(
        '$symbol $count',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: count > 0 ? color : palette.textMuted,
        ),
      ),
    );
  }
}
