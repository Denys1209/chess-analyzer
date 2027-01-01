import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/models/insights_models.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/domain/models/puzzle_filter.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/screens/learning_screen.dart';
import 'package:chess_analyzer/presentation/widgets/puzzle_filter_sheet.dart';
import 'package:chess_analyzer/presentation/widgets/review_board.dart';
import 'package:drift/backends.dart' show DelegatedDatabase;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const String _startFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const String _afterA3Fen =
    'rnbqkbnr/pppppppp/8/8/8/P7/1PPPPPPP/RNBQKBNR b KQkq - 0 1';

MistakePuzzle _makePuzzle({
  required int id,
  int ply = 15,
  String userColor = 'white',
  String classification = 'blunder',
  double winPctDrop = 20.0,
  String? motifJson,
  String? openingName = 'Italian Game',
  String? ecoCode = 'C50',
}) {
  return MistakePuzzle(
    move: Move(
      id: id,
      gameId: 1,
      ply: ply,
      fenBefore: _startFen,
      fenAfter: _afterA3Fen,
      uciMove: 'a2a3',
      sanMove: 'a3',
      bestMoveUci: 'e2e4',
      bestMoveSan: 'e4',
      winPctDrop: winPctDrop,
      moveAccuracy: 25.0,
      classification: classification,
      motifFactsJson: motifJson,
    ),
    gameId: 1,
    userColor: userColor,
    opponentName: 'Opponent$id',
    playedAt: 1732500000 + id,
    openingName: openingName,
    ecoCode: ecoCode,
  );
}

