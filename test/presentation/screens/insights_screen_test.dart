import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/screens/insights_screen.dart';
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

  Widget buildInsightsApp({String username = 'hikaru'}) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        activeUsernameProvider.overrideWith((ref) => username),
        templateRealizerProvider.overrideWith((ref) async => _testRealizer()),
      ],
      child: MaterialApp(
        theme: ChessAnalyzerApp.buildDarkTheme(),
        home: const InsightsScreen(),
      ),
    );
  }

  group('InsightsScreen', () {
    testWidgets('renders empty state when no analyzed games exist',
        (tester) async {
      await tester.pumpWidget(buildInsightsApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('insights_empty_state')), findsOneWidget);
      expect(find.text('No Analyzed Games Yet'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'renders KPIs, charts, openings, and updates dynamically on new analysis',
        (tester) async {
      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/1',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          openingName: const Value('Sicilian Defense'),
          ecoCode: const Value('B90'),
          playedAt: 1732500000,
          pgn: '1. e4 c5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/2',
          username: 'hikaru',
          userColor: 'black',
          whitePlayer: 'Firouzja',
          blackPlayer: 'Hikaru',
          whiteRating: 3200,
          blackRating: 3250,
          result: '0-1',
          timeControl: '180',
          timeClass: 'blitz',
          openingName: const Value('French Defense'),
          ecoCode: const Value('C00'),
          playedAt: 1732600000,
          pgn: '1. e4 e6 0-1',
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      final g1 = games.firstWhere((g) => g.ecoCode == 'B90');
      final g2 = games.firstWhere((g) => g.ecoCode == 'C00');

      await db.saveGameAnalysis(
        gameId: g1.id,
        whiteAccuracy: 88.0,
        blackAccuracy: 81.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: g1.id,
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

      await tester.pumpWidget(buildInsightsApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('kpi_analyzed_games')), findsOneWidget);
      expect(find.byKey(const Key('accuracy_trend_chart')), findsOneWidget);
      expect(find.byKey(const Key('phase_breakdown_chart')), findsOneWidget);
      expect(find.byKey(const Key('opening_breakdown_card')), findsOneWidget);
      expect(find.text('88.0%'), findsOneWidget);
      expect(find.text('Sicilian Defense'), findsOneWidget);
      expect(find.text('B90'), findsOneWidget);

      // Save analysis for the 2nd game and verify reactive UI update.
      await db.saveGameAnalysis(
        gameId: g2.id,
        whiteAccuracy: 70.0,
        blackAccuracy: 92.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: g2.id,
            ply: 2,
            fenBefore: _afterE4Fen,
            fenAfter: _afterE4Fen,
            uciMove: 'a7a6',
            sanMove: 'a6',
            bestMoveUci: const Value('e7e5'),
            bestMoveSan: const Value('e5'),
            winPctDrop: 22.0,
            moveAccuracy: 30.0,
            classification: 'miss',
          ),
        ],
      );
      await tester.pumpAndSettle();

      // Avg accuracy of 88.0 and 92.0 -> 90.0%.
      expect(find.text('90.0%'), findsOneWidget);
      expect(find.text('French Defense'), findsOneWidget);
      expect(find.text('C00'), findsOneWidget);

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

      await tester.pumpWidget(buildInsightsApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('mistake_puzzle_section')),
        300,
      );
      await tester.pumpAndSettle();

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

      // 4. Advance to Next Puzzle -> Puzzle 2 / 2.
      await tester.ensureVisible(find.byKey(const Key('puzzle_next_button')));
      await tester.tap(find.byKey(const Key('puzzle_next_button')));
      await tester.pumpAndSettle();

      expect(find.text('Puzzle 2 / 2'), findsOneWidget);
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
            home: const InsightsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('mistake_puzzle_section')),
        300,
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

      // Switch back to hikaru -> hikaru's Solved: 1 is preserved
      container.read(activeUsernameProvider.notifier).state = 'hikaru';
      await tester.pumpAndSettle();
      expect(find.text('Solved: 1'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'renders cleanly on 360dp narrow mobile viewport with long opening names and no overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/360dp',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3250,
          blackRating: 3260,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          openingName: const Value(
            'Sicilian Defense: Najdorf Variation, English Attack',
          ),
          ecoCode: const Value('B90'),
          playedAt: 1732500000,
          pgn: '1. e4 c5 1-0',
        ),
      ]);
      final g = (await db.getGamesForUser('hikaru')).single;
      await db.saveGameAnalysis(
        gameId: g.id,
        whiteAccuracy: 85.0,
        blackAccuracy: 80.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: g.id,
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

      await tester.pumpWidget(buildInsightsApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('opening_breakdown_card')),
        300,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('opening_breakdown_card')), findsOneWidget);
      expect(
        find.text('Sicilian Defense: Najdorf Variation, English Attack'),
        findsOneWidget,
      );

      await disposeAndCloseDb(tester);
    });

    testWidgets('navigates between Games and Insights tabs in ChessAnalyzerApp',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            templateRealizerProvider.overrideWith(
              (ref) async => _testRealizer(),
            ),
          ],
          child: const ChessAnalyzerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Starts on Games tab.
      expect(find.byKey(const Key('main_navigation_bar')), findsOneWidget);
      expect(find.text('Offline-First Chess Review'), findsOneWidget);

      // Switch to Insights tab.
      await tester.tap(find.byKey(const Key('nav_insights')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('insights_empty_state')), findsOneWidget);
      expect(find.text('Sync & Analyze to Unlock Insights'), findsOneWidget);

      // Switch back to Games tab.
      await tester.tap(find.byKey(const Key('nav_games')));
      await tester.pumpAndSettle();

      expect(find.text('Offline-First Chess Review'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });
  });
}
