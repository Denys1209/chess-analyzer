import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:chess_analyzer/domain/models/engine_eval.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/screens/learning_screen.dart';
import 'package:chess_analyzer/presentation/screens/review_screen.dart';
import 'package:chess_analyzer/presentation/widgets/review_board.dart';
import 'package:drift/backends.dart' show DelegatedDatabase;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const String _startFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const String _afterE4Fen =
    'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1';
const String _afterA3Fen =
    'rnbqkbnr/pppppppp/8/8/8/P7/1PPPPPPP/RNBQKBNR b KQkq - 0 1';
const String _afterA3E5Fen =
    'rnbqkbnr/pppp1ppp/8/4p3/8/P7/1PPPPPPP/RNBQKBNR w KQkq - 0 2';

class _MapEvalEngine implements ChessEngine {
  _MapEvalEngine(this.cpByFenPrefix);

  /// Maps a FEN substring (e.g. pawn placement) to White-perspective cp.
  final Map<String, int> cpByFenPrefix;
  int evalCalls = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    evalCalls++;
    var cp = -500;
    for (final entry in cpByFenPrefix.entries) {
      if (fen.contains(entry.key)) {
        cp = entry.value;
        break;
      }
    }
    return EngineEval(
      bestMoveUci: 'e7e5',
      primary: EngineLine(rank: 1, cpWhite: cp, pvUci: const ['e7e5']),
    );
  }

  @override
  void cancelCurrent() {}

  @override
  Future<void> dispose() async {}
}

