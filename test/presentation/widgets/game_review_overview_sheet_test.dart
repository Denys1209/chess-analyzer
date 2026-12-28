import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/models/move_classification.dart';
import 'package:chess_analyzer/presentation/widgets/game_review_overview_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Game _sampleGame({
  double? whiteAccuracy = 88.5,
  double? blackAccuracy = 72.0,
}) {
  return Game(
    id: 1,
    chesscomUrl: 'https://www.chess.com/game/live/12345',
    username: 'hikaru',
    userColor: 'white',
    whitePlayer: 'Hikaru',
    blackPlayer: 'Carlsen',
    whiteRating: 2150,
    blackRating: 2150,
    result: '1-0',
    timeControl: '180',
    timeClass: 'blitz',
    openingName: 'Italian Game',
    ecoCode: 'C50',
    playedAt: 1732500000,
    pgn: '1. e4 e5 1-0',
    analysisStatus: 'done',
    whiteAccuracy: whiteAccuracy,
    blackAccuracy: blackAccuracy,
  );
}

Move _move({
  required int ply,
  required String classification,
  double moveAccuracy = 90.0,
}) {
  return Move(
    id: ply,
    gameId: 1,
    ply: ply,
    fenBefore: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    fenAfter: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
    uciMove: 'e2e4',
    sanMove: 'e4',
    winPctDrop: 0.0,
    moveAccuracy: moveAccuracy,
    classification: classification,
  );
}

