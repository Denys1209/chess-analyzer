import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/coach/template_realizer.dart';
import '../../domain/engine/chess_rules.dart';
import '../../domain/models/insights_models.dart';
import '../../domain/models/move_classification.dart';
import '../providers/app_providers.dart';
import '../theme/app_palette.dart';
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
  bool _isDraggingBoard = false;
  final Map<String, Set<int>> _solvedMoveIdsByUser = <String, Set<int>>{};

  String _userKey(String username) => username.trim().toLowerCase();

  void _resetPuzzleState() {
    _currentPuzzleIndex = 0;
    _activePuzzleMoveId = null;
    _puzzleStatus = _PuzzleStatus.waiting;
    _showHint = false;
    _puzzleBoardFen = null;
    _puzzleLastMoveUci = null;
    _isDraggingBoard = false;
  }

  void _handlePuzzleMovePlayed(
    String activeUsername,
    MistakePuzzle puzzle,
    String playedUci,
  ) {
    final isSame = _activePuzzleMoveId == puzzle.move.id;
    final currentStatus = isSame ? _puzzleStatus : _PuzzleStatus.waiting;
    if (currentStatus == _PuzzleStatus.correct ||
        currentStatus == _PuzzleStatus.revealed) {
      return;
    }

    final expected = (puzzle.move.bestMoveUci ?? '').trim().toLowerCase();
    final actual = playedUci.trim().toLowerCase();
    // Require exact UCI match (including 5-char promotion suffix like e7e8n).
    final isMatch = expected.isNotEmpty && actual == expected;

    if (isMatch) {
      HapticFeedback.mediumImpact();
      final afterFen = applyUciMoveRules(puzzle.move.fenBefore, expected) ??
          puzzle.move.fenBefore;
      final key = _userKey(activeUsername);
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _puzzleStatus = _PuzzleStatus.correct;
        _showHint = false;
        _puzzleBoardFen = afterFen;
        _puzzleLastMoveUci = actual;
        _isDraggingBoard = false;
        _solvedMoveIdsByUser.putIfAbsent(key, () => <int>{}).add(
              puzzle.move.id,
            );
      });
    } else {
      HapticFeedback.lightImpact();
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _puzzleStatus = _PuzzleStatus.incorrect;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
      });
    }
  }

  void _showPuzzleHint(MistakePuzzle puzzle) {
    final isSame = _activePuzzleMoveId == puzzle.move.id;
    final currentStatus = isSame ? _puzzleStatus : _PuzzleStatus.waiting;
    if (currentStatus == _PuzzleStatus.correct ||
        currentStatus == _PuzzleStatus.revealed) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _activePuzzleMoveId = puzzle.move.id;
      _puzzleStatus = _PuzzleStatus.waiting;
      _puzzleBoardFen = isSame
          ? (_puzzleBoardFen ?? puzzle.move.fenBefore)
          : puzzle.move.fenBefore;
      _showHint = true;
    });
  }

  void _revealPuzzleSolution(MistakePuzzle puzzle) {
    HapticFeedback.selectionClick();
    final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
    final solvedFen = bestUci.length >= 4
        ? applyUciMoveRules(puzzle.move.fenBefore, bestUci)
        : null;
    setState(() {
      _activePuzzleMoveId = puzzle.move.id;
      _puzzleStatus = _PuzzleStatus.revealed;
      _showHint = false;
      _puzzleBoardFen = solvedFen ?? puzzle.move.fenBefore;
      _puzzleLastMoveUci = bestUci.length >= 4 ? bestUci : null;
      _isDraggingBoard = false;
    });
  }

  void _advancePuzzle(List<MistakePuzzle> puzzles, int safeCurrentIndex) {
    if (puzzles.isEmpty) return;
    HapticFeedback.selectionClick();
    final nextIndex = (safeCurrentIndex + 1) % puzzles.length;
    final nextPuzzle = puzzles[nextIndex];
    setState(() {
      _currentPuzzleIndex = nextIndex;
      _activePuzzleMoveId = nextPuzzle.move.id;
      _puzzleStatus = _PuzzleStatus.waiting;
      _showHint = false;
      _puzzleBoardFen = nextPuzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
      _isDraggingBoard = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    ref.listen<String>(activeUsernameProvider, (previous, next) {
      if (previous != null &&
          _userKey(previous) != _userKey(next)) {
        setState(_resetPuzzleState);
      }
    });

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

              // Derive effective puzzle state purely without mutating fields in build().
              final puzzles = summary.puzzles;
              final int safeIndex = puzzles.isEmpty
                  ? 0
                  : _currentPuzzleIndex.clamp(0, puzzles.length - 1);
              final MistakePuzzle? currentPuzzle =
                  puzzles.isEmpty ? null : puzzles[safeIndex];
              final bool isSamePuzzle = currentPuzzle != null &&
                  _activePuzzleMoveId == currentPuzzle.move.id;
              final _PuzzleStatus effectiveStatus =
                  isSamePuzzle ? _puzzleStatus : _PuzzleStatus.waiting;
              final bool effectiveShowHint = isSamePuzzle && _showHint;
              final String? effectiveBoardFen = isSamePuzzle
                  ? (_puzzleBoardFen ?? currentPuzzle.move.fenBefore)
                  : currentPuzzle?.move.fenBefore;
              final String? effectiveLastMoveUci =
                  isSamePuzzle ? _puzzleLastMoveUci : null;
              final int solvedCount =
                  _solvedMoveIdsByUser[_userKey(activeUsername)]?.length ?? 0;

              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 760;

                  return ListView(
                    key: const Key('insights_list_view'),
                    physics: _isDraggingBoard
                        ? const NeverScrollableScrollPhysics()
                        : null,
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
                        status: effectiveStatus,
                        showHint: effectiveShowHint,
                        boardFen: effectiveBoardFen,
                        lastMoveUci: effectiveLastMoveUci,
                        solvedCount: solvedCount,
                        isWide: isWide,
                        realizer: realizer,
                        onBoardPointerDown: () {
                          if (!_isDraggingBoard) {
                            setState(() => _isDraggingBoard = true);
                          }
                        },
                        onBoardPointerEnd: () {
                          if (_isDraggingBoard) {
                            setState(() => _isDraggingBoard = false);
                          }
                        },
                        onMovePlayed: currentPuzzle == null
                            ? null
                            : (uci) => _handlePuzzleMovePlayed(
                                  activeUsername,
                                  currentPuzzle,
                                  uci,
                                ),
                        onHint: currentPuzzle == null
                            ? null
                            : () => _showPuzzleHint(currentPuzzle),
                        onShowSolution: currentPuzzle == null
                            ? null
                            : () => _revealPuzzleSolution(currentPuzzle),
                        onNextPuzzle: () =>
                            _advancePuzzle(puzzles, safeIndex),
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
    required this.onBoardPointerDown,
    required this.onBoardPointerEnd,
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
  final VoidCallback onBoardPointerDown;
  final VoidCallback onBoardPointerEnd;
  final ValueChanged<String>? onMovePlayed;
  final VoidCallback? onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback onNextPuzzle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      key: const Key('mistake_puzzle_section'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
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
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.extension_rounded,
                    size: 18,
                    color: palette.emeraldLight,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Personal Mistake Puzzles',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (puzzles.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Container(
                      key: const Key('puzzle_progress_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.background,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: palette.border),
                      ),
                      child: Text(
                        'Puzzle ${currentIndex + 1} / ${puzzles.length}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                    Container(
                      key: const Key('puzzle_solved_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.emeraldDarkBg.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: palette.emerald.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        'Solved: $solvedCount',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: palette.emeraldText,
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
                color: palette.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.border),
              ),
              child: Text(
                'No blunder or miss puzzles queued yet — clean play! Analyze more games to build your personal puzzle deck.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: palette.textMuted),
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
                final isInteractive = !isSolvedOrRevealed;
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
                  child: Listener(
                    onPointerDown:
                        isInteractive ? (_) => onBoardPointerDown() : null,
                    onPointerUp: (_) => onBoardPointerEnd(),
                    onPointerCancel: (_) => onBoardPointerEnd(),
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
                      interactive: isInteractive,
                      validMoves: validMoves,
                      onMovePlayed: onMovePlayed,
                      semanticsLabel:
                          'Personal mistake puzzle board, Puzzle ${currentIndex + 1} of ${puzzles.length}',
                    ),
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
  final VoidCallback? onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback onNextPuzzle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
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
          palette.emeraldDarkBg.withValues(alpha: 0.55),
          palette.emerald,
          palette.emeraldText,
          Icons.check_circle_rounded,
        ),
      _PuzzleStatus.incorrect => (
          'Not quite — try again!',
          palette.errorDarkBg.withValues(alpha: 0.75),
          palette.errorRose,
          palette.errorText,
          Icons.cancel_rounded,
        ),
      _PuzzleStatus.revealed => (
          'Solution: $bestLabel',
          palette.emeraldDarkBg.withValues(alpha: 0.5),
          palette.emerald,
          palette.emeraldText,
          Icons.lightbulb_rounded,
        ),
      _PuzzleStatus.waiting => (
          showHint && hintSquare != null
              ? 'Hint: Move the piece on ${hintSquare!.toUpperCase()}.'
              : 'Your turn as ${puzzle.userColor == 'black' ? 'Black' : 'White'} — find the best move instead of ${puzzle.move.sanMove}.',
          palette.amberDarkBg.withValues(alpha: 0.5),
          palette.amber,
          palette.amberText,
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
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: palette.textSubtle,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          label: bannerText,
          child: Container(
            key: const Key('puzzle_feedback_banner'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor.withValues(alpha: 0.6)),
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
        ),
        if (explanation != null) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('puzzle_coach_explanation'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.school_outlined,
                      size: 15,
                      color: palette.emeraldLight,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Coach Explanation',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.emeraldLight,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  explanation,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: palette.textSecondary,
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
                  foregroundColor: palette.amberLight,
                  side: BorderSide(
                    color: palette.amber.withValues(alpha: 0.5),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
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
                  foregroundColor: palette.emeraldLight,
                  side: BorderSide(
                    color: palette.emerald.withValues(alpha: 0.5),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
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
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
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
                  foregroundColor: palette.textSubtle,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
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
