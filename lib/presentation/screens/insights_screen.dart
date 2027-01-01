import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/insights_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_palette.dart';
import '../widgets/account_sheet.dart';
import 'review_screen.dart';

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
                child: Material(
                  color: palette.surface,
                  shape: StadiumBorder(
                    side: BorderSide(color: palette.border),
                  ),
                  child: InkWell(
                    key: const Key('insights_account_pill'),
                    customBorder: const StadiumBorder(),
                    onTap: () async {
                      final next = await showAccountSheet(
                        context,
                        currentUsername: activeUsername,
                      );
                      if (next == null || next.isEmpty) return;
                      ref.read(activeUsernameProvider.notifier).state = next;
                      await ref
                          .read(syncControllerProvider.notifier)
                          .syncLatest(next);
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              activeUsername,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.emeraldLight,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: palette.textMuted,
                            ),
                          ],
                        ),
                      ),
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
                        onTapPuzzlesReady: () {
                          ref.read(learningMotifFilterProvider.notifier).state =
                              null;
                          ref.read(learningEcoFilterProvider.notifier).state =
                              null;
                          ref.read(activeNavTabProvider.notifier).state = 1;
                        },
                      ),
                      const SizedBox(height: 16),
                      _AccuracyTrendCard(
                        points: summary.accuracyTrend,
                        onTapGameId: (gameId) async {
                          final db = ref.read(appDatabaseProvider);
                          final game = await db.getGameById(gameId);
                          if (game != null && context.mounted) {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ReviewScreen(game: game),
                              ),
                            );
                          }
                        },
                      ),
                      if (summary.motifStats.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        _MotifBreakdownCard(
                          stats: summary.motifStats,
                          onDrillMotif: (motif) {
                            ref
                                .read(learningEcoFilterProvider.notifier)
                                .state = null;
                            ref
                                .read(learningMotifFilterProvider.notifier)
                                .state = motif;
                            ref.read(activeNavTabProvider.notifier).state = 1;
                          },
                        ),
                      ],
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
                                onTapOpening: (ecoCode) {
                                  ref
                                      .read(
                                          learningMotifFilterProvider.notifier)
                                      .state = null;
                                  ref
                                      .read(learningEcoFilterProvider.notifier)
                                      .state = ecoCode;
                                  ref
                                      .read(activeNavTabProvider.notifier)
                                      .state = 1;
                                },
                              ),
                            ),
                          ],
                        )
                      else ...[
                        _PhaseBreakdownCard(stats: summary.phaseStats),
                        const SizedBox(height: 16),
                        _OpeningBreakdownCard(
                          stats: summary.openingStats,
                          onTapOpening: (ecoCode) {
                            ref
                                .read(learningMotifFilterProvider.notifier)
                                .state = null;
                            ref.read(learningEcoFilterProvider.notifier).state =
                                ecoCode;
                            ref.read(activeNavTabProvider.notifier).state = 1;
                          },
                        ),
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
    required this.onTapPuzzlesReady,
  });

  final InsightsSummary summary;
  final bool isWide;
  final VoidCallback onTapPuzzlesReady;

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
        onTap: onTapPuzzlesReady,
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
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isTappable = onTap != null;

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                    letterSpacing: -0.4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (isTappable)
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 16,
                  color: accentColor,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isTappable ? palette.textSecondary : palette.textMuted,
            ),
          ),
        ],
      ),
    );

    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isTappable
              ? accentColor.withValues(alpha: 0.45)
              : palette.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: isTappable
          ? InkWell(
              onTap: onTap,
              child: content,
            )
          : content,
    );
  }
}

