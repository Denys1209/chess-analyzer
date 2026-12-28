import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:chess_analyzer/domain/models/engine_eval.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/screens/review_screen.dart';
import 'package:chess_analyzer/presentation/widgets/eval_bar.dart';
import 'package:chess_analyzer/presentation/widgets/eval_graph.dart';
import 'package:chess_analyzer/presentation/widgets/review_board.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:drift/backends.dart' show DelegatedDatabase;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeChessEngine implements ChessEngine {
  _FakeChessEngine({
    this.cpWhite = -250,
    this.bestMoveUci = 'b8c6',
  });

  int cpWhite;
  String bestMoveUci;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    return EngineEval(
      bestMoveUci: bestMoveUci,
      primary: EngineLine(
        rank: 1,
        cpWhite: cpWhite,
        pvUci: bestMoveUci.isNotEmpty ? [bestMoveUci] : const [],
      ),
    );
  }

  @override
  void cancelCurrent() {}

  @override
  Future<void> dispose() async {}
}

Future<Game> _seedAnalyzedGame(AppDatabase db) async {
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
      pgn: '1. e4 e5 2. Nh3 1-0',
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
  const fen4 =
      'rnbqkbnr/ppp2ppp/3p4/4p3/4P3/7N/PPPP1PPP/RNBQKB1R w KQkq - 0 3';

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
        refutationPvUci: const Value('d7d5 e4d5 d8d5'),
        winPctDrop: 21.0,
        moveAccuracy: 38.0,
        classification: 'blunder',
        motifFactsJson: Value(blunderFact),
      ),
      MovesCompanion.insert(
        gameId: game.id,
        ply: 4,
        fenBefore: fen3,
        fenAfter: fen4,
        uciMove: 'd7d6',
        sanMove: 'd6',
        bestMoveUci: const Value('b8c6'),
        bestMoveSan: const Value('Nc6'),
        cpEvalBefore: const Value(-190),
        cpEvalAfter: const Value(-160),
        bestPvUci: const Value('b8c6 f1c4'),
        winPctDrop: 1.5,
        moveAccuracy: 92.0,
        classification: 'good',
      ),
    ],
  );

  final updatedGame = (await db.getGamesForUser('hikaru')).first;
  return updatedGame;
}

final _testRealizer = TemplateRealizer(const {
  'book:book': ['{played} follows {opening}.'],
  'blunder:hangs_piece': [
    '{played} puts your {piece} awkwardly on {square}; {best} was best.',
  ],
  'default:default': ['{played} is played.'],
});

