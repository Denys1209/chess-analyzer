import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/coach/template_realizer.dart';
import '../../domain/engine/chess_rules.dart';
import '../../domain/models/insights_models.dart';
import '../../domain/models/move_classification.dart';
import '../providers/app_providers.dart';
import '../widgets/classification_style.dart';
import '../widgets/coach_card.dart';
import '../widgets/review_board.dart';

enum _PuzzleStatus {
  waiting,
  incorrect,
  correct,
  revealed,
}

/// Analytics dashboard and Personal Mistake Puzzle Trainer built from locally
/// analyzed games in SQLite.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  int _currentPuzzleIndex = 0;
  int? _activePuzzleMoveId;
  _PuzzleStatus _puzzleStatus = _PuzzleStatus.waiting;
  bool _showHint = false;
  String? _puzzleBoardFen;
  String? _puzzleLastMoveUci;
  final Set<int> _solvedMoveIds = <int>{};

  void _syncActivePuzzle(MistakePuzzle puzzle) {
    if (_activePuzzleMoveId == puzzle.move.id) return;
    _activePuzzleMoveId = puzzle.move.id;
    _puzzleStatus = _PuzzleStatus.waiting;
    _showHint = false;
    _puzzleBoardFen = puzzle.move.fenBefore;
    _puzzleLastMoveUci = null;
  }

  void _handlePuzzleMovePlayed(MistakePuzzle puzzle, String playedUci) {
    if (_puzzleStatus == _PuzzleStatus.correct ||
        _puzzleStatus == _PuzzleStatus.revealed) {
      return;
    }

    final expected = (puzzle.move.bestMoveUci ?? '').trim().toLowerCase();
    final actual = playedUci.trim().toLowerCase();
    final isMatch = expected.isNotEmpty &&
        (actual == expected ||
            (actual.length == 4 &&
                expected.length == 5 &&
                expected.startsWith(actual)) ||
            (expected.length == 4 &&
                actual.length == 5 &&
                actual.startsWith(expected)));

    if (isMatch) {
      final afterFen = applyUciMoveRules(puzzle.move.fenBefore, expected) ??
          applyUciMoveRules(puzzle.move.fenBefore, actual) ??
          puzzle.move.fenBefore;
      setState(() {
        _puzzleStatus = _PuzzleStatus.correct;
        _showHint = false;
        _puzzleBoardFen = afterFen;
        _puzzleLastMoveUci = actual;
        _solvedMoveIds.add(puzzle.move.id);
      });
    } else {
      setState(() {
        _puzzleStatus = _PuzzleStatus.incorrect;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
      });
    }
  }

  void _showPuzzleHint() {
    if (_puzzleStatus == _PuzzleStatus.correct ||
        _puzzleStatus == _PuzzleStatus.revealed) {
      return;
    }
    setState(() {
      _showHint = true;
    });
  }

  void _revealPuzzleSolution(MistakePuzzle puzzle) {
    final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
    final solvedFen = bestUci.length >= 4
        ? applyUciMoveRules(puzzle.move.fenBefore, bestUci)
        : null;
    setState(() {
      _puzzleStatus = _PuzzleStatus.revealed;
      _showHint = false;
      _puzzleBoardFen = solvedFen ?? puzzle.move.fenBefore;
      _puzzleLastMoveUci = bestUci.length >= 4 ? bestUci : null;
    });
  }

  void _advancePuzzle(List<MistakePuzzle> puzzles) {
    if (puzzles.isEmpty) return;
    final nextIndex = (_currentPuzzleIndex + 1) % puzzles.length;
    final nextPuzzle = puzzles[nextIndex];
    setState(() {
      _currentPuzzleIndex = nextIndex;
      _activePuzzleMoveId = nextPuzzle.move.id;
      _puzzleStatus = _PuzzleStatus.waiting;
      _showHint = false;
      _puzzleBoardFen = nextPuzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeUsername = ref.watch(activeUsernameProvider);
    final summaryAsync = ref.watch(insightsSummaryProvider);
    final realizer = ref.watch(templateRealizerProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withOpacity(0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFF10B981).withOpacity(0.4),
                ),
              ),
              child: const Icon(
                Icons.insights_rounded,
                size: 18,
                color: Color(0xFF34D399),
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
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFF334155)),
                  ),
                  child: Text(
                    activeUsername,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF34D399),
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
                  style: const TextStyle(color: Color(0xFFFDA4AF)),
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

              final puzzles = summary.puzzles;
              MistakePuzzle? currentPuzzle;
              var safeIndex = 0;
              if (puzzles.isNotEmpty) {
                safeIndex = _currentPuzzleIndex.clamp(0, puzzles.length - 1);
                if (safeIndex != _currentPuzzleIndex) {
                  _currentPuzzleIndex = safeIndex;
                }
                currentPuzzle = puzzles[safeIndex];
                _syncActivePuzzle(currentPuzzle);
              } else {
                _activePuzzleMoveId = null;
              }

              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 760;

                  return ListView(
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
                      const SizedBox(height: 16),
                      _PersonalPuzzleTrainerSection(
                        puzzles: puzzles,
                        currentIndex: safeIndex,
                        currentPuzzle: currentPuzzle,
                        status: _puzzleStatus,
                        showHint: _showHint,
                        boardFen: _puzzleBoardFen,
                        lastMoveUci: _puzzleLastMoveUci,
                        solvedCount: _solvedMoveIds.length,
                        isWide: isWide,
                        realizer: realizer,
                        onMovePlayed: currentPuzzle == null
                            ? null
                            : (uci) =>
                                _handlePuzzleMovePlayed(currentPuzzle!, uci),
                        onHint: _showPuzzleHint,
                        onShowSolution: currentPuzzle == null
                            ? null
                            : () => _revealPuzzleSolution(currentPuzzle!),
                        onNextPuzzle: () => _advancePuzzle(puzzles),
                      ),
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
    final hasUser = activeUsername.isNotEmpty;
    return Container(
      key: const Key('insights_empty_state'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withOpacity(0.14),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.auto_graph_rounded,
              size: 28,
              color: Color(0xFF34D399),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            hasUser
                ? 'No Analyzed Games Yet'
                : 'Sync & Analyze to Unlock Insights',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF8FAFC),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasUser
                ? 'Analyze at least one game for "$activeUsername" on the Games tab to track your accuracy trend, blunder hotspots, and personal mistake puzzles.'
                : 'Enter a Chess.com username on the Games tab, sync your games, and run Analyze to populate your analytics and personal puzzle trainer.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              height: 1.45,
              color: Color(0xFF94A3B8),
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
    final cards = [
      _KpiCard(
        key: const Key('kpi_analyzed_games'),
        label: 'Analyzed Games',
        value: '${summary.analyzedGamesCount}',
        icon: Icons.check_circle_outline_rounded,
        accentColor: const Color(0xFF38BDF8),
      ),
      _KpiCard(
        key: const Key('kpi_avg_accuracy'),
        label: 'Avg Accuracy',
        value: '${summary.averageAccuracy.toStringAsFixed(1)}%',
        icon: Icons.track_changes_rounded,
        accentColor: const Color(0xFF10B981),
      ),
      _KpiCard(
        key: const Key('kpi_blunders_misses'),
        label: 'Blunders & Misses',
        value: '${summary.totalBlundersAndMisses}',
        icon: Icons.warning_amber_rounded,
        accentColor: const Color(0xFFEF4444),
      ),
      _KpiCard(
        key: const Key('kpi_puzzles_ready'),
        label: 'Puzzles Ready',
        value: '${summary.puzzlesCount}',
        icon: Icons.extension_rounded,
        accentColor: const Color(0xFFF59E0B),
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
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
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
                  color: accentColor.withOpacity(0.16),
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
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF94A3B8),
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
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Color(0xFFF8FAFC),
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
    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].accuracy.clamp(0.0, 100.0)),
    ];
    final maxX = points.length <= 1 ? 1.0 : (points.length - 1).toDouble();

    return Container(
      key: const Key('accuracy_trend_chart'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Accuracy Trend',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFF8FAFC),
                  ),
                ),
              ),
              Text(
                '${points.length} ${points.length == 1 ? 'game' : 'games'}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Your accuracy percentage across analyzed games (oldest to newest).',
            style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 190,
            child: spots.isEmpty
                ? const Center(
                    child: Text(
                      'No accuracy data recorded yet.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minX: 0,
                      maxX: maxX,
                      minY: 0,
                      maxY: 100,
                      clipData: const FlClipData.all(),
                      backgroundColor: const Color(0xFF0F172A),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: 25,
                        getDrawingHorizontalLine: (_) => const FlLine(
                          color: Color(0xFF1E293B),
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(
                        show: true,
                        border: Border.all(color: const Color(0xFF334155)),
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
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: Color(0xFF94A3B8),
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
                            interval:
                                math.max(1, (points.length / 5).ceil()).toDouble(),
                            getTitlesWidget: (value, meta) {
                              final idx = value.round();
                              if (idx < 0 || idx >= points.length) {
                                return const SizedBox.shrink();
                              }
                              return SideTitleWidget(
                                axisSide: meta.axisSide,
                                child: Text(
                                  '#${idx + 1}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: Color(0xFF94A3B8),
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
                          getTooltipColor: (_) => const Color(0xFF0F172A),
                          getTooltipItems: (touchedSpots) {
                            return touchedSpots.map((spot) {
                              final idx = spot.x.round();
                              if (idx < 0 || idx >= points.length) return null;
                              final pt = points[idx];
                              return LineTooltipItem(
                                '${pt.accuracy.toStringAsFixed(1)}%\nvs ${pt.opponentName}',
                                const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF34D399),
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
                          color: const Color(0xFF10B981),
                          barWidth: 2.8,
                          isStrokeCapRound: true,
                          belowBarData: BarAreaData(
                            show: true,
                            color: const Color(0xFF10B981).withOpacity(0.18),
                          ),
                          dotData: FlDotData(
                            show: true,
                            getDotPainter: (spot, percent, barData, index) {
                              return FlDotCirclePainter(
                                radius: 4,
                                color: const Color(0xFF34D399),
                                strokeWidth: 2,
                                strokeColor: const Color(0xFF0F172A),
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
    );
  }
}

class _PhaseBreakdownCard extends StatelessWidget {
  const _PhaseBreakdownCard({required this.stats});

  final List<PhaseBlunderStat> stats;

  @override
  Widget build(BuildContext context) {
    final maxCount = stats.fold<int>(
      1,
      (best, s) => math.max(
        best,
        math.max(s.blunders, math.max(s.misses, s.mistakes)),
      ),
    );
    final maxY = math.max(4.0, (maxCount + 1).toDouble());

    return Container(
      key: const Key('phase_breakdown_chart'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Errors by Game Phase',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF8FAFC),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Opening (1–20) · Middlegame (21–50) · Endgame (51+)',
            style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 10),
          const Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _LegendDot(color: Color(0xFFEF4444), label: 'Blunders'),
              _LegendDot(color: Color(0xFFE11D48), label: 'Misses'),
              _LegendDot(color: Color(0xFFF97316), label: 'Mistakes'),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 170,
            child: BarChart(
              BarChartData(
                maxY: maxY,
                alignment: BarChartAlignment.spaceAround,
                backgroundColor: const Color(0xFF0F172A),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: math.max(1, (maxY / 4).ceil()).toDouble(),
                  getDrawingHorizontalLine: (_) => const FlLine(
                    color: Color(0xFF1E293B),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(
                  show: true,
                  border: Border.all(color: const Color(0xFF334155)),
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
                        if (value % 1 != 0) return const SizedBox.shrink();
                        return SideTitleWidget(
                          axisSide: meta.axisSide,
                          child: Text(
                            '${value.toInt()}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Color(0xFF94A3B8),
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
                        final idx = value.toInt();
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
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFCBD5E1),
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
                    getTooltipColor: (_) => const Color(0xFF0F172A),
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final phase = stats[group.x].phase;
                      final metric = switch (rodIndex) {
                        0 => 'Blunders',
                        1 => 'Misses',
                        _ => 'Mistakes',
                      };
                      return BarTooltipItem(
                        '$phase\n$metric: ${rod.toY.toInt()}',
                        const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFF8FAFC),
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
                          color: const Color(0xFFEF4444),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                        BarChartRodData(
                          toY: stats[i].misses.toDouble(),
                          width: 10,
                          color: const Color(0xFFE11D48),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                        BarChartRodData(
                          toY: stats[i].mistakes.toDouble(),
                          width: 10,
                          color: const Color(0xFFF97316),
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
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                  _MiniStatPill(
                    symbol: '??',
                    count: stat.blunders,
                    color: const Color(0xFFEF4444),
                  ),
                  const SizedBox(width: 6),
                  _MiniStatPill(
                    symbol: '✕',
                    count: stat.misses,
                    color: const Color(0xFFE11D48),
                  ),
                  const SizedBox(width: 6),
                  _MiniStatPill(
                    symbol: '?',
                    count: stat.mistakes,
                    color: const Color(0xFFF97316),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OpeningBreakdownCard extends StatelessWidget {
  const _OpeningBreakdownCard({required this.stats});

  final List<OpeningBlunderStat> stats;

  @override
  Widget build(BuildContext context) {
    final visibleStats = stats.take(8).toList(growable: false);
    return Container(
      key: const Key('opening_breakdown_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Errors by Opening',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF8FAFC),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Sorted by total user errors across analyzed games.',
            style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 12),
          if (visibleStats.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No opening statistics available yet.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                ),
              ),
            )
          else
            for (var i = 0; i < visibleStats.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 14,
                  color: Color(0xFF334155),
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
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Text(
            stat.ecoCode,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Color(0xFF34D399),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                stat.openingName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFF8FAFC),
                ),
              ),
              Text(
                '${stat.gamesCount} ${stat.gamesCount == 1 ? 'game' : 'games'}',
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _MiniStatPill(
          symbol: '??',
          count: stat.blunders,
          color: const Color(0xFFEF4444),
        ),
        const SizedBox(width: 4),
        _MiniStatPill(
          symbol: '✕',
          count: stat.misses,
          color: const Color(0xFFE11D48),
        ),
        const SizedBox(width: 4),
        _MiniStatPill(
          symbol: '?',
          count: stat.mistakes,
          color: const Color(0xFFF97316),
        ),
      ],
    );
  }
}

class _PersonalPuzzleTrainerSection extends StatelessWidget {
  const _PersonalPuzzleTrainerSection({
    required this.puzzles,
    required this.currentIndex,
    required this.currentPuzzle,
    required this.status,
    required this.showHint,
    required this.boardFen,
    required this.lastMoveUci,
    required this.solvedCount,
    required this.isWide,
    required this.realizer,
    required this.onMovePlayed,
    required this.onHint,
    required this.onShowSolution,
    required this.onNextPuzzle,
  });

  final List<MistakePuzzle> puzzles;
  final int currentIndex;
  final MistakePuzzle? currentPuzzle;
  final _PuzzleStatus status;
  final bool showHint;
  final String? boardFen;
  final String? lastMoveUci;
  final int solvedCount;
  final bool isWide;
  final TemplateRealizer? realizer;
  final ValueChanged<String>? onMovePlayed;
  final VoidCallback onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback onNextPuzzle;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('mistake_puzzle_section'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.extension_rounded,
                    size: 18,
                    color: Color(0xFF34D399),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Personal Mistake Puzzles',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFF8FAFC),
                    ),
                  ),
                ],
              ),
              if (puzzles.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      key: const Key('puzzle_progress_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFF334155)),
                      ),
                      child: Text(
                        'Puzzle ${currentIndex + 1} / ${puzzles.length}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      key: const Key('puzzle_solved_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF064E3B).withOpacity(0.5),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0xFF10B981).withOpacity(0.5),
                        ),
                      ),
                      child: Text(
                        'Solved: $solvedCount',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFA7F3D0),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (currentPuzzle == null)
            Container(
              key: const Key('puzzle_empty_state'),
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF334155)),
              ),
              child: const Text(
                'No blunder or miss puzzles queued yet — clean play! Analyze more games to build your personal puzzle deck.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final puzzle = currentPuzzle!;
                final maxBoardSize = isWide
                    ? math.min(340.0, constraints.maxWidth * 0.44)
                    : math.min(340.0, constraints.maxWidth);
                final boardSize = math.max(220.0, maxBoardSize);

                final isSolvedOrRevealed = status == _PuzzleStatus.correct ||
                    status == _PuzzleStatus.revealed;
                final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
                final hintSq = (showHint &&
                        !isSolvedOrRevealed &&
                        bestUci.length >= 2)
                    ? bestUci.substring(0, 2)
                    : null;
                final validMoves = isSolvedOrRevealed
                    ? const <String, Set<String>>{}
                    : legalMovesBySquareRules(puzzle.move.fenBefore);

                final boardWidget = Center(
                  child: ReviewBoard(
                    key: const Key('puzzle_board'),
                    size: boardSize,
                    fen: boardFen ?? puzzle.move.fenBefore,
                    whiteAtBottom: puzzle.userColor.toLowerCase() != 'black',
                    lastMoveUci: lastMoveUci,
                    bestMoveUci: isSolvedOrRevealed && bestUci.length >= 4
                        ? bestUci
                        : null,
                    hintSquare: hintSq,
                    interactive: !isSolvedOrRevealed,
                    validMoves: validMoves,
                    onMovePlayed: onMovePlayed,
                  ),
                );

                final detailsPanel = _PuzzleDetailsPanel(
                  puzzle: puzzle,
                  status: status,
                  showHint: showHint,
                  hintSquare: hintSq,
                  hasMorePuzzles: puzzles.length > 1,
                  realizer: realizer,
                  onHint: onHint,
                  onShowSolution: onShowSolution,
                  onNextPuzzle: onNextPuzzle,
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      boardWidget,
                      const SizedBox(width: 20),
                      Expanded(child: detailsPanel),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    boardWidget,
                    const SizedBox(height: 14),
                    detailsPanel,
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _PuzzleDetailsPanel extends StatelessWidget {
  const _PuzzleDetailsPanel({
    required this.puzzle,
    required this.status,
    required this.showHint,
    required this.hintSquare,
    required this.hasMorePuzzles,
    required this.realizer,
    required this.onHint,
    required this.onShowSolution,
    required this.onNextPuzzle,
  });

  final MistakePuzzle puzzle;
  final _PuzzleStatus status;
  final bool showHint;
  final String? hintSquare;
  final bool hasMorePuzzles;
  final TemplateRealizer? realizer;
  final VoidCallback onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback onNextPuzzle;

  @override
  Widget build(BuildContext context) {
    final cls = MoveClassification.fromDbValue(puzzle.move.classification);
    final style = ClassificationStyle.of(cls);
    final moveNumber = (puzzle.move.ply + 1) ~/ 2;
    final openingPart = (puzzle.openingName != null &&
            puzzle.openingName!.trim().isNotEmpty)
        ? ' · ${puzzle.openingName!.trim()}'
        : '';
    final isSolvedOrRevealed =
        status == _PuzzleStatus.correct || status == _PuzzleStatus.revealed;
    final bestLabel =
        puzzle.move.bestMoveSan ?? puzzle.move.bestMoveUci ?? 'best move';

    final (bannerText, bgColor, borderColor, textColor, icon) =
        switch (status) {
      _PuzzleStatus.correct => (
          'Correct! You found the best move ($bestLabel).',
          const Color(0xFF064E3B).withOpacity(0.55),
          const Color(0xFF10B981),
          const Color(0xFFA7F3D0),
          Icons.check_circle_rounded,
        ),
      _PuzzleStatus.incorrect => (
          'Not quite — try again!',
          const Color(0xFF4C0519).withOpacity(0.75),
          const Color(0xFFF43F5E),
          const Color(0xFFFECDD3),
          Icons.cancel_rounded,
        ),
      _PuzzleStatus.revealed => (
          'Solution: $bestLabel',
          const Color(0xFF064E3B).withOpacity(0.5),
          const Color(0xFF10B981),
          const Color(0xFFA7F3D0),
          Icons.lightbulb_rounded,
        ),
      _PuzzleStatus.waiting => (
          showHint && hintSquare != null
              ? 'Hint: Move the piece on ${hintSquare!.toUpperCase()}.'
              : 'Your turn as ${puzzle.userColor == 'black' ? 'Black' : 'White'} — find the best move instead of ${puzzle.move.sanMove}.',
          const Color(0xFF451A03).withOpacity(0.5),
          const Color(0xFFF59E0B),
          const Color(0xFFFDE68A),
          showHint ? Icons.lightbulb_outline_rounded : Icons.touch_app_rounded,
        ),
    };

    final explanation = isSolvedOrRevealed
        ? CoachCard.renderExplanation(
            move: puzzle.move,
            gameId: puzzle.gameId,
            templateRealizer: realizer,
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: style.color,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${style.symbol} ${style.label}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: style.foregroundColor,
                ),
              ),
            ),
            Text(
              'vs ${puzzle.opponentName}$openingPart · Move $moveNumber',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFFCBD5E1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          key: const Key('puzzle_feedback_banner'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor.withOpacity(0.6)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: borderColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  bannerText,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (explanation != null) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('puzzle_coach_explanation'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF334155)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.school_outlined,
                      size: 15,
                      color: Color(0xFF34D399),
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Coach Explanation',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF34D399),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  explanation,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: Color(0xFFE2E8F0),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!isSolvedOrRevealed) ...[
              OutlinedButton.icon(
                key: const Key('puzzle_hint_button'),
                onPressed: onHint,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFBBF24),
                  side: BorderSide(
                    color: const Color(0xFFF59E0B).withOpacity(0.5),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.lightbulb_outline_rounded, size: 16),
                label: const Text(
                  'Hint',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('puzzle_show_solution_button'),
                onPressed: onShowSolution,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF34D399),
                  side: BorderSide(
                    color: const Color(0xFF10B981).withOpacity(0.5),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text(
                  'Show Solution',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            if (isSolvedOrRevealed)
              FilledButton.icon(
                key: const Key('puzzle_next_button'),
                onPressed: hasMorePuzzles ? onNextPuzzle : null,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: const Text(
                  'Next Puzzle',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              )
            else
              TextButton.icon(
                key: const Key('puzzle_next_button'),
                onPressed: hasMorePuzzles ? onNextPuzzle : null,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFCBD5E1),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.skip_next_rounded, size: 16),
                label: const Text(
                  'Skip',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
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
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFFCBD5E1),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(count > 0 ? 0.16 : 0.06),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(count > 0 ? 0.45 : 0.18)),
      ),
      child: Text(
        '$symbol $count',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: count > 0 ? color : const Color(0xFF64748B),
        ),
      ),
    );
  }
}