void main() {
  group('PuzzleFilterCriteria', () {
    test('defaults, activeFilterCount, copyWith, and clear', () {
      const empty = PuzzleFilterCriteria();
      expect(empty.hasCustomFilters, isFalse);
      expect(empty.activeFilterCount, 0);

      final configured = empty.copyWith(
        motifs: {'hangs_piece', 'allows_fork'},
        phase: PuzzlePhaseFilter.middlegame,
        side: PuzzleSideFilter.black,
        openingName: 'Sicilian Defense',
        severity: PuzzleSeverityFilter.blunders,
        sessionLimit: 10,
      );
      expect(configured.hasCustomFilters, isTrue);
      expect(configured.activeFilterCount, 7);

      final clearedOpeningAndSession = configured.copyWith(
        clearOpeningName: true,
        clearSessionLimit: true,
      );
      expect(clearedOpeningAndSession.openingName, isNull);
      expect(clearedOpeningAndSession.sessionLimit, isNull);
      expect(clearedOpeningAndSession.activeFilterCount, 5);

      expect(configured.clear(), equals(const PuzzleFilterCriteria()));
    });

    test('formatPuzzleMotifLabel produces human-readable labels', () {
      expect(formatPuzzleMotifLabel('hangs_piece'), 'Hanging Piece');
      expect(formatPuzzleMotifLabel('allows_fork'), 'Allowed Fork');
      expect(formatPuzzleMotifLabel('missed_fork'), 'Missed Fork');
      expect(formatPuzzleMotifLabel('allows_mate'), 'Allowed Mate');
      expect(formatPuzzleMotifLabel('missed_mate'), 'Missed Mate');
      expect(formatPuzzleMotifLabel('back_rank_mate'), 'Back-Rank Mate');
      expect(formatPuzzleMotifLabel('allows_pin'), 'Allowed Pin');
      expect(formatPuzzleMotifLabel('trapped_piece'), 'Trapped Piece');
      expect(formatPuzzleMotifLabel('custom_pattern'), 'Custom Pattern');
    });
  });

  group('Pure puzzle filtering helpers', () {
    final puzzles = <MistakePuzzle>[
      _makePuzzle(
        id: 1,
        ply: 1,
        userColor: 'white',
        classification: 'blunder',
        winPctDrop: 18.0,
        motifJson: '{"motif":"hangs_piece"}',
        openingName: 'Italian Game',
        ecoCode: 'C50',
      ),
      _makePuzzle(
        id: 2,
        ply: 20,
        userColor: 'black',
        classification: 'miss',
        winPctDrop: 35.0,
        motifJson: '{"motif":"allows_fork"}',
        openingName: 'Sicilian Defense',
        ecoCode: 'B20',
      ),
      _makePuzzle(
        id: 3,
        ply: 21,
        userColor: 'white',
        classification: 'blunder',
        winPctDrop: 48.0,
        motifJson: '{"motif":"missed_mate"}',
        openingName: 'Italian Game',
        ecoCode: 'C50',
      ),
      _makePuzzle(
        id: 4,
        ply: 50,
        userColor: 'black',
        classification: 'miss',
        winPctDrop: 12.0,
        motifJson: '{"motif":"allows_pin"}',
        openingName: 'French Defense',
        ecoCode: 'C00',
      ),
      _makePuzzle(
        id: 5,
        ply: 51,
        userColor: 'white',
        classification: 'blunder',
        winPctDrop: 27.0,
        motifJson: '{"motif":"hangs_piece"}',
        openingName: 'Italian Game',
        ecoCode: 'C50',
      ),
      _makePuzzle(
        id: 6,
        ply: 64,
        userColor: 'black',
        classification: 'blunder',
        winPctDrop: 31.0,
        motifJson: '{"motif":"book"}',
        openingName: 'Sicilian Defense',
        ecoCode: 'B20',
      ),
    ];

    test('multi-motif OR matching works accurately', () {
      final result = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(motifs: {'hangs_piece', 'allows_fork'}),
      );
      expect(result.map((p) => p.move.id).toList(), [1, 2, 5]);
    });

    test('phase ply boundaries: Opening 1-20, Middlegame 21-50, Endgame 51+',
        () {
      final opening = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(phase: PuzzlePhaseFilter.opening),
      );
      expect(opening.map((p) => p.move.id).toList(), [1, 2]);

      final middlegame = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(phase: PuzzlePhaseFilter.middlegame),
      );
      expect(middlegame.map((p) => p.move.id).toList(), [3, 4]);

      final endgame = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(phase: PuzzlePhaseFilter.endgame),
      );
      expect(endgame.map((p) => p.move.id).toList(), [5, 6]);
    });

    test('side filter matches white and black', () {
      final white = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(side: PuzzleSideFilter.white),
      );
      expect(white.map((p) => p.move.id).toList(), [1, 3, 5]);

      final black = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(side: PuzzleSideFilter.black),
      );
      expect(black.map((p) => p.move.id).toList(), [2, 4, 6]);
    });

    test('opening filter matches opening name or ECO code', () {
      final byName = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(openingName: 'Sicilian Defense'),
      );
      expect(byName.map((p) => p.move.id).toList(), [2, 6]);

      final byEco = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(openingName: 'c00'),
      );
      expect(byEco.map((p) => p.move.id).toList(), [4]);
    });

    test('severity filters blunders/misses and sorts biggestDrops descending',
        () {
      final blunders = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(severity: PuzzleSeverityFilter.blunders),
      );
      expect(blunders.map((p) => p.move.id).toList(), [1, 3, 5, 6]);

      final misses = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(severity: PuzzleSeverityFilter.misses),
      );
      expect(misses.map((p) => p.move.id).toList(), [2, 4]);

      final biggest = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(severity: PuzzleSeverityFilter.biggestDrops),
      );
      expect(biggest.map((p) => p.move.id).toList(), [3, 2, 6, 5, 1, 4]);
    });

    test('sessionLimit caps output count', () {
      final capped = applyPuzzleFilter(
        puzzles,
        const PuzzleFilterCriteria(
          severity: PuzzleSeverityFilter.biggestDrops,
          sessionLimit: 3,
        ),
      );
      expect(capped.map((p) => p.move.id).toList(), [3, 2, 6]);
    });

    test('countPuzzlesByMotif sorts by count desc and skips book', () {
      final counts = countPuzzlesByMotif(puzzles);
      expect(counts.containsKey('book'), isFalse);
      expect(counts['hangs_piece'], 2);
      expect(counts['allows_fork'], 1);
      expect(counts['missed_mate'], 1);
      expect(counts['allows_pin'], 1);
      expect(counts.keys.first, 'hangs_piece');
    });

    test('extractDistinctOpenings sorts by frequency descending', () {
      final openings = extractDistinctOpenings(puzzles);
      expect(openings, ['Italian Game', 'Sicilian Defense', 'French Defense']);
    });
  });

  group('PuzzleFilterSheet widget tests', () {
    final samplePuzzles = <MistakePuzzle>[
      _makePuzzle(
        id: 1,
        ply: 10,
        userColor: 'white',
        classification: 'blunder',
        motifJson: '{"motif":"hangs_piece"}',
        openingName: 'Italian Game',
      ),
      _makePuzzle(
        id: 2,
        ply: 30,
        userColor: 'black',
        classification: 'miss',
        motifJson: '{"motif":"allows_fork"}',
        openingName: 'Sicilian Defense',
      ),
      _makePuzzle(
        id: 3,
        ply: 60,
        userColor: 'white',
        classification: 'blunder',
        motifJson: '{"motif":"hangs_piece"}',
        openingName: 'Italian Game',
      ),
    ];

    testWidgets(
        'updates live CTA count on motif selection, disables CTA on 0 matches, Reset clears, and Apply returns criteria',
        (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      PuzzleFilterCriteria? returned;

      await tester.pumpWidget(
        MaterialApp(
          theme: ChessAnalyzerApp.buildDarkTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  returned = await showPuzzleFilterSheet(
                    context,
                    puzzles: samplePuzzles,
                    initialCriteria: const PuzzleFilterCriteria(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Custom Puzzle Practice'), findsOneWidget);
      expect(find.text('Practice 3 Puzzles'), findsOneWidget);
      expect(find.text('Hanging Piece (2)'), findsOneWidget);
      expect(find.text('Allowed Fork (1)'), findsOneWidget);

      // Select Hanging Piece -> CTA updates to 2 puzzles.
      await tester.tap(find.byKey(const Key('filter_motif_hangs_piece')));
      await tester.pumpAndSettle();
      expect(find.text('Practice 2 Puzzles'), findsOneWidget);

      // Also filter by Black -> 0 matching puzzles, CTA disabled.
      await tester.tap(find.byKey(const Key('filter_side_black')));
      await tester.pumpAndSettle();
      expect(find.text('No Matching Puzzles'), findsOneWidget);
      final disabledBtn = tester.widget<FilledButton>(
        find.byKey(const Key('puzzle_filter_apply_button')),
      );
      expect(disabledBtn.onPressed, isNull);

      // Reset clears all selections -> back to 3 puzzles.
      await tester.tap(find.byKey(const Key('puzzle_filter_reset_button')));
      await tester.pumpAndSettle();
      expect(find.text('Practice 3 Puzzles'), findsOneWidget);

      // Pick Allowed Fork + Middlegame + 5 Puzzles and Apply.
      await tester.tap(find.byKey(const Key('filter_motif_allows_fork')));
      await tester.tap(find.byKey(const Key('filter_phase_middlegame')));
      await tester.ensureVisible(find.byKey(const Key('filter_session_5')));
      await tester.tap(find.byKey(const Key('filter_session_5')));
      await tester.pumpAndSettle();
      expect(find.text('Practice 1 Puzzle'), findsOneWidget);

      await tester.tap(find.byKey(const Key('puzzle_filter_apply_button')));
      await tester.pumpAndSettle();

      expect(returned, isNotNull);
      expect(returned!.motifs, {'allows_fork'});
      expect(returned!.phase, PuzzlePhaseFilter.middlegame);
      expect(returned!.sessionLimit, 5);
    });
  });

  group('LearningScreen Custom Puzzle Filter integration', () {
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
        'opens filter sheet, renders inline removable pills without shrinking mobile board, and shows Session Complete banner',
        (tester) async {
      // Portrait mobile viewport 390x844
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/filter-int',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3200,
          blackRating: 3210,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          openingName: const Value('Italian Game'),
          ecoCode: const Value('C50'),
          playedAt: 1732500000,
          pgn: '1. a3 e5 1-0',
        ),
      ]);
      final game = (await db.getGamesForUser('hikaru')).single;

      final hangsJson = const MotifFact(
        motif: MotifType.hangsPiece,
        playedSan: 'a3',
        bestSan: 'e4',
        piece: 'N',
      ).toJsonString();

      await db.saveGameAnalysis(
        gameId: game.id,
        whiteAccuracy: 74.0,
        blackAccuracy: 82.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: game.id,
            ply: 25,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            winPctDrop: 26.0,
            moveAccuracy: 20.0,
            classification: 'blunder',
            motifFactsJson: Value(hangsJson),
          ),
          MovesCompanion.insert(
            gameId: game.id,
            ply: 7,
            fenBefore: _startFen,
            fenAfter: _afterA3Fen,
            uciMove: 'h2h3',
            sanMove: 'h3',
            bestMoveUci: const Value('d2d4'),
            bestMoveSan: const Value('d4'),
            winPctDrop: 19.0,
            moveAccuracy: 30.0,
            classification: 'miss',
            motifFactsJson: const Value('{"motif":"allows_fork"}'),
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeUsernameProvider.overrideWith((ref) => 'hikaru'),
          templateRealizerProvider.overrideWith(
            (ref) async => TemplateRealizer(const {
              'default:default': ['{played} was played; {best} was stronger.'],
            }),
          ),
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

      // Capture baseline full-width board size on 390px portrait mobile.
      final initialBoardSize = tester.getSize(find.byKey(const Key('puzzle_board')));
      expect(initialBoardSize.width, closeTo(366.0, 2.0));

      // Open Custom Puzzle Filter sheet from the Filter button.
      await tester.tap(find.byKey(const Key('puzzle_custom_filter_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('puzzle_filter_sheet')), findsOneWidget);

      // Select Hanging Piece + Middlegame + 5 Puzzles and apply.
      await tester.tap(find.byKey(const Key('filter_motif_hangs_piece')));
      await tester.tap(find.byKey(const Key('filter_phase_middlegame')));
      await tester.ensureVisible(find.byKey(const Key('filter_session_5')));
      await tester.tap(find.byKey(const Key('filter_session_5')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('puzzle_filter_apply_button')));
      await tester.pumpAndSettle();

      // Verify Filter · 3 badge + inline pills inside _PuzzleFilterStrip.
      expect(find.text('Filter · 3'), findsOneWidget);
      expect(find.byKey(const Key('active_motif_pill_hangs_piece')), findsOneWidget);
      expect(find.byKey(const Key('active_phase_pill')), findsOneWidget);
      expect(find.byKey(const Key('puzzle_session_progress_badge')), findsOneWidget);
      final badgeText = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const Key('puzzle_session_progress_badge')),
              matching: find.byType(Text),
            ),
          )
          .data;
      expect(badgeText, 'Session 1 / 1');

      // Board width MUST remain identical (no stacked second bar shrinking board).
      final filteredBoardSize =
          tester.getSize(find.byKey(const Key('puzzle_board')));
      expect(filteredBoardSize.width, equals(initialBoardSize.width));

      // Let the automatic mistake replay finish so the board is interactive.
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();

      // Solve the 1 matching puzzle -> Finish -> Session Complete banner!
      final board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      expect(board.interactive, isTrue);
      board.onMovePlayed?.call('e2e4');
      await tester.pumpAndSettle();
      expect(
        find.text('Correct! You found the best move (e4).'),
        findsOneWidget,
      );

      await tester.drag(
        find.byKey(const Key('learning_list_view')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('puzzle_next_button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('puzzle_session_complete_banner')),
        findsOneWidget,
      );
      expect(find.text('Session Complete!'), findsOneWidget);
      expect(find.byKey(const Key('session_restart_button')), findsOneWidget);
      expect(
        find.byKey(const Key('session_clear_filters_button')),
        findsOneWidget,
      );

      // Tapping Clear Filters resets criteria back to unfiltered puzzles.
      await tester.tap(find.byKey(const Key('session_clear_filters_button')));
      await tester.pumpAndSettle();
      expect(container.read(puzzleFilterProvider), const PuzzleFilterCriteria());
      expect(find.text('Filter'), findsOneWidget);

      await disposeAndCloseDb(tester);
    });
  });
}
