import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/presentation/widgets/eval_graph.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Move _makeMove({
  required int ply,
  int? cpAfter,
  int? mateAfter,
  String classification = 'best',
}) {
  return Move(
    id: ply,
    gameId: 1,
    ply: ply,
    fenBefore: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    fenAfter: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
    uciMove: 'e2e4',
    sanMove: 'e4',
    bestMoveUci: 'e2e4',
    bestMoveSan: 'e4',
    cpEvalBefore: 20,
    mateEvalBefore: null,
    cpEvalAfter: cpAfter,
    mateEvalAfter: mateAfter,
    secondBestCp: 10,
    secondBestMate: null,
    bestPvUci: 'e2e4 e7e5',
    refutationPvUci: null,
    winPctDrop: 0.0,
    moveAccuracy: 98.0,
    classification: classification,
    motifFactsJson: null,
  );
}

void main() {
  group('EvalGraph helpers', () {
    test('clamps centipawns and mates into [-10.0, +10.0]', () {
      expect(EvalGraph.clampEvalPawns(cpWhite: 250), closeTo(2.5, 0.001));
      expect(EvalGraph.clampEvalPawns(cpWhite: 1800), 10.0);
      expect(EvalGraph.clampEvalPawns(cpWhite: -2500), -10.0);
      expect(EvalGraph.clampEvalPawns(mateWhite: 3), 10.0);
      expect(EvalGraph.clampEvalPawns(mateWhite: -2), -10.0);
    });

    test('builds spots starting at ply 0 and preserves checkmate polarity', () {
      final moves = [
        _makeMove(ply: 1, cpAfter: 40),
        _makeMove(ply: 2, cpAfter: -120),
        _makeMove(ply: 3, mateAfter: 2),
        _makeMove(ply: 5, mateAfter: 0), // White delivers checkmate -> +10.0
        _makeMove(ply: 6, mateAfter: 0), // Black delivers checkmate -> -10.0
      ];
      final spots = EvalGraph.buildSpots(moves);
      expect(spots.length, 6);
      expect(spots[0], const FlSpot(0, 0));
      expect(spots[1], const FlSpot(1, 0.4));
      expect(spots[2], const FlSpot(2, -1.2));
      expect(spots[3], const FlSpot(3, 10.0));
      expect(spots[4], const FlSpot(5, 10.0));
      expect(spots[5], const FlSpot(6, -10.0));
    });
  });

  group('EvalGraph widget', () {
    testWidgets('shows empty placeholder when moves list is empty',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EvalGraph(
              moves: const [],
              currentPly: 0,
              onSelectPly: (_) {},
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('eval_graph_empty')), findsOneWidget);
    });

    testWidgets('renders LineChart and invokes onSelectPly exactly once per tap',
        (tester) async {
      final selectedPlies = <int>[];
      final moves = [
        _makeMove(ply: 1, cpAfter: 50),
        _makeMove(ply: 2, cpAfter: -50),
        _makeMove(ply: 3, cpAfter: 200),
        _makeMove(ply: 4, cpAfter: -300),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: 400,
                child: EvalGraph(
                  moves: moves,
                  currentPly: 1,
                  onSelectPly: selectedPlies.add,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LineChart), findsOneWidget);

      final rect = tester.getRect(find.byType(LineChart));
      // Tap near 75% across the chart (around ply 3)
      await tester.tapAt(Offset(rect.left + rect.width * 0.75, rect.center.dy));
      await tester.pump();

      expect(selectedPlies.length, 1);
      expect(selectedPlies.first, inInclusiveRange(2, 4));
    });

    testWidgets(
        'plots key moment dots (blunder/miss/mistake/great) with borderless horizontal grid and brighter Black fill',
        (tester) async {
      final moves = [
        _makeMove(ply: 1, cpAfter: 50, classification: 'great'),
        _makeMove(ply: 2, cpAfter: -80, classification: 'mistake'),
        _makeMove(ply: 3, cpAfter: 20, classification: 'miss'),
        _makeMove(ply: 4, cpAfter: -400, classification: 'blunder'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: EvalGraph(
                moves: moves,
                currentPly: 0,
                onSelectPly: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chart = tester.widget<LineChart>(find.byType(LineChart));
      final data = chart.data;
      expect(data.borderData.show, isFalse);
      expect(data.gridData.show, isTrue);
      expect(data.gridData.drawVerticalLine, isFalse);

      final bar = data.lineBarsData.single;
      expect(
        bar.aboveBarData.color,
        const Color(0xFF334155).withValues(alpha: 0.55),
      );
      // Key moments at plies 1..4 all show dots
      for (final spot in bar.spots) {
        expect(bar.dotData.checkToShowDot(spot, bar), isTrue);
      }
    });

    testWidgets(
        'renders flat dashed neutral line without blunder dots when isQuizMasked is true',
        (tester) async {
      final moves = [
        _makeMove(ply: 1, cpAfter: 50, classification: 'great'),
        _makeMove(ply: 2, cpAfter: -400, classification: 'blunder'),
        _makeMove(ply: 3, cpAfter: 20, classification: 'miss'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: EvalGraph(
                moves: moves,
                currentPly: 2,
                isQuizMasked: true,
                onSelectPly: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chart = tester.widget<LineChart>(find.byType(LineChart));
      final bar = chart.data.lineBarsData.single;
      expect(bar.dashArray, isNotNull);
      expect(bar.belowBarData.show, isFalse);
      expect(bar.aboveBarData.show, isFalse);
      for (final spot in bar.spots) {
        expect(spot.y, 0.0);
        final expectedDot = spot.x.round() == 2;
        expect(bar.dotData.checkToShowDot(spot, bar), expectedDot);
      }
    });
  });
}
