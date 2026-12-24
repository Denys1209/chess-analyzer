import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/utils/win_probability.dart';
import '../../data/db/app_database.dart';
import '../theme/app_palette.dart';

/// Interactive evaluation graph plotting clamped White advantage across all plies.
class EvalGraph extends StatelessWidget {
  const EvalGraph({
    super.key,
    required this.moves,
    required this.currentPly,
    required this.onSelectPly,
    this.height = 104,
  });

  /// Analyzed moves ordered by `ply` ascending.
  final List<Move> moves;

  /// Currently selected ply (`0` = starting position, `1..moves.length` = ply).
  final int currentPly;

  /// Called when the user taps or scrubs to a ply on the graph.
  final ValueChanged<int> onSelectPly;

  /// Fixed height of the chart container.
  final double height;

  /// Maximum absolute pawn value shown on the vertical axis (`±10.0`).
  static const double maxAbsPawns = 10.0;

  /// Converts a White-perspective evaluation to a clamped pawn score in
  /// `[-maxAbsPawns, +maxAbsPawns]`.
  static double clampEvalPawns({int? cpWhite, int? mateWhite}) {
    final whiteCp = evalToWhiteCp(cpWhite: cpWhite, mateWhite: mateWhite);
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

    final spots = buildSpots(moves);
    final maxPly = moves.last.ply;
    final clampedPly = currentPly.clamp(0, maxPly);

    return Semantics(
      label: 'Evaluation graph, ply $clampedPly of $maxPly',
      child: Container(
        key: const Key('eval_graph'),
        height: height,
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: maxPly.toDouble(),
            minY: -maxAbsPawns,
            maxY: maxAbsPawns,
            clipData: const FlClipData.all(),
            backgroundColor: palette.background,
            gridData: const FlGridData(show: false),
            titlesData: const FlTitlesData(show: false),
            borderData: FlBorderData(
              show: true,
              border: Border.all(color: palette.border, width: 1),
            ),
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
              touchCallback: (FlTouchEvent event, LineTouchResponse? response) {
                if (event is FlTapDownEvent || event is FlPanUpdateEvent) {
                  final touched = response?.lineBarSpots;
                  if (touched != null && touched.isNotEmpty) {
                    final targetPly = touched.first.x.round().clamp(0, maxPly);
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
                color: palette.textPrimary,
                barWidth: 2,
                isStrokeCapRound: true,
                belowBarData: BarAreaData(
                  show: true,
                  cutOffY: 0,
                  applyCutOffY: true,
                  color: palette.textSecondary.withValues(alpha: 0.28),
                ),
                aboveBarData: BarAreaData(
                  show: true,
                  cutOffY: 0,
                  applyCutOffY: true,
                  color: const Color(0xFF020617).withValues(alpha: 0.55),
                ),
                dotData: FlDotData(
                  show: true,
                  checkToShowDot: (spot, barData) =>
                      spot.x.round() == clampedPly,
                  getDotPainter: (spot, percent, barData, index) {
                    return FlDotCirclePainter(
                      radius: 4.5,
                      color: palette.emerald,
                      strokeWidth: 2,
                      strokeColor: palette.textPrimary,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
