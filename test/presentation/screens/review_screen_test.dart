import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/screens/review_screen.dart';
import 'package:chess_analyzer/presentation/widgets/eval_graph.dart';
import 'package:chess_analyzer/presentation/widgets/review_board.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<(AppDatabase, Game)> _seedAnalyzedGame() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db.insertGamesIgnoreDuplicates([
    GamesCompanion.insert(
      chesscomUrl: 'https://www.chess.com/game/live/4001',
      username: 'hikaru',
      userColor: 'white',
      whitePlayer: 'Hikaru',
      blackPlayer: 'OpponentGM',
      whiteRating: 3250,
      blackRating: 3190,
      result: '1-0',
      timeControl: '180',
      timeClass: 'blitz',
      openingName: const Value('Italian Game'),
      ecoCode: const Value('C50'),
      playedAt: 1732500000,
      pgn: '1. e4 e5 2. Nf3 Nc6 3. Bc4 1-0',
      analysisStatus: const Value('done'),
      whiteAccuracy: const Value(84.5),
      blackAccuracy: const Value(78.2),
    ),
  ]);

  final game = (await db.getGamesForUser('hikaru')).first;

  const fen0 = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
  const fen1 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
  const fen2 =
      'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
  const fen3 =
      'rnbqkbnr/pppp1ppp/8/4p3/4P3/7N/PPPP1PPP/RNBQKB1R b KQkq - 1 2';

  final blunderFact = const MotifFact(
    motif: MotifType.hangsPiece,
    piece: 'N',
    square: 'h3',
    playedSan: 'Nh3',
    bestSan: 'Nf3',
  ).toJsonString();

  await db.saveGameAnalysis(
    gameId: game.id,
    whiteAccuracy: 84.5,
    blackAccuracy: 78.2,
    openingName: 'Italian Game',
    ecoCode: 'C50',
    moveEntries: [
      MovesCompanion.insert(
        gameId: game.id,
        ply: 1,
        fenBefore: fen0,
        fenAfter: fen1,
        uciMove: 'e2e4',
        sanMove: 'e4',
        bestMoveUci: const Value('e2e4'),
        bestMoveSan: const Value('e4'),
        cpEvalBefore: const Value(20),
        cpEvalAfter: const Value(30),
        bestPvUci: const Value('e2e4 e7e5 g1f3'),
        winPctDrop: 0.0,
        moveAccuracy: 100.0,
        classification: 'book',
        motifFactsJson: Value(
          const MotifFact(
            motif: MotifType.book,
            playedSan: 'e4',
            openingName: 'Italian Game',
            ecoCode: 'C50',
          ).toJsonString(),
        ),
      ),
      MovesCompanion.insert(
        gameId: game.id,
        ply: 2,
        fenBefore: fen1,
        fenAfter: fen2,
        uciMove: 'e7e5',
        sanMove: 'e5',
        bestMoveUci: const Value('e7e5'),
        bestMoveSan: const Value('e5'),
        cpEvalBefore: const Value(30),
        cpEvalAfter: const Value(25),
        bestPvUci: const Value('e7e5 g1f3'),
        winPctDrop: 0.0,
        moveAccuracy: 99.0,
        classification: 'best',
      ),
      MovesCompanion.insert(
        gameId: game.id,
        ply: 3,
        fenBefore: fen2,
        fenAfter: fen3,
        uciMove: 'g1h3',
        sanMove: 'Nh3',
        bestMoveUci: const Value('g1f3'),
        bestMoveSan: const Value('Nf3'),
        cpEvalBefore: const Value(25),
        cpEvalAfter: const Value(-190),
        bestPvUci: const Value('g1f3 b8c6 f1c4'),
        winPctDrop: 21.0,
        moveAccuracy: 38.0,
        classification: 'blunder',
        motifFactsJson: Value(blunderFact),
      ),
    ],
  );

  final updatedGame = (await db.getGamesForUser('hikaru')).first;
  return (db, updatedGame);
}

final _testRealizer = TemplateRealizer(const {
  'book:book': ['{played} follows {opening}.'],
  'blunder:hangs_piece': [
    '{played} puts your {piece} awkwardly on {square}; {best} was best.',
  ],
  'default:default': ['{played} is played.'],
});