/// Computes an adaptive, zero-phase-lag smoothed accuracy series clamped to
/// `[0.0, 100.0]`.
///
/// Uses a 2-pass symmetric centered moving average (shrinking gracefully at
/// endpoints) with an adaptive window based on sample size:
/// - `< 3` games: window `1` (no smoothing)
/// - `3–9` games: window `3`
/// - `10–29` games: window `5`
/// - `30–79` games: window `7`
/// - `80+` games: window `11`
List<double> computeSmoothedAccuracy(List<double> values) {
  if (values.isEmpty) return const <double>[];
  final clamped = <double>[
    for (final v in values) v.clamp(0.0, 100.0).toDouble(),
  ];
  final n = clamped.length;
  final int window;
  if (n < 3) {
    window = 1;
  } else if (n < 10) {
    window = 3;
  } else if (n < 30) {
    window = 5;
  } else if (n < 80) {
    window = 7;
  } else {
    window = 11;
  }
  if (window <= 1) return clamped;

  List<double> centeredPass(List<double> input) {
    final half = window ~/ 2;
    return List<double>.generate(input.length, (i) {
      final start = math.max(0, i - half);
      final end = math.min(input.length - 1, i + half);
      var sum = 0.0;
      for (var j = start; j <= end; j++) {
        sum += input[j];
      }
      return (sum / (end - start + 1)).clamp(0.0, 100.0).toDouble();
    });
  }

  return centeredPass(centeredPass(clamped));
}

class _AccuracyTrendCard extends StatefulWidget {
  const _AccuracyTrendCard({
    required this.points,
    required this.onTapGameId,
  });

  final List<AccuracyTrendPoint> points;
  final Future<void> Function(int gameId) onTapGameId;

  @override
  State<_AccuracyTrendCard> createState() => _AccuracyTrendCardState();
}

class _AccuracyTrendCardState extends State<_AccuracyTrendCard> {
  int? _selectedIndex;
  bool _smoothed = true;