TemplateRealizer _testRealizer() {
  return TemplateRealizer(const {
    'blunder:hangs_piece': [
      '{played} leaves your {piece} undefended; {best} was much stronger.',
    ],
    'miss:default': [
      'You missed {best} in a sharp moment.',
    ],
    'default:default': [
      '{played} was played; {best} was stronger.',
    ],
  });
}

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

  Widget buildLearningApp({
    String username = 'hikaru',
    ChessEngine? engine,
    bool isActiveTab = true,
  }) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        activeUsernameProvider.overrideWith((ref) => username),
        templateRealizerProvider.overrideWith((ref) async => _testRealizer()),
        if (engine != null) chessEngineProvider.overrideWithValue(engine),
      ],
      child: MaterialApp(
        theme: ChessAnalyzerApp.buildDarkTheme(),
        home: LearningScreen(isActiveTab: isActiveTab),
      ),
    );
  }

  group('LearningScreen', () {
    testWidgets('renders empty state when no analyzed games exist',
        (tester) async {
      await tester.pumpWidget(buildLearningApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      expect(find.text('Learning'), findsOneWidget);
      expect(find.byKey(const Key('learning_empty_state')), findsOneWidget);
      expect(find.text('No puzzles ready yet'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'Personal Mistake Puzzle handles persistent header, action dock, game blunder feedback, 2-step Hint, correct move + Coach explanation, Next Puzzle, and Show Solution',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/puz',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          openingName: const Value('Italian Game'),
          ecoCode: const Value('C50'),
          playedAt: 1732500000,
          pgn: '1. e4 e5 1-0',
        ),
      ]);
      final stored = (await db.getGamesForUser('hikaru')).single;

      final factJson = const MotifFact(
        motif: MotifType.hangsPiece,
        playedSan: 'a3',
        bestSan: 'e4',
        piece: 'N',
      ).toJsonString();

      await db.saveGameAnalysis(
        gameId: stored.id,
        whiteAccuracy: 78.0,
        blackAccuracy: 82.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: stored.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            winPctDrop: 25.0,
            moveAccuracy: 20.0,
            classification: 'blunder',
            motifFactsJson: Value(factJson),
          ),
          MovesCompanion.insert(
            gameId: stored.id,
            ply: 3,
            fenBefore: _startFen,
            fenAfter: _afterE4Fen,
            uciMove: 'h2h3',
            sanMove: 'h3',
            bestMoveUci: const Value('d2d4'),
            bestMoveSan: const Value('d4'),
            winPctDrop: 18.0,
            moveAccuracy: 35.0,
            classification: 'miss',
          ),
        ],
      );

      await tester.pumpWidget(buildLearningApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      // Zero-scroll cleanup: no redundant Personal Mistake Puzzles title or duplicate pills.
      expect(find.byKey(const Key('mistake_puzzle_section')), findsOneWidget);
      expect(find.text('Personal Mistake Puzzles'), findsNothing);
      expect(find.text('To Solve (2)'), findsOneWidget);
      expect(find.text('Solved (0)'), findsOneWidget);
      expect(find.text('Today: 0 / 5'), findsOneWidget);

      // Persistent 2-line header & symmetrical 4-column action dock.
      expect(find.byKey(const Key('puzzle_context_header')), findsOneWidget);
      expect(find.text('?? Blunder'), findsOneWidget);
      expect(find.text('Move 1 · White to move'), findsOneWidget);
      expect(find.text('vs Carlsen · Italian Game'), findsOneWidget);
      expect(find.text('Played: a3'), findsOneWidget);
      expect(find.byKey(const Key('puzzle_action_dock')), findsOneWidget);
      expect(find.text('Replay'), findsOneWidget);
      expect(find.text('Hint'), findsOneWidget);
      expect(find.text('Solution'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);

      // 1. Repeat game blunder -> specific blunder feedback; header stays visible.
      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('a2a3');
      await tester.pumpAndSettle();

      expect(
        find.text(
          "That's the blunder you played (a3) — try a different idea.",
        ),
        findsOneWidget,
      );
      expect(find.text('Move 1 · White to move'), findsOneWidget);
      expect(find.text('vs Carlsen · Italian Game'), findsOneWidget);
      expect(find.text('Played: a3'), findsOneWidget);
      expect(find.text('Solved (0)'), findsOneWidget);

      // 2a. Tap Hint (Step 1/2) -> conceptual clue from MotifFact without highlighting square.
      await tester.ensureVisible(find.byKey(const Key('puzzle_hint_button')));
      await tester.tap(find.byKey(const Key('puzzle_hint_button')));
      await tester.pumpAndSettle();

      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.hintSquare, isNull);
      expect(
        find.text('Hint 1/2: Protect your undefended piece.'),
        findsOneWidget,
      );

      // 2b. Tap Hint (Step 2/2) -> highlights origin square 'e2'.
      await tester.tap(find.byKey(const Key('puzzle_hint_button')));
      await tester.pumpAndSettle();

      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.hintSquare, 'e2');
      expect(
        find.text('Hint 2/2: Move the piece on E2.'),
        findsOneWidget,
      );

      // 3. Correct move -> green success banner, best-move arrow, Coach explanation, Solved (1), Today: 1 / 5.
      board.onMovePlayed?.call('e2e4');
      await tester.pumpAndSettle();

      expect(
        find.text('Correct! You found the best move (e4).'),
        findsOneWidget,
      );
      expect(find.text('Solved (1)'), findsOneWidget);
      expect(find.text('Today: 1 / 5'), findsOneWidget);
      expect(
        find.byKey(const Key('puzzle_coach_explanation')),
        findsOneWidget,
      );
      expect(find.textContaining('undefended'), findsOneWidget);

      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.bestMoveUci, 'e2e4');

      // 4. Advance to Next Puzzle -> solved puzzle 1 is removed from To Solve,
      //    so only the Miss puzzle remains, and Solved tab has 1!
      await tester.ensureVisible(find.byKey(const Key('puzzle_next_button')));
      await tester.tap(find.byKey(const Key('puzzle_next_button')));
      await tester.pumpAndSettle();

      expect(find.text('To Solve (1)'), findsOneWidget);
      expect(find.text('Solved (1)'), findsOneWidget);
      expect(find.text('✕ Miss'), findsOneWidget);

      // Puzzle 2 has no motif -> single tap on Hint goes straight to highlighting square 'd2'.
      await tester.tap(find.byKey(const Key('puzzle_hint_button')));
      await tester.pumpAndSettle();
      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.hintSquare, 'd2');
      expect(find.text('Hint: Move the piece on D2.'), findsOneWidget);

      // 5. Show Solution -> reveals best move arrow + explanation without incrementing solved count.
      await tester.ensureVisible(
        find.byKey(const Key('puzzle_show_solution_button')),
      );
      await tester.tap(find.byKey(const Key('puzzle_show_solution_button')));
      await tester.pumpAndSettle();

      expect(find.text('Solution: d4'), findsOneWidget);
      expect(find.text('Solved (1)'), findsOneWidget);
      expect(
        find.byKey(const Key('puzzle_coach_explanation')),
        findsOneWidget,
      );

      // 6. Switch to Solved tab -> shows the solved puzzle with Coach explanation & Practice Again.
      await tester.tap(find.byKey(const Key('learning_tab_solved')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('solved_puzzles_list')), findsOneWidget);
      expect(find.text('Played a3 → Best move: e4'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'scopes solved puzzle counts per active username without leaking across users',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/u1',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500000,
          pgn: '1. e4 e5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/u2',
          username: 'carlsen',
          userColor: 'white',
          whitePlayer: 'Carlsen',
          blackPlayer: 'Hikaru',
          whiteRating: 3260,
          blackRating: 3250,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732600000,
          pgn: '1. d4 d5 1-0',
        ),
      ]);

      final gHikaru = (await db.getGamesForUser('hikaru')).single;
      final gCarlsen = (await db.getGamesForUser('carlsen')).single;

      await db.saveGameAnalysis(
        gameId: gHikaru.id,
        whiteAccuracy: 75.0,
        blackAccuracy: 80.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: gHikaru.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterE4Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            winPctDrop: 25.0,
            moveAccuracy: 20.0,
            classification: 'blunder',
          ),
        ],
      );
      await db.saveGameAnalysis(
        gameId: gCarlsen.id,
        whiteAccuracy: 77.0,
        blackAccuracy: 81.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: gCarlsen.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterE4Fen,
            uciMove: 'h2h3',
            sanMove: 'h3',
            bestMoveUci: const Value('d2d4'),
            bestMoveSan: const Value('d4'),
            winPctDrop: 24.0,
            moveAccuracy: 22.0,
            classification: 'blunder',
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeUsernameProvider.overrideWith((ref) => 'hikaru'),
          templateRealizerProvider.overrideWith((ref) async => _testRealizer()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ChessAnalyzerApp.buildDarkTheme(),
            home: const LearningScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Solve hikaru's puzzle -> Solved (1)
      final board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('e2e4');
      await tester.pumpAndSettle();
      expect(find.text('Solved (1)'), findsOneWidget);

      // Switch active user to carlsen -> Solved (0) (no leak!)
      container.read(activeUsernameProvider.notifier).state = 'carlsen';
      await tester.pumpAndSettle();
      expect(find.text('Solved (0)'), findsOneWidget);
      expect(find.text('Correct! You found the best move (e4).'), findsNothing);

      // Switch back to hikaru -> hikaru's puzzle stays solved in SQLite and does NOT reappear in To Solve!
      container.read(activeUsernameProvider.notifier).state = 'hikaru';
      await tester.pumpAndSettle();
      expect(find.text('To Solve (0)'), findsOneWidget);
      expect(find.text('Solved (1)'), findsOneWidget);
      expect(find.byKey(const Key('puzzle_empty_state')), findsOneWidget);
      expect(find.textContaining('All puzzles solved!'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'auto-plays extended mistake replay (blunder + opponent punishment) and supports Replay button',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/replay',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500000,
          pgn: '1. a3 e5 1-0',
        ),
      ]);
      final stored = (await db.getGamesForUser('hikaru')).single;

      await db.saveGameAnalysis(
        gameId: stored.id,
        whiteAccuracy: 70.0,
        blackAccuracy: 85.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: stored.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            refutationPvUci: const Value('e7e5 g1f3'),
            cpEvalBefore: const Value(100),
            winPctDrop: 25.0,
            moveAccuracy: 20.0,
            classification: 'blunder',
          ),
        ],
      );

      await tester.pumpWidget(buildLearningApp(username: 'hikaru'));
      // Let DB stream emit + post-frame callback schedule the 180ms replay delay.
      await tester.pump(const Duration(milliseconds: 50));
      // Advance past the 180ms start delay into the 850ms blunder frame.
      await tester.pump(const Duration(milliseconds: 220));

      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _afterA3Fen);
      expect(board.lastMoveUci, 'a2a3');
      expect(board.annotationSquare, 'a3');
      expect(board.annotationSymbol, '??');
      expect(board.interactive, isFalse);
      expect(
        find.text('In the game, you played a3...'),
        findsOneWidget,
      );

      // Advance past 850ms into the 750ms opponent punishment frame.
      await tester.pump(const Duration(milliseconds: 860));
      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _afterA3E5Fen);
      expect(board.lastMoveUci, 'e7e5');
      expect(board.annotationSquare, isNull);
      expect(board.interactive, isFalse);
      expect(find.text('Opponent punishes with e5...'), findsOneWidget);

      // Advance past 750ms punishment duration -> rewinds to fenBefore.
      await tester.pump(const Duration(milliseconds: 800));
      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _startFen);
      expect(board.annotationSquare, isNull);
      expect(board.interactive, isTrue);

      // Tap Replay button -> replays again on demand and rewinds cleanly.
      await tester.ensureVisible(
        find.byKey(const Key('puzzle_replay_mistake_button')),
      );
      await tester.tap(find.byKey(const Key('puzzle_replay_mistake_button')));
      await tester.pump(const Duration(milliseconds: 220));

      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _afterA3Fen);
      expect(board.annotationSquare, 'a3');

      await tester.pump(const Duration(milliseconds: 1700));
      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _startFen);
      expect(board.interactive, isTrue);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'shows refutation SAN on wrong move, accepts alternative Excellent moves, and gives playable feedback',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // After h2h3, board has '7P' on rank 3 -> cp -200 (incorrect with refutation e5).
      // After c2c4, board has '2P5' on rank 4 -> cp 70 (~2.7% drop -> playableButWeaker).
      // After d2d4, board has '3P4' on rank 4 -> cp 95 (~0.4% drop -> alternateExcellent).
      final fakeEngine = _MapEvalEngine({
        '7P': -200,
        '2P5': 70,
        '3P4': 95,
      });

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/multi',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500000,
          pgn: '1. a3 e5 1-0',
        ),
      ]);
      final stored = (await db.getGamesForUser('hikaru')).single;

      await db.saveGameAnalysis(
        gameId: stored.id,
        whiteAccuracy: 72.0,
        blackAccuracy: 84.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: stored.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            cpEvalBefore: const Value(100),
            winPctDrop: 25.0,
            moveAccuracy: 20.0,
            classification: 'blunder',
          ),
        ],
      );

      await tester.pumpWidget(
        buildLearningApp(username: 'hikaru', engine: fakeEngine),
      );
      await tester.pumpAndSettle();

      // 1. Play h2h3 (wrong move) -> shows engine refutation SAN ("e5 punishes that").
      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('h2h3');
      await tester.pumpAndSettle();

      expect(
        find.text('Not quite — e5 punishes that. Try again!'),
        findsOneWidget,
      );
      expect(fakeEngine.evalCalls, 1);

      // 2. Play c2c4 (playable but slightly weaker) -> amber banner, still unsolved.
      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('c2c4');
      await tester.pumpAndSettle();

      expect(
        find.text('Playable, but there is an even stronger move — try again!'),
        findsOneWidget,
      );
      expect(find.text('Solved (0)'), findsOneWidget);
      expect(fakeEngine.evalCalls, 2);

      // 3. Play d2d4 (alternative Excellent move, < 2.5% Win% drop) -> accepted & persisted!
      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('d2d4');
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Great find! d4 is also an excellent move (Top engine choice: e4).',
        ),
        findsOneWidget,
      );
      expect(find.text('Solved (1)'), findsOneWidget);
      expect(fakeEngine.evalCalls, 3);

      // Verify persistence in SQLite solved_puzzles.
      final summary = await db.getInsightsSummary('hikaru');
      expect(summary.solvedPuzzles.length, 1);
      expect(summary.puzzles, isEmpty);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'post-solve PV controls step through Best Line and Why It Failed',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/pv',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500000,
          pgn: '1. a3 e5 1-0',
        ),
      ]);
      final stored = (await db.getGamesForUser('hikaru')).single;

      await db.saveGameAnalysis(
        gameId: stored.id,
        whiteAccuracy: 70.0,
        blackAccuracy: 85.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: stored.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            bestPvUci: const Value('e2e4 e7e5 g1f3'),
            refutationPvUci: const Value('e7e5 g1f3'),
            winPctDrop: 25.0,
            moveAccuracy: 20.0,
            classification: 'blunder',
          ),
        ],
      );

      await tester.pumpWidget(buildLearningApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      // Reveal solution to unlock post-solve PV controls.
      await tester.tap(find.byKey(const Key('puzzle_show_solution_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('puzzle_pv_controls')), findsOneWidget);
      expect(find.byKey(const Key('puzzle_pv_best_button')), findsOneWidget);
      expect(
        find.byKey(const Key('puzzle_pv_refutation_button')),
        findsOneWidget,
      );

      // Tap Best Line -> steps into e2e4 (Step 1/3 · e4).
      await tester.tap(find.byKey(const Key('puzzle_pv_best_button')));
      await tester.pumpAndSettle();
      expect(find.text('Step 1/3 · e4'), findsOneWidget);

      // Step forward -> e5 (Step 2/3 · e5).
      await tester.tap(find.byKey(const Key('puzzle_pv_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Step 2/3 · e5'), findsOneWidget);

      // Switch to Why It Failed -> jumps to punishment move e5 (Step 2/3 · e5).
      await tester.tap(find.byKey(const Key('puzzle_pv_refutation_button')));
      await tester.pumpAndSettle();
      expect(find.text('Step 2/3 · e5'), findsOneWidget);
      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _afterA3E5Fen);

      // Step back -> blunder move a3 (Step 1/3 · a3).
      await tester.tap(find.byKey(const Key('puzzle_pv_prev_button')));
      await tester.pumpAndSettle();
      expect(find.text('Step 1/3 · a3'), findsOneWidget);
      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _afterA3Fen);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'filter chips filter Blunders/Misses/Biggest Drops and Practice Again lands on exact puzzle',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/filters',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500000,
          pgn: '1. a3 e5 1-0',
        ),
      ]);
      final stored = (await db.getGamesForUser('hikaru')).single;

      await db.saveGameAnalysis(
        gameId: stored.id,
        whiteAccuracy: 70.0,
        blackAccuracy: 85.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: stored.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            winPctDrop: 20.0,
            moveAccuracy: 25.0,
            classification: 'blunder',
          ),
          MovesCompanion.insert(
            gameId: stored.id,
            ply: 3,
            fenBefore: _startFen,
            fenAfter: _afterE4Fen,
            uciMove: 'h2h3',
            sanMove: 'h3',
            bestMoveUci: const Value('d2d4'),
            bestMoveSan: const Value('d4'),
            winPctDrop: 42.0,
            moveAccuracy: 10.0,
            classification: 'miss',
          ),
        ],
      );

      await tester.pumpWidget(buildLearningApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      // Default 'All' starts on the first puzzle (Blunder, Played: a3).
      expect(find.byKey(const Key('puzzle_filter_strip')), findsOneWidget);
      expect(find.text('vs Carlsen'), findsOneWidget);
      expect(find.text('Played: a3'), findsOneWidget);

      // Tap 'Misses' -> shows the Miss puzzle (Played: h3).
      await tester.tap(find.byKey(const Key('puzzle_filter_misses')));
      await tester.pumpAndSettle();
      expect(find.text('✕ Miss'), findsOneWidget);
      expect(find.text('vs Carlsen'), findsOneWidget);
      expect(find.text('Played: h3'), findsOneWidget);

      // Tap 'Biggest Drops' -> highest winPctDrop (42.0 -> h3) comes first!
      await tester.tap(find.byKey(const Key('puzzle_filter_biggestDrops')));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 950));
      await tester.pumpAndSettle();
      expect(find.text('vs Carlsen'), findsOneWidget);
      expect(find.text('Played: h3'), findsOneWidget);

      // Solve the h3 puzzle (d2d4) -> moves to Solved tab.
      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('d2d4');
      await tester.pumpAndSettle();
      expect(find.text('Solved (1)'), findsOneWidget);

      // Go to Solved tab and tap Practice Again on the h3 puzzle.
      await tester.tap(find.byKey(const Key('learning_tab_solved')));
      await tester.pumpAndSettle();

      final solvedSummary = await db.getInsightsSummary('hikaru');
      final solvedMoveId = solvedSummary.solvedPuzzles.single.move.id;
      await tester.tap(find.byKey(Key('unsolve_puzzle_$solvedMoveId')));
      await tester.pumpAndSettle();

      // Must land directly on the exact h3 puzzle, NOT reset to puzzle 0 (a3)!
      expect(find.text('To Solve (2)'), findsOneWidget);
      expect(find.text('vs Carlsen'), findsOneWidget);
      expect(find.text('Played: h3'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'does not auto-play mistake replay while isActiveTab is false, and replays when tab becomes active',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/tab',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500000,
          pgn: '1. a3 e5 1-0',
        ),
      ]);
      final stored = (await db.getGamesForUser('hikaru')).single;

      await db.saveGameAnalysis(
        gameId: stored.id,
        whiteAccuracy: 70.0,
        blackAccuracy: 85.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: stored.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            winPctDrop: 25.0,
            moveAccuracy: 20.0,
            classification: 'blunder',
          ),
        ],
      );

      await tester.pumpWidget(
        buildLearningApp(username: 'hikaru', isActiveTab: false),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 250));

      // Still at startFen because tab is inactive.
      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _startFen);
      expect(board.annotationSquare, isNull);

      // Activate tab -> replay fires!
      await tester.pumpWidget(
        buildLearningApp(username: 'hikaru', isActiveTab: true),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 220));

      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.fen, _afterA3Fen);
      expect(board.annotationSquare, 'a3');

      await tester.pump(const Duration(milliseconds: 1000));
      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'wires motif/ECO drill chips, persistent solvedTodayCount, prevMoveUci, threatArrowUci, highlightSquares, Try Again, Open Game, and preserves hint/solution across tab switches',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/wired1',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          openingName: const Value('Italian Game'),
          ecoCode: const Value('C50'),
          playedAt: 1732500000,
          pgn: '1. e4 e5 2. a3 d5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/wired2',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Firouzja',
          whiteRating: 3250,
          blackRating: 3240,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          openingName: const Value('Sicilian Defense'),
          ecoCode: const Value('B90'),
          playedAt: 1732600000,
          pgn: '1. a3 e5 1-0',
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      final italian = games.firstWhere((g) => g.ecoCode == 'C50');
      final sicilian = games.firstWhere((g) => g.ecoCode == 'B90');

      final hangsFactJson = const MotifFact(
        motif: MotifType.hangsPiece,
        playedSan: 'a3',
        bestSan: 'e4',
        piece: 'N',
        square: 'a3',
        targetSquare: 'e4',
      ).toJsonString();

      await db.saveGameAnalysis(
        gameId: italian.id,
        whiteAccuracy: 74.0,
        blackAccuracy: 82.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: italian.id,
            ply: 2,
            fenBefore: _afterE4Fen,
            fenAfter: _startFen,
            uciMove: 'e7e5',
            sanMove: 'e5',
            winPctDrop: 0.0,
            moveAccuracy: 95.0,
            classification: 'best',
          ),
          MovesCompanion.insert(
            gameId: italian.id,
            ply: 3,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            refutationPvUci: const Value('e7e5 g1f3'),
            winPctDrop: 25.0,
            moveAccuracy: 20.0,
            classification: 'blunder',
            motifFactsJson: Value(hangsFactJson),
          ),
        ],
      );

      await db.saveGameAnalysis(
        gameId: sicilian.id,
        whiteAccuracy: 70.0,
        blackAccuracy: 85.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: sicilian.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'h2h3',
            sanMove: 'h3',
            bestMoveUci: const Value('d2d4'),
            bestMoveSan: const Value('d4'),
            winPctDrop: 22.0,
            moveAccuracy: 25.0,
            classification: 'miss',
            motifFactsJson: const Value('{"motif":"allows_fork"}'),
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeUsernameProvider.overrideWith((ref) => 'hikaru'),
          templateRealizerProvider.overrideWith((ref) async => _testRealizer()),
        ],
      );
      addTearDown(container.dispose);

      Widget buildControlled({required bool isActiveTab}) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ChessAnalyzerApp.buildDarkTheme(),
            home: LearningScreen(isActiveTab: isActiveTab),
          ),
        );
      }

      // 1. Pre-set motif filter -> shows dismissible drill chip and filters to hangs_piece puzzle (C50)!
      container.read(learningMotifFilterProvider.notifier).state = 'hangs_piece';
      await tester.pumpWidget(buildControlled(isActiveTab: true));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('learning_active_drill_chip')), findsOneWidget);
      expect(find.text('Pattern: Hanging Pieces (1)'), findsOneWidget);
      expect(find.text('vs Carlsen · Italian Game'), findsOneWidget);
      expect(find.text('Played: a3'), findsOneWidget);

      // Resting at fenBefore highlights prevMoveUci ('e7e5')!
      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.lastMoveUci, 'e7e5');

      // 2. Wrong move (game blunder a2a3) shows red threatArrowUci ('e7e5')!
      board.onMovePlayed?.call('a2a3');
      await tester.pumpAndSettle();
      board = tester.widget<ReviewBoard>(find.byKey(const Key('puzzle_board')));
      expect(board.threatArrowUci, 'e7e5');

      // 3. Tap Hint, then switch tab away and back -> Hint MUST NOT be wiped!
      await tester.tap(find.byKey(const Key('puzzle_hint_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Hint 1/2: Protect your undefended piece.'),
        findsOneWidget,
      );

      await tester.pumpWidget(buildControlled(isActiveTab: false));
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildControlled(isActiveTab: true));
      await tester.pumpAndSettle();

      expect(
        find.text('Hint 1/2: Protect your undefended piece.'),
        findsOneWidget,
      );

      // 4. Reveal Solution on last filtered puzzle -> shows highlightSquares, Try Again, and Open Game ->!
      await tester.tap(find.byKey(const Key('puzzle_show_solution_button')));
      await tester.pumpAndSettle();

      board = tester.widget<ReviewBoard>(find.byKey(const Key('puzzle_board')));
      expect(board.highlightSquares, containsAll(['a3', 'e4']));
      expect(find.byKey(const Key('puzzle_try_again_button')), findsOneWidget);
      expect(find.byKey(const Key('puzzle_open_game_button')), findsOneWidget);

      // Stepping into Why It Failed PV shows red threatArrowUci ('e7e5')!
      await tester.tap(find.byKey(const Key('puzzle_pv_refutation_button')));
      await tester.pumpAndSettle();
      board = tester.widget<ReviewBoard>(find.byKey(const Key('puzzle_board')));
      expect(board.threatArrowUci, 'e7e5');

      // Tap Open Game -> pushes ReviewScreen at ply 3!
      await tester.tap(find.byKey(const Key('puzzle_open_game_button')));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(ReviewScreen))).pop();
      await tester.pumpAndSettle();

      // Tap Try Again -> resets revealed last puzzle back to interactive waiting state!
      await tester.tap(find.byKey(const Key('puzzle_try_again_button')));
      await tester.pumpAndSettle();
      board = tester.widget<ReviewBoard>(find.byKey(const Key('puzzle_board')));
      expect(board.interactive, isTrue);

      // Solve it cleanly -> persists in DB so Today: 1 / 5 survives full widget rebuild!
      board.onMovePlayed?.call('e2e4');
      await tester.pumpAndSettle();
      expect(find.text('Today: 1 / 5'), findsOneWidget);

      // Dismiss motif chip & test ECO filter chip ('B90').
      await tester.tap(find.byKey(const Key('learning_active_drill_chip')));
      await tester.pumpAndSettle();
      expect(container.read(learningMotifFilterProvider), isNull);

      container.read(learningEcoFilterProvider.notifier).state = 'B90';
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('learning_active_drill_chip')), findsOneWidget);
      expect(find.text('Opening: B90 (1)'), findsOneWidget);
      expect(find.text('vs Firouzja · Sicilian Defense'), findsOneWidget);
      expect(find.text('Played: h3'), findsOneWidget);

      // Rebuild fresh LearningScreen (simulating app restart) -> Today: 1 / 5 persists from SQLite!
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            activeUsernameProvider.overrideWith((ref) => 'hikaru'),
            templateRealizerProvider.overrideWith((ref) async => _testRealizer()),
          ],
          child: MaterialApp(
            theme: ChessAnalyzerApp.buildDarkTheme(),
            home: const LearningScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Today: 1 / 5'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });
  });
}
