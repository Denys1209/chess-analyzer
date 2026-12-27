import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/screens/learning_screen.dart';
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

  Widget buildLearningApp({String username = 'hikaru'}) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        activeUsernameProvider.overrideWith((ref) => username),
        templateRealizerProvider.overrideWith((ref) async => _testRealizer()),
      ],
      child: MaterialApp(
        theme: ChessAnalyzerApp.buildDarkTheme(),
        home: const LearningScreen(),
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
        'Personal Mistake Puzzle handles wrong move, Hint, correct move + Coach explanation, Next Puzzle, and Show Solution',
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
            fenAfter: _afterE4Fen,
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

      expect(find.byKey(const Key('mistake_puzzle_section')), findsOneWidget);
      expect(find.text('Puzzle 1 / 2'), findsOneWidget);
      expect(find.text('Solved: 0'), findsOneWidget);
      expect(find.text('?? Blunder'), findsOneWidget);

      // 1. Wrong move -> red feedback.
      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('a2a3');
      await tester.pumpAndSettle();

      expect(find.text('Not quite — try again!'), findsOneWidget);
      expect(find.text('Solved: 0'), findsOneWidget);

      // 2. Tap Hint -> highlights origin square 'e2' and updates banner text from red error to hint.
      await tester.ensureVisible(find.byKey(const Key('puzzle_hint_button')));
      await tester.tap(find.byKey(const Key('puzzle_hint_button')));
      await tester.pumpAndSettle();

      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.hintSquare, 'e2');
      expect(find.text('Hint: Move the piece on E2.'), findsOneWidget);
      expect(find.text('Not quite — try again!'), findsNothing);

      // 3. Correct move -> green success banner, best-move arrow, Coach explanation, Solved: 1.
      board.onMovePlayed?.call('e2e4');
      await tester.pumpAndSettle();

      expect(
        find.text('Correct! You found the best move (e4).'),
        findsOneWidget,
      );
      expect(find.text('Solved: 1'), findsOneWidget);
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
      //    so only Puzzle 1 / 1 (the former Miss) remains, and Solved tab has 1!
      await tester.ensureVisible(find.byKey(const Key('puzzle_next_button')));
      await tester.tap(find.byKey(const Key('puzzle_next_button')));
      await tester.pumpAndSettle();

      expect(find.text('To Solve (1)'), findsOneWidget);
      expect(find.text('Solved (1)'), findsOneWidget);
      expect(find.text('Puzzle 1 / 1'), findsOneWidget);
      expect(find.text('✕ Miss'), findsOneWidget);

      // 5. Show Solution -> reveals best move arrow + explanation without incrementing solved count.
      await tester.ensureVisible(
        find.byKey(const Key('puzzle_show_solution_button')),
      );
      await tester.tap(find.byKey(const Key('puzzle_show_solution_button')));
      await tester.pumpAndSettle();

      expect(find.text('Solution: d4'), findsOneWidget);
      expect(find.text('Solved: 1'), findsOneWidget);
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

      // Solve hikaru's puzzle -> Solved: 1
      final board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('e2e4');
      await tester.pumpAndSettle();
      expect(find.text('Solved: 1'), findsOneWidget);

      // Switch active user to carlsen -> Solved: 0 (no leak!)
      container.read(activeUsernameProvider.notifier).state = 'carlsen';
      await tester.pumpAndSettle();
      expect(find.text('Solved: 0'), findsOneWidget);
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
  });
}