void main() {
  late AppDatabase db;
  var dbClosed = false;

  setUp(() {
    dbClosed = false;
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      if (!dbClosed) {
        await (db.executor as DelegatedDatabase).delegate.close();
      }
    });
  });

  Future<void> disposeAndCloseDb(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
    await db.close();
    dbClosed = true;
  }

  testWidgets(
      'ReviewScreen steps moves, suppresses phantom arrows & good badges, syncs EvalBar in Retry/PV, and runs Retry Mistake',
      (tester) async {
    final game = await _seedAnalyzedGame(db);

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
          chessEngineProvider.overrideWithValue(_FakeChessEngine()),
          templateRealizerProvider.overrideWith((ref) async => _testRealizer),
        ],
        child: MaterialApp(
          theme: ChessAnalyzerApp.buildDarkTheme(),
          home: ReviewScreen(game: game),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Compact header & starting position
    expect(find.byKey(const Key('review_header')), findsOneWidget);
    expect(find.textContaining('Italian Game'), findsOneWidget);
    expect(find.text('84.5%'), findsOneWidget);
    expect(find.text('78.2%'), findsOneWidget);
    expect(find.text('Move 0 / 2'), findsOneWidget);
    expect(find.text('Starting Position'), findsOneWidget);

    // Step Next -> Ply 1 (Book move: no phantom best-move arrow, typographic 'B' badge)
    await tester.tap(find.byKey(const Key('nav_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 1 / 2'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('coach_move_san'))).data,
      '1. e4',
    );
    expect(find.text('+0.3'), findsWidgets);
    var reviewBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    expect(reviewBoard.bestMoveUci, isNull);
    expect(reviewBoard.annotationSymbol, 'B');

    // Step Next -> Ply 2 (Best move: no phantom best-move arrow)
    await tester.tap(find.byKey(const Key('nav_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 1... / 2'), findsOneWidget);
    reviewBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    expect(reviewBoard.bestMoveUci, isNull);

    // Step Next -> Ply 3 (user blunder: shows best move arrow & '??' badge)
    await tester.tap(find.byKey(const Key('nav_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 / 2'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('coach_move_san'))).data,
      '2. Nh3',
    );
    expect(find.text('-1.9'), findsWidgets);
    expect(find.textContaining('awkwardly on h3'), findsOneWidget);
    reviewBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    expect(reviewBoard.bestMoveUci, 'g1f3');
    expect(reviewBoard.annotationSymbol, '??');

    // Native board has autoQueenPromotion: false
    final cgBoard = tester.widget<cg.Board>(
      find.byKey(const Key('review_chessground_board')),
    );
    expect(cgBoard.settings.autoQueenPromotion, isFalse);

    // Flip board button toggles chessground orientation
    expect(cgBoard.data.orientation, cg.Side.white);
    await tester.tap(find.byKey(const Key('flip_board_button')));
    await tester.pumpAndSettle();
    final boardAfterFlip = tester.widget<cg.Board>(
      find.byKey(const Key('review_chessground_board')),
    );
    expect(boardAfterFlip.data.orientation, cg.Side.black);

    // Toggle Show Best Line PV preview: EvalBar syncs to cpEvalBefore (+0.3), last PV step suppresses phantom arrow
    await tester.tap(find.byKey(const Key('toggle_best_line_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pv_stepper_bar')), findsOneWidget);
    expect(find.text('Best Line 1/3 · Nf3'), findsOneWidget);
    final evalBarInPv = tester.widget<EvalBar>(find.byType(EvalBar));
    expect(evalBarInPv.cpWhite, 25);
    expect(
      tester.widget<Text>(find.byKey(const Key('coach_eval_chip'))).data,
      '+0.3',
    );

    // Step to step 2/3 -> arrow points to step 3 (f1c4)
    await tester.tap(find.byKey(const Key('pv_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Best Line 2/3 · Nc6'), findsOneWidget);
    expect(
      tester.widget<ReviewBoard>(find.byType(ReviewBoard)).bestMoveUci,
      'f1c4',
    );

    // Step to last step 3/3 -> arrow is suppressed (no phantom arrow!)
    await tester.tap(find.byKey(const Key('pv_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Best Line 3/3 · Bc4'), findsOneWidget);
    expect(
      tester.widget<ReviewBoard>(find.byType(ReviewBoard)).bestMoveUci,
      isNull,
    );

    // Step Prev and Exit Line
    await tester.tap(find.byKey(const Key('pv_prev_button')));
    await tester.pumpAndSettle();
    expect(find.text('Best Line 2/3 · Nc6'), findsOneWidget);
    await tester.tap(find.byKey(const Key('toggle_best_line_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pv_stepper_bar')), findsNothing);

    // Enter Retry Mistake mode -> EvalBar & CoachCard eval chip sync to cpEvalBefore (25 -> +0.3)
    await tester.tap(find.byKey(const Key('retry_mistake_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('retry_feedback_banner')), findsOneWidget);
    expect(tester.widget<EvalBar>(find.byType(EvalBar)).cpWhite, 25);
    expect(
      tester.widget<Text>(find.byKey(const Key('coach_eval_chip'))).data,
      '+0.3',
    );

    // Board should be reset to fenBefore with no best-move arrow
    final retryBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    expect(retryBoard.interactive, isTrue);
    expect(retryBoard.bestMoveUci, isNull);

    // Play wrong move via onMovePlayed callback
    retryBoard.onMovePlayed!('a2a3');
    await tester.pumpAndSettle();
    expect(find.text('Not quite — try again!'), findsOneWidget);

    // Play correct best move (g1f3)
    final retryBoard2 = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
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

    // Long-press Next -> Last move Ply 4 (Good move suppresses board annotation badge clutter)
    await tester.longPress(find.byKey(const Key('nav_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 2... / 2'), findsOneWidget);
    final goodMoveBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    expect(goodMoveBoard.annotationSymbol, isNull);

    // Step Prev and long-press Prev -> First move Ply 0
    await tester.tap(find.byKey(const Key('nav_prev_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 / 2'), findsOneWidget);

    await tester.longPress(find.byKey(const Key('nav_prev_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 0 / 2'), findsOneWidget);

    // Tap EvalGraph jumps to a ply
    expect(find.byType(EvalGraph), findsOneWidget);
    final graphRect = tester.getRect(find.byType(LineChart));
    await tester.tapAt(Offset(graphRect.right - 8, graphRect.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('Move 0 / 2'), findsNothing);

    await disposeAndCloseDb(tester);
  });

  testWidgets(
      'ReviewScreen enforces exact 5-char UCI for underpromotions and highlights king in check',
      (tester) async {
    await db.insertGamesIgnoreDuplicates([
      GamesCompanion.insert(
        chesscomUrl: 'https://www.chess.com/game/live/4099',
        username: 'hikaru',
        userColor: 'white',
        whitePlayer: 'Hikaru',
        blackPlayer: 'OpponentGM',
        whiteRating: 3250,
        blackRating: 3190,
        result: '1-0',
        timeControl: '180',
        timeClass: 'blitz',
        playedAt: 1732500000,
        pgn: '1. e8=Q 1-0',
        analysisStatus: const Value('done'),
        whiteAccuracy: const Value(75.0),
        blackAccuracy: const Value(70.0),
      ),
    ]);
    final game = (await db.getGamesForUser('hikaru')).first;

    // Position where e7->e8=Q gives check on g8, while e7->e8=N is the winning underpromotion.
    const fenBefore = '6k1/4P3/6K1/8/8/8/8/8 w - - 0 1';
    const fenCheck = '4Q1k1/8/6K1/8/8/8/8/8 b - - 0 1';

    await db.saveGameAnalysis(
      gameId: game.id,
      whiteAccuracy: 75.0,
      blackAccuracy: 70.0,
      moveEntries: [
        MovesCompanion.insert(
          gameId: game.id,
          ply: 1,
          fenBefore: fenBefore,
          fenAfter: fenCheck,
          uciMove: 'e7e8q',
          sanMove: 'e8=Q',
          bestMoveUci: const Value('e7e8n'),
          bestMoveSan: const Value('e8=N+'),
          cpEvalBefore: const Value(500),
          cpEvalAfter: const Value(0),
          winPctDrop: 40.0,
          moveAccuracy: 15.0,
          classification: 'blunder',
        ),
      ],
    );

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

    await tester.tap(find.byKey(const Key('nav_next_button')));
    await tester.pumpAndSettle();

    // Verify king-in-check highlight on native board
    final boardInCheck = tester.widget<cg.Board>(
      find.byKey(const Key('review_chessground_board')),
    );
    expect(boardInCheck.data.isCheck, isTrue);

    // Enter Retry Mistake and test exact underpromotion matching
    await tester.tap(find.byKey(const Key('retry_mistake_button')));
    await tester.pumpAndSettle();

    var retryBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    // Queen promotion must NOT match expected knight underpromotion 'e7e8n'
    retryBoard.onMovePlayed!('e7e8q');
    await tester.pumpAndSettle();
    expect(find.text('Not quite — try again!'), findsOneWidget);

    // Bare 4-char move must NOT match 5-char promotion
    retryBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    retryBoard.onMovePlayed!('e7e8');
    await tester.pumpAndSettle();
    expect(find.text('Not quite — try again!'), findsOneWidget);

    // Exact knight underpromotion 'e7e8n' succeeds
    retryBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    retryBoard.onMovePlayed!('e7e8n');
    await tester.pumpAndSettle();
    expect(find.text('Correct! You found the best move.'), findsOneWidget);

    await disposeAndCloseDb(tester);
  });

  testWidgets(
      'ReviewScreen pins nav bar on portrait mobile and renders cleanly in landscape without overflow',
      (tester) async {
    final game = await _seedAnalyzedGame(db);

    // Portrait mobile (390x844)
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
    // Nav bar is pinned in Scaffold.bottomNavigationBar on portrait mobile
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.bottomNavigationBar, isNotNull);
    final navFinder = find.byKey(const Key('review_nav_controls'));
    expect(navFinder, findsOneWidget);
    // Regression guard: bottomNavigationBar must stay compact and never expand over the board!
    expect(tester.getSize(navFinder).height, lessThan(80));

    // Landscape phone (844x390) - wide breakpoint, short height -> must not overflow!
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ReviewBoard), findsOneWidget);

    await disposeAndCloseDb(tester);
  });

  testWidgets('ReviewScreen starts with Black at bottom when userColor is black',
      (tester) async {
    final baseGame = await _seedAnalyzedGame(db);

    final blackGame = baseGame.copyWith(userColor: 'black');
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
          home: ReviewScreen(game: blackGame),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cgBoard = tester.widget<cg.Board>(
      find.byKey(const Key('review_chessground_board')),
    );
    expect(cgBoard.data.orientation, cg.Side.black);
    expect(tester.widget<EvalBar>(find.byType(EvalBar)).whiteAtBottom, isFalse);

    await disposeAndCloseDb(tester);
  });

  testWidgets('ReviewScreen shows empty state when game has no analyzed moves',
      (tester) async {
    await db.insertGamesIgnoreDuplicates([
      GamesCompanion.insert(
        chesscomUrl: 'https://www.chess.com/game/live/empty-moves',
        username: 'hikaru',
        userColor: 'white',
        whitePlayer: 'Hikaru',
        blackPlayer: 'OpponentGM',
        whiteRating: 3250,
        blackRating: 3190,
        result: '1/2-1/2',
        timeControl: '180',
        timeClass: 'blitz',
        playedAt: 1732500000,
        pgn: '',
        analysisStatus: const Value('done'),
      ),
    ]);
    final game = (await db.getGamesForUser('hikaru')).single;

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

    expect(
      find.text('No analyzed moves found for this game.'),
      findsOneWidget,
    );
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.bottomNavigationBar, isNull);

    await disposeAndCloseDb(tester);
  });

  testWidgets('HomeScreen opens ReviewScreen when tapping Review on analyzed game',
      (tester) async {
    final game = await _seedAnalyzedGame(db);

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

    await disposeAndCloseDb(tester);
  });

  testWidgets(
      'ReviewScreen supports initialPly, Why It Fails refutation stepper, Key Moments jump, Quiz mode, Explore mode, and OverviewSheet jump',
      (tester) async {
    final game = await _seedAnalyzedGame(db);
    final fakeEngine = _FakeChessEngine(cpWhite: -120, bestMoveUci: 'f1c4');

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
          chessEngineProvider.overrideWithValue(fakeEngine),
          templateRealizerProvider.overrideWith((ref) async => _testRealizer),
        ],
        child: MaterialApp(
          theme: ChessAnalyzerApp.buildDarkTheme(),
          home: ReviewScreen(game: game, initialPly: 3),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Opens directly at initialPly 3 (Move 2 / 2, blunder 2. Nh3) + 44dp mode strip & motif highlights
    expect(find.byKey(const Key('review_mode_strip')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('review_quiz_toggle'))).height,
      greaterThanOrEqualTo(44),
    );
    expect(find.text('Move 2 / 2'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('coach_move_san'))).data,
      '2. Nh3',
    );
    expect(
      tester.widget<ReviewBoard>(find.byType(ReviewBoard)).highlightSquares,
      contains('h3'),
    );

    // 2. Why It Fails refutation stepper renders red threatArrowUci (never blue bestMoveUci)
    await tester.tap(find.byKey(const Key('toggle_refutation_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('refutation_stepper_bar')), findsOneWidget);
    expect(find.text('Why It Fails 1/3 · d5'), findsOneWidget);
    final refBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    expect(refBoard.threatArrowUci, 'e4d5');
    expect(refBoard.bestMoveUci, isNull);
    await tester.tap(find.byKey(const Key('refutation_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Why It Fails 2/3 · exd5'), findsOneWidget);
    expect(
      tester.widget<ReviewBoard>(find.byType(ReviewBoard)).threatArrowUci,
      'd8d5',
    );
    await tester.tap(find.byKey(const Key('toggle_refutation_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('refutation_stepper_bar')), findsNothing);

    // 3. Key Moments quick-jump (long-press Prev -> ply 0, then Next Key Moment -> ply 3)
    await tester.longPress(find.byKey(const Key('nav_prev_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 0 / 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav_next_mistake_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 / 2'), findsOneWidget);

    // 4. Quiz mode masks EvalBar, EvalGraph, accuracy badges, move-strip badges, and arrows
    await tester.tap(find.byKey(const Key('review_quiz_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach_quiz_prompt')), findsOneWidget);
    expect(find.byKey(const Key('coach_explanation_text')), findsNothing);
    expect(find.byKey(const Key('eval_bar_quiz_masked')), findsOneWidget);
    expect(find.byType(EvalBar), findsNothing);
    expect(
      tester.widget<EvalGraph>(find.byType(EvalGraph)).isQuizMasked,
      isTrue,
    );
    expect(find.text('84.5%'), findsNothing);
    expect(
      tester.widget<ReviewBoard>(find.byType(ReviewBoard)).bestMoveUci,
      isNull,
    );
    // Reveal analysis restores explanation, EvalBar, accuracy, & best-move arrow
    await tester.tap(find.byKey(const Key('quiz_reveal_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach_explanation_text')), findsOneWidget);
    expect(find.byType(EvalBar), findsOneWidget);
    expect(find.text('84.5%'), findsOneWidget);
    expect(
      tester.widget<ReviewBoard>(find.byType(ReviewBoard)).bestMoveUci,
      'g1f3',
    );

    // 5. Explore mode swaps cleanly into CoachCard, supports 1-ply Undo and Reset
    await tester.tap(find.byKey(const Key('review_explore_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore_mode_banner')), findsOneWidget);
    expect(find.byKey(const Key('coach_explanation_text')), findsNothing);
    final exploreBoard = tester.widget<ReviewBoard>(find.byType(ReviewBoard));
    expect(exploreBoard.interactive, isTrue);
    exploreBoard.onMovePlayed!('b8c6');
    await tester.pumpAndSettle();
    expect(find.textContaining('Played Nc6'), findsOneWidget);
    expect(find.textContaining('Best reply: Bc4'), findsOneWidget);
    // Play a second move then Undo 1 ply -> still at Nc6
    tester.widget<ReviewBoard>(find.byType(ReviewBoard)).onMovePlayed!('f1c4');
    await tester.pumpAndSettle();
    expect(find.textContaining('Played Nc6 Bc4'), findsOneWidget);
    await tester.tap(find.byKey(const Key('explore_undo_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Played Nc6'), findsOneWidget);
    expect(find.textContaining('Bc4'), findsOneWidget); // restored Best reply: Bc4
    await tester.tap(find.byKey(const Key('explore_reset_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Play any legal move'), findsOneWidget);

    // 6. OverviewSheet jump callback jumps directly to target ply
    await tester.tap(find.byKey(const Key('review_overview_button')));
    await tester.pumpAndSettle();
    expect(find.text('Key Moments (1)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('review_key_moments_button')));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 / 2'), findsOneWidget);

    await disposeAndCloseDb(tester);
  });
}