  @override
  void didUpdateWidget(covariant _AccuracyTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex != null && _selectedIndex! >= widget.points.length) {
      _selectedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final points = widget.points;
    final rawValues = <double>[
      for (final pt in points) pt.accuracy.clamp(0.0, 100.0).toDouble(),
    ];
    final smoothedValues = computeSmoothedAccuracy(rawValues);
    final rawSpots = <FlSpot>[
      for (var i = 0; i < rawValues.length; i++)
        FlSpot(i.toDouble(), rawValues[i]),
    ];
    final smoothedSpots = <FlSpot>[
      for (var i = 0; i < smoothedValues.length; i++)
        FlSpot(i.toDouble(), smoothedValues[i]),
    ];
    final primarySpots = _smoothed ? smoothedSpots : rawSpots;
    final showRawTrace = _smoothed && points.length >= 4;
    final primaryBarIndex = showRawTrace ? 1 : 0;
    final maxX = points.length <= 1 ? 1.0 : (points.length - 1).toDouble();
    final showDots = points.length <= 20;
    final AccuracyTrendPoint? selectedPoint =
        (_selectedIndex != null &&
                _selectedIndex! >= 0 &&
                _selectedIndex! < points.length)
            ? points[_selectedIndex!]
            : null;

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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${points.length} ${points.length == 1 ? 'game' : 'games'}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  toggled: _smoothed,
                  label: _smoothed
                      ? 'Smoothed accuracy trend enabled. Tap to switch to raw values.'
                      : 'Raw accuracy values enabled. Tap to switch to smoothed trend.',
                  child: Material(
                    color: _smoothed
                        ? palette.emerald.withValues(alpha: 0.14)
                        : palette.background,
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: _smoothed
                            ? palette.emerald.withValues(alpha: 0.45)
                            : palette.border,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const Key('trend_smooth_toggle'),
                      customBorder: const StadiumBorder(),
                      onTap: () => setState(() => _smoothed = !_smoothed),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 36),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _smoothed
                                    ? Icons.show_chart_rounded
                                    : Icons.stacked_line_chart_rounded,
                                size: 14,
                                color: _smoothed
                                    ? palette.emeraldLight
                                    : palette.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _smoothed ? 'Smooth' : 'Raw',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _smoothed
                                      ? palette.emeraldLight
                                      : palette.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _smoothed && points.length >= 3
                  ? 'Smoothed accuracy trend (oldest to newest). Tap a point to preview.'
                  : 'Your accuracy across analyzed games (oldest to newest). Tap a point to preview.',
              style: TextStyle(fontSize: 12, color: palette.textMuted),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 190,
              child: primarySpots.isEmpty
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
                        backgroundColor: Colors.transparent,
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: 50,
                          getDrawingHorizontalLine: (_) => FlLine(
                            color: palette.border.withValues(alpha: 0.5),
                            strokeWidth: 1,
                            dashArray: const [4, 4],
                          ),
                        ),
                        borderData: FlBorderData(show: false),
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
                              interval: 50,
                              getTitlesWidget: (value, meta) {
                                final intVal = value.round();
                                if (intVal != 0 &&
                                    intVal != 50 &&
                                    intVal != 100) {
                                  return const SizedBox.shrink();
                                }
                                return SideTitleWidget(
                                  axisSide: meta.axisSide,
                                  child: Text(
                                    '$intVal%',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: palette.textMuted,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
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
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineTouchData: LineTouchData(
                          enabled: true,
                          touchCallback: (event, response) {
                            if (event is FlTapUpEvent) {
                              final touched = response?.lineBarSpots;
                              if (touched != null && touched.isNotEmpty) {
                                final idx = touched.first.x.round();
                                if (idx >= 0 && idx < points.length) {
                                  setState(() => _selectedIndex = idx);
                                }
                              }
                            }
                          },
                          touchTooltipData: LineTouchTooltipData(
                            fitInsideHorizontally: true,
                            fitInsideVertically: true,
                            getTooltipColor: (_) => palette.background,
                            getTooltipItems: (touchedSpots) {
                              return touchedSpots.map((spot) {
                                if (spot.barIndex != primaryBarIndex) {
                                  return null;
                                }
                                final idx = spot.x.round();
                                if (idx < 0 || idx >= points.length) {
                                  return null;
                                }
                                final pt = points[idx];
                                final label = _smoothed && points.length >= 3
                                    ? '${pt.accuracy.toStringAsFixed(1)}% (Avg ${smoothedValues[idx].toStringAsFixed(1)}%)\nvs ${pt.opponentName}'
                                    : '${pt.accuracy.toStringAsFixed(1)}%\nvs ${pt.opponentName}';
                                return LineTooltipItem(
                                  label,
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
                          if (showRawTrace)
                            LineChartBarData(
                              spots: rawSpots,
                              isCurved: false,
                              preventCurveOverShooting: true,
                              color: palette.textMuted.withValues(alpha: 0.22),
                              barWidth: 1.0,
                              isStrokeCapRound: true,
                              dotData: const FlDotData(show: false),
                            ),
                          LineChartBarData(
                            spots: primarySpots,
                            isCurved: points.length >= 3,
                            curveSmoothness: _smoothed ? 0.38 : 0.25,
                            preventCurveOverShooting: true,
                            color: palette.emerald,
                            barWidth: 2.8,
                            isStrokeCapRound: true,
                            belowBarData: BarAreaData(
                              show: true,
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  palette.emerald.withValues(alpha: 0.28),
                                  palette.emerald.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                            dotData: FlDotData(
                              show: showDots || _selectedIndex != null,
                              getDotPainter: (spot, percent, barData, index) {
                                final isSelected = index == _selectedIndex;
                                if (!showDots && !isSelected) {
                                  return FlDotCirclePainter(
                                    radius: 0,
                                    color: Colors.transparent,
                                  );
                                }
                                return FlDotCirclePainter(
                                  radius: isSelected ? 6 : 4,
                                  color: isSelected
                                      ? palette.textPrimary
                                      : palette.emeraldLight,
                                  strokeWidth: isSelected ? 2.5 : 2,
                                  strokeColor: isSelected
                                      ? palette.emerald
                                      : palette.surface,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            if (selectedPoint != null) ...[
              const SizedBox(height: 12),
              Material(
                color: palette.background,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  key: const Key('trend_game_preview_bar'),
                  onTap: () => widget.onTapGameId(selectedPoint.gameId),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: palette.emerald.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'vs ${selectedPoint.opponentName} · ${selectedPoint.accuracy.toStringAsFixed(1)}%',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: palette.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Review →',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: palette.emeraldLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MotifBreakdownCard extends StatelessWidget {
  const _MotifBreakdownCard({
    required this.stats,
    required this.onDrillMotif,
  });

  final List<MotifBlunderStat> stats;
  final ValueChanged<String> onDrillMotif;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final visible = stats.take(5).toList(growable: false);

    return Container(
      key: const Key('motif_breakdown_card'),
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
            'Top Mistake Patterns',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Recurring tactical & positional themes behind your errors.',
            style: TextStyle(fontSize: 12, color: palette.textMuted),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) Divider(height: 14, color: palette.border),
            _MotifStatRow(
              stat: visible[i],
              onDrill: () => onDrillMotif(visible[i].motif),
            ),
          ],
        ],
      ),
    );
  }
}

class _MotifStatRow extends StatelessWidget {
  const _MotifStatRow({
    required this.stat,
    required this.onDrill,
  });

  final MotifBlunderStat stat;
  final VoidCallback onDrill;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final pctLabel = '${stat.percentage.round()}%';
    final progress = (stat.percentage / 100.0).clamp(0.0, 1.0);

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '${stat.label} · $pctLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '(${stat.count})',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: palette.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5,
                  backgroundColor: palette.background,
                  valueColor: AlwaysStoppedAnimation<Color>(palette.blunderRed),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        TextButton(
          key: Key('drill_motif_${stat.motif}'),
          onPressed: onDrill,
          style: TextButton.styleFrom(
            foregroundColor: palette.emeraldLight,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            minimumSize: const Size(64, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: palette.emerald.withValues(alpha: 0.14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: palette.emerald.withValues(alpha: 0.35)),
            ),
          ),
          child: const Text(
            'Drill →',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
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
                  backgroundColor: Colors.transparent,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval:
                        math.max(1, (maxY / 4).ceil()).toDouble(),
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: palette.border.withValues(alpha: 0.45),
                      strokeWidth: 1,
                      dashArray: const [4, 4],
                    ),
                  ),
                  borderData: FlBorderData(show: false),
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
                            'Middlegame' => 'Middlegame',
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
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stat.phase,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.textSecondary,
                            ),
                          ),
                          Text(
                            '${stat.errorsPer100Moves.toStringAsFixed(1)} / 100 moves',
                            style: TextStyle(
                              fontSize: 11,
                              color: palette.textMuted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _MiniStatPill(
                      symbol: '??',
                      count: stat.blunders,
                      color: palette.blunderRed,
                      textColor: palette.errorText,
                    ),
                    const SizedBox(width: 6),
                    _MiniStatPill(
                      symbol: '✕',
                      count: stat.misses,
                      color: palette.missOrange,
                      textColor: const Color(0xFFFDBA74),
                    ),
                    const SizedBox(width: 6),
                    _MiniStatPill(
                      symbol: '?',
                      count: stat.mistakes,
                      color: palette.mistakeAmber,
                      textColor: palette.amberText,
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
  const _OpeningBreakdownCard({
    required this.stats,
    required this.onTapOpening,
  });

  final List<OpeningBlunderStat> stats;
  final ValueChanged<String> onTapOpening;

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
            'Sorted by total user errors. Tap an opening to drill its puzzles.',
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
              _OpeningStatRow(
                stat: visibleStats[i],
                onTap: () => onTapOpening(visibleStats[i].ecoCode),
              ),
            ],
        ],
      ),
    );
  }
}

class _OpeningStatRow extends StatelessWidget {
  const _OpeningStatRow({
    required this.stat,
    required this.onTap,
  });

  final OpeningBlunderStat stat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      key: Key('opening_row_${stat.ecoCode}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: palette.textMuted,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${stat.gamesCount} ${stat.gamesCount == 1 ? 'game' : 'games'} · ${stat.errorsPerGame.toStringAsFixed(1)} err/game',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.textMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        'W: ${stat.whiteErrors} · B: ${stat.blackErrors}',
                        key: Key('opening_split_${stat.ecoCode}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: palette.textSubtle,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _MiniStatPill(
                  symbol: '??',
                  count: stat.blunders,
                  color: palette.blunderRed,
                  textColor: palette.errorText,
                ),
                const SizedBox(width: 5),
                _MiniStatPill(
                  symbol: '✕',
                  count: stat.misses,
                  color: palette.missOrange,
                  textColor: const Color(0xFFFDBA74),
                ),
                const SizedBox(width: 5),
                _MiniStatPill(
                  symbol: '?',
                  count: stat.mistakes,
                  color: palette.mistakeAmber,
                  textColor: palette.amberText,
                ),
              ],
            ),
          ],
        ),
      ),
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
    this.textColor,
  });

  final String symbol;
  final int count;
  final Color color;
  final Color? textColor;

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
          color: count > 0 ? (textColor ?? color) : palette.textMuted,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