void main() {
  testWidgets(
      'ReviewScreen steps moves, flips board, toggles Best Line PV, and runs Retry Mistake',
      (tester) async {
    final (db, game) = await _seedAnalyzedGame();

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          templateRealizerProvider.overrideWith((ref) async => _testRealizer),
        ],
        child: MaterialApp(
          theme: ChessAnalyzerApp.buildDarkTheme(),
          home: ReviewScreen(game: game),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Header & starting position
    expect(find.byKey(const Key('review_header')), findsOneWidget);
    expect(find.textContaining('Italian Game'), findsOneWidget);
    expect(find.text('White Acc 85% · Black Acc 78%'), findsOneWidget);
    expect(find.text('Ply 0 / 3'), findsOneWidget);
    expect(find.text('Starting Position'), findsOneWidget);

    // Step Next -> Ply 1
    await tester.tap(find.byKey(const Key('nav_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Ply 1 / 3'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('coach_move_san'))).data,
      '1. e4',
    );
    expect(find.text('+0.3'), findsWidgets);

    // Step Last -> Ply 3 (user blunder)
    await tester.tap(find.byKey(const Key('nav_last_button')));
    await tester.pumpAndSettle();
    expect(find.text('Ply 3 / 3'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('coach_move_san'))).data,
      '2. Nh3',
    );
    expect(find.text('-1.9'), findsWidgets);
    expect(find.textContaining('awkwardly on h3'), findsOneWidget);

    // Flip board button toggles chessground orientation
    cg.Board boardBeforeFlip =
        tester.widget<cg.Board>(find.byKey(const Key('review_chessground_board')));
    expect(boardBeforeFlip.data.orientation, cg.Side.white);

    await tester.tap(find.byKey(const Key('flip_board_button')));
    await tester.pumpAndSettle();
    cg.Board boardAfterFlip =
        tester.widget<cg.Board>(find.byKey(const Key('review_chessground_board')));
    expect(boardAfterFlip.data.orientation, cg.Side.black);

    // Toggle Show Best Line PV preview and step along PV
    await tester.tap(find.byKey(const Key('toggle_best_line_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pv_stepper_bar')), findsOneWidget);
    expect(find.text('Best Line 1/3 · Nf3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pv_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Best Line 2/3 · Nc6'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pv_prev_button')));
    await tester.pumpAndSettle();
    expect(find.text('Best Line 1/3 · Nf3'), findsOneWidget);

    // Exit Line
    await tester.tap(find.byKey(const Key('toggle_best_line_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pv_stepper_bar')), findsNothing);

    // Enter Retry Mistake mode
    await tester.tap(find.byKey(const Key('retry_mistake_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('retry_feedback_banner')), findsOneWidget);

    // Board should be reset to fenBefore with no best-move arrow
    final retryBoard =
        tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    expect(retryBoard.interactive, isTrue);
    expect(retryBoard.bestMoveUci, isNull);

    // Play wrong move via onMovePlayed callback
    retryBoard.onMovePlayed!('a2a3');
    await tester.pumpAndSettle();
    expect(find.text('Not quite — try again!'), findsOneWidget);

    // Play correct best move (g1f3)
    final retryBoard2 =
        tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    retryBoard2.onMovePlayed!('g1f3');
    await tester.pumpAndSettle();
    expect(find.text('Correct! You found the best move.'), findsOneWidget);

    // Exit Retry and re-enter to verify Show Solution
    await tester.tap(find.byKey(const Key('retry_exit_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('retry_mistake_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('retry_show_solution_button')));
    await tester.pumpAndSettle();
    expect(find.text('Best move: Nf3'), findsOneWidget);

    // Step Prev and First
    await tester.tap(find.byKey(const Key('nav_prev_button')));
    await tester.pumpAndSettle();
    expect(find.text('Ply 2 / 3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav_first_button')));
    await tester.pumpAndSettle();
    expect(find.text('Ply 0 / 3'), findsOneWidget);

    // Tap EvalGraph jumps to a ply
    expect(find.byType(EvalGraph), findsOneWidget);
    final graphRect = tester.getRect(find.byType(LineChart));
    await tester.tapAt(Offset(graphRect.right - 8, graphRect.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('Ply 0 / 3'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
    await db.close();
  });

  testWidgets('ReviewScreen renders cleanly on mobile viewport without overflow',
      (tester) async {
    final (db, game) = await _seedAnalyzedGame();

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          templateRealizerProvider.overrideWith((ref) async => _testRealizer),
        ],
        child: MaterialApp(
          theme: ChessAnalyzerApp.buildDarkTheme(),
          home: ReviewScreen(game: game),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('review_header')), findsOneWidget);
    expect(find.byType(ReviewBoard), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
    await db.close();
  });

  testWidgets('HomeScreen opens ReviewScreen when tapping Review on analyzed game',
      (tester) async {
    final (db, game) = await _seedAnalyzedGame();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeUsernameProvider.overrideWith((ref) => 'hikaru'),
          templateRealizerProvider.overrideWith((ref) async => _testRealizer),
        ],
        child: const ChessAnalyzerApp(),
      ),
    );
    await tester.pumpAndSettle();

    final reviewBtn = find.byKey(Key('review_game_${game.id}'));
    expect(reviewBtn, findsOneWidget);

    await tester.tap(reviewBtn);
    await tester.pumpAndSettle();

    expect(find.byType(ReviewScreen), findsOneWidget);
    expect(find.text('Game Review'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
    await db.close();
  });
}
