import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/utils/win_probability.dart';
import '../../data/db/app_database.dart';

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
    if (moves.isEmpty) {
      return Container(
        key: const Key('eval_graph_empty'),
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF334155)),
        ),
        alignment: Alignment.center,
        child: const Text(
          'No evaluation data available',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
      );
    }

    final spots = buildSpots(moves);
    final maxPly = moves.last.ply;
    final clampedPly = currentPly.clamp(0, maxPly);

    return Container(
      key: const Key('eval_graph'),
      height: height,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: maxPly.toDouble(),
          minY: -maxAbsPawns,
          maxY: maxAbsPawns,
          clipData: const FlClipData.all(),
          backgroundColor: const Color(0xFF0F172A),
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(
            show: true,
            border: Border.all(color: const Color(0xFF334155), width: 1),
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
                color: const Color(0xFF10B981),
                strokeWidth: 2,
              ),
            ],
          ),
          lineTouchData: LineTouchData(
            enabled: true,
            handleBuiltInTouches: false,
            touchSpotThreshold: 60,
            touchCallback: (FlTouchEvent event, LineTouchResponse? response) {
              if (event is FlTapUpEvent ||
                  event is FlTapDownEvent ||
                  event is FlPanUpdateEvent) {
                final touched = response?.lineBarSpots;
                if (touched != null && touched.isNotEmpty) {
                  final targetPly = touched.first.x.round().clamp(0, maxPly);
                  onSelectPly(targetPly);
                }
              }
            },
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: false,
              color: const Color(0xFFF8FAFC),
              barWidth: 2,
              isStrokeCapRound: true,
              belowBarData: BarAreaData(
                show: true,
                cutOffY: 0,
                applyCutOffY: true,
                color: const Color(0xFFE2E8F0).withOpacity(0.28),
              ),
              aboveBarData: BarAreaData(
                show: true,
                cutOffY: 0,
                applyCutOffY: true,
                color: const Color(0xFF020617).withOpacity(0.55),
              ),
              dotData: FlDotData(
                show: true,
                checkToShowDot: (spot, barData) =>
                    spot.x.round() == clampedPly,
                getDotPainter: (spot, percent, barData, index) {
                  return FlDotCirclePainter(
                    radius: 4.5,
                    color: const Color(0xFF10B981),
                    strokeWidth: 2,
                    strokeColor: const Color(0xFFF8FAFC),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