void main() {
  group('GameReviewSummary', () {
    test('counts classifications per side and computes phase badges & ratings',
        () {
      final game = _sampleGame(whiteAccuracy: 90.0, blackAccuracy: 70.0);
      final moves = <Move>[
        _move(ply: 1, classification: 'book', moveAccuracy: 100.0),
        _move(ply: 2, classification: 'book', moveAccuracy: 100.0),
        _move(ply: 3, classification: 'great', moveAccuracy: 98.0),
        _move(ply: 4, classification: 'inaccuracy', moveAccuracy: 60.0),
        _move(ply: 21, classification: 'best', moveAccuracy: 95.0),
        _move(ply: 22, classification: 'blunder', moveAccuracy: 20.0),
        _move(ply: 51, classification: 'excellent', moveAccuracy: 85.0),
        _move(ply: 52, classification: 'mistake', moveAccuracy: 45.0),
      ];

      final summary = GameReviewSummary.fromGameAndMoves(
        game: game,
        moves: moves,
      );

      expect(summary.whiteCounts[MoveClassification.book], 1);
      expect(summary.whiteCounts[MoveClassification.great], 1);
      expect(summary.whiteCounts[MoveClassification.best], 1);
      expect(summary.whiteCounts[MoveClassification.excellent], 1);
      expect(summary.whiteCounts[MoveClassification.blunder], 0);

      expect(summary.blackCounts[MoveClassification.book], 1);
      expect(summary.blackCounts[MoveClassification.inaccuracy], 1);
      expect(summary.blackCounts[MoveClassification.blunder], 1);
      expect(summary.blackCounts[MoveClassification.mistake], 1);

      expect(summary.whiteGameRating, greaterThan(summary.blackGameRating));
      expect(summary.phases.map((p) => p.label), [
        'Opening',
        'Middlegame',
        'Endgame',
      ]);
      // Great (>= 92%) ranks above Best (>= 84%)
      expect(summary.phases[0].whiteRatingBadge, MoveClassification.great);
      expect(summary.phases[1].blackRatingBadge, MoveClassification.blunder);
      // Endgame white has 85.0% -> Best (below Great)
      expect(summary.phases[2].whiteRatingBadge, MoveClassification.best);
    });
  });

  group('GameReviewOverviewSheet', () {
    testWidgets(
        'renders all 9 active classifications, ratings, phases, toggle, and Start Review CTA',
        (tester) async {
      var started = false;
      final game = _sampleGame();
      final moves = <Move>[
        _move(ply: 1, classification: 'book', moveAccuracy: 100.0),
        _move(ply: 2, classification: 'book', moveAccuracy: 100.0),
        _move(ply: 3, classification: 'great', moveAccuracy: 98.0),
        _move(ply: 4, classification: 'blunder', moveAccuracy: 15.0),
        _move(ply: 21, classification: 'best', moveAccuracy: 96.0),
        _move(ply: 22, classification: 'inaccuracy', moveAccuracy: 55.0),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: ChessAnalyzerApp.buildDarkTheme(),
          home: Scaffold(
            body: GameReviewOverviewSheet(
              game: game,
              moves: moves,
              onStartReview: () => started = true,
            ),
          ),
        ),
      );

      expect(find.text('Game Overview'), findsOneWidget);
      expect(find.text('Great'), findsOneWidget);
      expect(find.text('Best'), findsOneWidget);
      expect(find.text('Excellent'), findsOneWidget);
      expect(find.text('Good'), findsOneWidget);
      expect(find.text('Book'), findsOneWidget);
      expect(find.text('Inaccuracy'), findsOneWidget);
      expect(find.text('Mistake'), findsOneWidget);
      expect(find.text('Miss'), findsOneWidget);
      expect(find.text('Blunder'), findsOneWidget);
      expect(find.text('Brilliant'), findsNothing);

      expect(find.text('Game Rating'), findsOneWidget);
      expect(find.text('Opening'), findsOneWidget);
      expect(find.text('Middlegame'), findsOneWidget);
      expect(find.text('Endgame'), findsNothing);

      // Collapse toggle hides Excellent/Good/Book rows cleanly.
      final toggleBtn = find.byKey(const Key('overview_toggle_rows_button'));
      await tester.ensureVisible(toggleBtn);
      await tester.pumpAndSettle();
      await tester.tap(toggleBtn);
      await tester.pumpAndSettle();
      expect(find.text('Excellent'), findsNothing);
      expect(find.text('Blunder'), findsOneWidget);

      // Start Review button invokes callback.
      await tester.tap(find.byKey(const Key('start_review_button')));
      await tester.pump();
      expect(started, isTrue);
    });

    testWidgets(
        'invokes onJumpToPly for classification rows, phase rows, and Review Key Moments CTA',
        (tester) async {
      final jumpedPlies = <int>[];
      final game = _sampleGame();
      final moves = <Move>[
        _move(ply: 1, classification: 'book', moveAccuracy: 100.0),
        _move(ply: 4, classification: 'blunder', moveAccuracy: 15.0),
        _move(ply: 22, classification: 'mistake', moveAccuracy: 45.0),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: ChessAnalyzerApp.buildDarkTheme(),
          home: Scaffold(
            body: GameReviewOverviewSheet(
              game: game,
              moves: moves,
              onStartReview: () {},
              onJumpToPly: jumpedPlies.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Compact Metric | White | Black column headers above Accuracy
      expect(find.byKey(const Key('overview_column_headers')), findsOneWidget);
      expect(find.text('Metric'), findsOneWidget);
      expect(find.text('White'), findsOneWidget);
      expect(find.text('Black'), findsOneWidget);

      // Key Moments (2) button jumps to first key moment (ply 4)
      expect(find.text('Key Moments (2)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('review_key_moments_button')));
      await tester.pump();
      expect(jumpedPlies, [4]);

      // Tappable rows display trailing chevron affordance
      expect(find.byIcon(Icons.chevron_right_rounded), findsWidgets);

      // Tapping Mistake row jumps to ply 22
      final mistakeRow = find.byKey(const Key('overview_row_mistake'));
      await tester.ensureVisible(mistakeRow);
      await tester.pumpAndSettle();
      await tester.tap(mistakeRow);
      await tester.pump();
      expect(jumpedPlies, [4, 22]);

      // Tapping Middlegame phase row jumps to ply 22
      final middlegameRow = find.byKey(const Key('overview_phase_middlegame'));
      await tester.ensureVisible(middlegameRow);
      await tester.pumpAndSettle();
      await tester.tap(middlegameRow);
      await tester.pump();
      expect(jumpedPlies, [4, 22, 22]);

      // Zero counts use regular-weight muted color (#94A3B8) for WCAG AA contrast
      final zeroGreatText = tester.widget<Text>(
        find.byKey(const Key('overview_white_great')),
      );
      expect(zeroGreatText.style?.color, const Color(0xFF94A3B8));
      expect(zeroGreatText.style?.fontWeight, FontWeight.w400);
    });
  });
}
