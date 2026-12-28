import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/utils/win_probability.dart';
import '../../data/db/app_database.dart';
import '../../domain/models/move_classification.dart';
import '../theme/app_palette.dart';
import 'classification_style.dart';

/// Interactive evaluation graph plotting clamped White advantage across all plies.
class EvalGraph extends StatelessWidget {
  const EvalGraph({
    super.key,
    required this.moves,
    required this.currentPly,
    required this.onSelectPly,
    this.height = 104,
    this.isQuizMasked = false,
  });

  /// Analyzed moves ordered by `ply` ascending.
  final List<Move> moves;

  /// Currently selected ply (`0` = starting position, `1..moves.length` = ply).
  final int currentPly;

  /// Called when the user taps or scrubs to a ply on the graph.
  final ValueChanged<int> onSelectPly;

  /// Fixed height of the chart container.
  final double height;

  /// When `true`, hides the evaluation curve and key-moment dots behind a flat
  /// neutral dashed line so Quiz mode does not spoil mistakes.
  final bool isQuizMasked;

  /// Maximum absolute pawn value shown on the vertical axis (`±10.0`).
  static const double maxAbsPawns = 10.0;

  /// Converts a White-perspective evaluation to a clamped pawn score in
  /// `[-maxAbsPawns, +maxAbsPawns]`.
  static double clampEvalPawns({
    int? cpWhite,
    int? mateWhite,
    bool? isWhiteToMove,
  }) {
    final whiteCp = evalToWhiteCp(
      cpWhite: cpWhite,
      mateWhite: mateWhite,
      isWhiteToMove: isWhiteToMove,
    );
    return (whiteCp / 100.0).clamp(-maxAbsPawns, maxAbsPawns).toDouble();
  }

  /// Builds the `FlSpot` series starting at ply `0` (0.0) through all [moves].
  static List<FlSpot> buildSpots(List<Move> moves) {
    final spots = <FlSpot>[const FlSpot(0, 0)];
    for (final move in moves) {
      spots.add(
        FlSpot(
          move.ply.toDouble(),
          clampEvalPawns(
            cpWhite: move.cpEvalAfter,
            mateWhite: move.mateEvalAfter,
            isWhiteToMove: !move.ply.isOdd,
          ),
        ),
      );
    }
    return spots;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (moves.isEmpty) {
      return Semantics(
        label: 'Evaluation graph: no data available',
        child: Container(
          key: const Key('eval_graph_empty'),
          height: height,
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.border),
          ),
          alignment: Alignment.center,
          child: Text(
            'No evaluation data available',
            style: TextStyle(fontSize: 12, color: palette.textMuted),
          ),
        ),
      );
    }

    final maxPly = moves.last.ply;
    final clampedPly = currentPly.clamp(0, maxPly);
    final spots = isQuizMasked
        ? <FlSpot>[
            const FlSpot(0, 0),
            for (final move in moves) FlSpot(move.ply.toDouble(), 0),
          ]
        : buildSpots(moves);
    final keyMomentMarkers = <int, MoveClassification>{};
    if (!isQuizMasked) {
      for (final move in moves) {
        final cls = MoveClassification.fromDbValue(move.classification);
        if (cls == MoveClassification.blunder ||
            cls == MoveClassification.miss ||
            cls == MoveClassification.mistake ||
            cls == MoveClassification.great) {
          keyMomentMarkers[move.ply] = cls;
        }
      }
    }

    return Semantics(
      label: isQuizMasked
          ? 'Evaluation graph hidden in Quiz mode, ply $clampedPly of $maxPly'
          : 'Evaluation graph, ply $clampedPly of $maxPly',
      child: Container(
        key: const Key('eval_graph'),
        height: height,
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: maxPly.toDouble(),
              minY: -maxAbsPawns,
              maxY: maxAbsPawns,
              clipData: const FlClipData.all(),
              backgroundColor: palette.background,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: 5.0,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: palette.border.withValues(alpha: 0.45),
                  strokeWidth: 0.8,
                ),
              ),
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: false),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: 0,
                    color: const Color(0xFF475569),
                    strokeWidth: 1,
                    dashArray: const [4, 4],
                  ),
                ],
                verticalLines: [
                  VerticalLine(
                    x: clampedPly.toDouble(),
                    color: palette.emerald,
                    strokeWidth: 2,
                  ),
                ],
              ),
              lineTouchData: LineTouchData(
                enabled: true,
                handleBuiltInTouches: false,
                touchSpotThreshold: 60,
                touchCallback:
                    (FlTouchEvent event, LineTouchResponse? response) {
                  if (event is FlTapDownEvent || event is FlPanUpdateEvent) {
                    final touched = response?.lineBarSpots;
                    if (touched != null && touched.isNotEmpty) {
                      final targetPly =
                          touched.first.x.round().clamp(0, maxPly);
                      if (targetPly != clampedPly) {
                        onSelectPly(targetPly);
                      }
                    }
                  }
                },
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  isCurved: false,
                  color: isQuizMasked ? palette.textMuted : palette.textPrimary,
                  barWidth: isQuizMasked ? 1.5 : 2,
                  dashArray: isQuizMasked ? const [6, 4] : null,
                  isStrokeCapRound: true,
                  belowBarData: BarAreaData(
                    show: !isQuizMasked,
                    cutOffY: 0,
                    applyCutOffY: true,
                    color: palette.textSecondary.withValues(alpha: 0.28),
                  ),
                  aboveBarData: BarAreaData(
                    show: !isQuizMasked,
                    cutOffY: 0,
                    applyCutOffY: true,
                    color: const Color(0xFF334155).withValues(alpha: 0.55),
                  ),
                  dotData: FlDotData(
                    show: true,
                    checkToShowDot: (spot, barData) {
                      final ply = spot.x.round();
                      if (isQuizMasked) return ply == clampedPly;
                      return ply == clampedPly ||
                          keyMomentMarkers.containsKey(ply);
                    },
                    getDotPainter: (spot, percent, barData, index) {
                      final ply = spot.x.round();
                      if (ply == clampedPly) {
                        return FlDotCirclePainter(
                          radius: 4.5,
                          color: palette.emerald,
                          strokeWidth: 2,
                          strokeColor: palette.textPrimary,
                        );
                      }
                      final markerCls = keyMomentMarkers[ply];
                      final markerColor = markerCls != null
                          ? ClassificationStyle.of(markerCls).color
                          : palette.emerald;
                      return FlDotCirclePainter(
                        radius: 3.5,
                        color: markerColor,
                        strokeWidth: 1.2,
                        strokeColor: palette.background,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
