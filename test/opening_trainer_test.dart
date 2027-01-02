import 'dart:io';

import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/opening_catalog.dart';
import 'package:chess_analyzer/domain/engine/chess_rules.dart';
import 'package:chess_analyzer/domain/models/opening_models.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/providers/opening_providers.dart';
import 'package:chess_analyzer/presentation/screens/opening_trainer_screen.dart';
import 'package:chess_analyzer/presentation/theme/app_palette.dart';
import 'package:chess_analyzer/presentation/widgets/openings_hub_view.dart';
import 'package:chess_analyzer/presentation/widgets/review_board.dart';
import 'package:drift/backends.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late OpeningCatalog catalog;

  setUpAll(() {
    final jsonStr = File('lib/data/assets/opening_lines.json').readAsStringSync();
    catalog = OpeningCatalog.fromJsonString(jsonStr);
  });

  group('OpeningCatalog & opening_lines.json validation', () {
    test('contains 26 classic openings (11 White, 15 Black) with 52 legal lines', () {
      expect(catalog.courses.length, 26);
      expect(catalog.coursesForSide('white').length, 11);
      expect(catalog.coursesForSide('black').length, 15);

      final allLines = catalog.courses.expand((c) => c.lines).toList();
      expect(allLines.length, 52);

      final ecoPattern = RegExp(r'\([A-E]\d{2}\)');
      final seenLineIds = <String>{};

      for (final course in catalog.courses) {
        expect(course.lines.length, 2);
        expect(
          ecoPattern.hasMatch(course.tagline),
          isFalse,
          reason: 'Tagline for ${course.id} must not contain ECO parentheticals',
        );

        for (final line in course.lines) {
          expect(
            seenLineIds.add(line.id),
            isTrue,
            reason: 'Duplicate line id: ${line.id}',
          );
          expect(
            line.steps.length,
            inInclusiveRange(6, 10),
            reason: 'Line ${line.id} should have 6-10 plies',
          );
          expect(
            ecoPattern.hasMatch(line.description),
            isFalse,
            reason: 'Description for ${line.id} must not contain ECO codes',
          );

          var expectedFen = OpeningCatalog.startingFen;
          for (var i = 0; i < line.steps.length; i++) {
            final step = line.steps[i];
            expect(step.ply, i + 1);
            expect(step.fenBefore, expectedFen);

            final replayedFen = applyUciMoveRules(step.fenBefore, step.uci);
            expect(
              replayedFen,
              isNotNull,
              reason:
                  'Illegal move ${step.uci} at ply ${step.ply} in ${line.id}',
            );
            expect(step.fenAfter, replayedFen);

            final computedSan = uciToSanRules(step.fenBefore, step.uci);
            expect(
              computedSan,
              isNotNull,
              reason: 'Could not compute SAN for ${step.uci} in ${line.id}',
            );
            expect(
              step.idea.trim().isNotEmpty,
              isTrue,
              reason: 'Missing coach idea at ply ${step.ply} in ${line.id}',
            );
            expect(
              ecoPattern.hasMatch(step.idea),
              isFalse,
              reason:
                  'Coach idea at ply ${step.ply} in ${line.id} must not contain ECO codes',
            );

            final expectedIsUser =
                course.isWhite ? step.ply.isOdd : step.ply.isEven;
            expect(step.isUserMove, expectedIsUser);

            expectedFen = step.fenAfter;
          }
        }
      }
    });

    test('findMatchingCourse matches by opening name, keyword, ECO, and range', () {
      expect(
        catalog.findMatchingCourse('C54', 'Italian Game: Giuoco Piano')?.id,
        'italian_game',
      );
      expect(
        catalog.findMatchingCourse('B90', 'Sicilian Defense: Najdorf')?.id,
        'sicilian_defense',
      );
      expect(
        catalog.findMatchingCourse('D37', null)?.id,
        'queens_gambit',
      );
      expect(
        catalog.findMatchingCourse('E70', null)?.id,
        'kings_indian',
      );
      expect(
        catalog.findMatchingCourse(null, 'Caro-Kann Defense')?.id,
        'caro_kann',
      );
      expect(
        catalog.findMatchingCourse('A00', 'Uncommon Opening'),
        isNull,
      );
    });
  });

  group('Drift DB v5 OpeningProgress & getTopOpeningLeak', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('persists and streams opening practice progress per user and line', () async {
      await db.recordOpeningPractice(
        username: 'Hikaru',
        lineId: 'italian_giuoco_piano',
        completedSteps: 8,
        totalSteps: 8,
        drillCleared: false,
        accuracy: 0.0,
        practicedAt: 1000,
      );

      final afterLearn = await db.watchOpeningProgress('hikaru').first;
      expect(afterLearn.length, 1);
      expect(afterLearn.first.lineId, 'italian_giuoco_piano');
      expect(afterLearn.first.completedSteps, 8);
      expect(afterLearn.first.drillClears, 0);
      expect(afterLearn.first.drillAttempts, 0);

      await db.recordOpeningPractice(
        username: 'hikaru',
        lineId: 'italian_giuoco_piano',
        completedSteps: 8,
        totalSteps: 8,
        drillCleared: true,
        accuracy: 92.5,
        isDrillAttempt: true,
        practicedAt: 2000,
      );

      // Lower accuracy on a subsequent run preserves bestAccuracy.
      await db.recordOpeningPractice(
        username: 'hikaru',
        lineId: 'italian_giuoco_piano',
        completedSteps: 4,
        totalSteps: 8,
        drillCleared: true,
        accuracy: 75.0,
        isDrillAttempt: true,
        practicedAt: 3000,
      );

      final afterDrill = await db.watchOpeningProgress('hikaru').first;
      expect(afterDrill.length, 1);
      expect(afterDrill.first.completedSteps, 8);
      expect(afterDrill.first.drillAttempts, 2);
      expect(afterDrill.first.drillClears, 2);
      expect(afterDrill.first.bestAccuracy, 92.5);
      expect(afterDrill.first.lastPracticedAt, 3000);

      // Different user sees empty progress.
      final otherUser = await db.watchOpeningProgress('magnus').first;
      expect(otherUser, isEmpty);
    });

    test('getTopOpeningLeak identifies highest opening error rate preferring >= 2 games', () async {
      expect(await db.getTopOpeningLeak('hikaru'), isNull);

      Future<int> insertGame({
        required String url,
        required String eco,
        required String opening,
        required String userColor,
      }) {
        return db.into(db.games).insert(
              GamesCompanion.insert(
                chesscomUrl: url,
                username: 'hikaru',
                userColor: userColor,
                whitePlayer: userColor == 'white' ? 'hikaru' : 'opp',
                blackPlayer: userColor == 'black' ? 'hikaru' : 'opp',
                whiteRating: 1500,
                blackRating: 1500,
                result: '0-1',
                timeControl: '600',
                timeClass: 'rapid',
                openingName: Value(opening),
                ecoCode: Value(eco),
                playedAt: 1700000000,
                pgn: '1. e4 e5',
                analysisStatus: const Value('done'),
              ),
            );
      }

      Future<void> insertMove({
        required int gameId,
        required int ply,
        required String classification,
        required double accuracy,
      }) {
        return db.into(db.moves).insert(
              MovesCompanion.insert(
                gameId: gameId,
                ply: ply,
                fenBefore: OpeningCatalog.startingFen,
                fenAfter: OpeningCatalog.startingFen,
                uciMove: 'e2e4',
                sanMove: 'e4',
                winPctDrop: 0.0,
                moveAccuracy: accuracy,
                classification: classification,
              ),
            );
      }

      // 1 game in French Defense with 1 blunder (should lose priority to 2-game opening)
      final frenchId = await insertGame(
        url: 'https://chess.com/game/1',
        eco: 'C00',
        opening: 'French Defense',
        userColor: 'black',
      );
      await insertMove(
        gameId: frenchId,
        ply: 4,
        classification: 'blunder',
        accuracy: 10.0,
      );

      // 2 games in Sicilian Defense (Black) with opening blunders
      final sicilian1 = await insertGame(
        url: 'https://chess.com/game/2',
        eco: 'B20',
        opening: 'Sicilian Defense',
        userColor: 'black',
      );
      await insertMove(
        gameId: sicilian1,
        ply: 6,
        classification: 'blunder',
        accuracy: 25.0,
      );
      await insertMove(
        gameId: sicilian1,
        ply: 8,
        classification: 'mistake',
        accuracy: 55.0,
      );
      // Middlegame blunder (ply 24) should be ignored by opening leak query
      await insertMove(
        gameId: sicilian1,
        ply: 24,
        classification: 'blunder',
        accuracy: 5.0,
      );

      final sicilian2 = await insertGame(
        url: 'https://chess.com/game/3',
        eco: 'B20',
        opening: 'Sicilian Defense',
        userColor: 'black',
      );
      await insertMove(
        gameId: sicilian2,
        ply: 10,
        classification: 'blunder',
        accuracy: 30.0,
      );

      // 2 games in Italian Game (White) with clean opening play
      final italian1 = await insertGame(
        url: 'https://chess.com/game/4',
        eco: 'C50',
        opening: 'Italian Game',
        userColor: 'white',
      );
      await insertMove(
        gameId: italian1,
        ply: 5,
        classification: 'best',
        accuracy: 96.0,
      );
      final italian2 = await insertGame(
        url: 'https://chess.com/game/5',
        eco: 'C50',
        opening: 'Italian Game',
        userColor: 'white',
      );
      await insertMove(
        gameId: italian2,
        ply: 7,
        classification: 'good',
        accuracy: 90.0,
      );

      final leak = await db.getTopOpeningLeak('hikaru');
      expect(leak, isNotNull);
      expect(leak!.ecoCode, 'B20');
      expect(leak.openingName, 'Sicilian Defense');
      expect(leak.gameCount, 2);
      expect(leak.blunderCount, 2);
      expect(leak.mistakeCount, 1);
      expect(leak.userColor, 'black');
      expect(leak.avgOpeningAccuracy, closeTo((25.0 + 55.0 + 30.0) / 3, 0.01));
    });
  });

  group('Widget tests: OpeningsHubView & OpeningTrainerScreen', () {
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

    Widget wrapApp(
      Widget child, {
      OpeningLeakSummary? leak,
      String username = 'hikaru',
    }) {
      return ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeUsernameProvider.overrideWith((ref) => username),
          openingCatalogProvider.overrideWith((ref) async => catalog),
          topOpeningLeakProvider.overrideWith((ref) async => leak),
        ],
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [AppPalette.dark],
          ),
          home: Scaffold(
            body: SingleChildScrollView(child: child),
          ),
        ),
      );
    }

    testWidgets('OpeningsHubView filters by side and shows Top Opening Leak CTA', (
      tester,
    ) async {
      const sampleLeak = OpeningLeakSummary(
        openingName: 'Italian Game',
        ecoCode: 'C50',
        gameCount: 4,
        blunderCount: 3,
        mistakeCount: 2,
        avgOpeningAccuracy: 64.0,
        userColor: 'white',
      );

      await tester.pumpWidget(
        wrapApp(const OpeningsHubView(), leak: sampleLeak),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('opening_leak_card')), findsOneWidget);
      expect(find.text('Your Top Opening Leak'), findsOneWidget);
      expect(find.text('Fix This Opening'), findsOneWidget);
      expect(find.text('26 openings'), findsOneWidget);

      // Filter to As White (11 openings)
      await tester.tap(find.byKey(const Key('opening_side_filter_white')));
      await tester.pumpAndSettle();
      expect(find.text('11 openings'), findsOneWidget);
      expect(find.byKey(const Key('opening_course_card_italian_game')), findsOneWidget);
      expect(find.byKey(const Key('opening_course_card_sicilian_defense')), findsNothing);

      // Filter to As Black (15 openings)
      await tester.tap(find.byKey(const Key('opening_side_filter_black')));
      await tester.pumpAndSettle();
      expect(find.text('15 openings'), findsOneWidget);
      expect(find.byKey(const Key('opening_course_card_sicilian_defense')), findsOneWidget);
      expect(find.byKey(const Key('opening_course_card_italian_game')), findsNothing);

      // Tapping Fix This Opening launches OpeningTrainerScreen in Drill mode
      await tester.tap(find.byKey(const Key('fix_opening_leak_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(OpeningTrainerScreen), findsOneWidget);
      expect(find.byKey(const Key('trainer_drill_panel')), findsOneWidget);

      await disposeAndCloseDb(tester);
    });

    testWidgets('OpeningTrainerScreen Learn mode steps through line and saves progress', (
      tester,
    ) async {
      final italian = catalog.findById('italian_game')!;
      final line = italian.lines.first;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            activeUsernameProvider.overrideWith((ref) => 'hikaru'),
            openingCatalogProvider.overrideWith((ref) async => catalog),
          ],
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              extensions: const [AppPalette.dark],
            ),
            home: OpeningTrainerScreen(
              course: italian,
              initialMode: OpeningTrainerMode.learn,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Step 1 / ${line.steps.length}'), findsOneWidget);
      expect(find.text(line.steps.first.idea), findsOneWidget);
      expect(find.byKey(const Key('trainer_voice_btn')), findsOneWidget);

      // Step through to the end of the line
      for (var i = 1; i < line.steps.length; i++) {
        await tester.ensureVisible(find.byKey(const Key('trainer_next_btn')));
        await tester.tap(find.byKey(const Key('trainer_next_btn')));
        await tester.pumpAndSettle();
      }

      expect(
        find.text('Step ${line.steps.length} / ${line.steps.length}'),
        findsOneWidget,
      );

      // Verify SQLite progress was saved
      final rows = await (db.select(db.openingProgress)
            ..where((t) => t.username.equals('hikaru')))
          .get();
      expect(rows.length, 1);
      expect(rows.first.lineId, line.id);
      expect(rows.first.completedSteps, line.steps.length);
      expect(rows.first.drillClears, 0);

      await disposeAndCloseDb(tester);
    });

    testWidgets('OpeningTrainerScreen Drill mode validates wrong moves, hints, and completion', (
      tester,
    ) async {
      final italian = catalog.findById('italian_game')!;
      final line = italian.lines.first;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            activeUsernameProvider.overrideWith((ref) => 'hikaru'),
            openingCatalogProvider.overrideWith((ref) async => catalog),
          ],
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              extensions: const [AppPalette.dark],
            ),
            home: OpeningTrainerScreen(
              course: italian,
              initialMode: OpeningTrainerMode.drill,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Wrong move triggers Try again feedback
      var board = tester.widget<ReviewBoard>(
        find.byKey(const Key('opening_trainer_board')),
      );
      board.onMovePlayed?.call('a2a3');
      await tester.pumpAndSettle();
      expect(find.textContaining('Try again'), findsOneWidget);

      // Hint button illuminates guidance arrow + hint square
      await tester.ensureVisible(find.byKey(const Key('trainer_drill_hint_btn')));
      await tester.tap(find.byKey(const Key('trainer_drill_hint_btn')));
      await tester.pumpAndSettle();
      board = tester.widget<ReviewBoard>(
        find.byKey(const Key('opening_trainer_board')),
      );
      expect(board.bestMoveUci, line.steps.first.uci);
      expect(board.hintSquare, line.steps.first.fromSquare);

      // Play all user moves in the line (waiting 400ms for opponent auto-replies)
      for (final step in line.steps) {
        if (!step.isUserMove) continue;
        board = tester.widget<ReviewBoard>(
          find.byKey(const Key('opening_trainer_board')),
        );
        board.onMovePlayed?.call(step.uci);
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
      }

      expect(find.textContaining('Line cleared'), findsOneWidget);

      // Verify drill clear was persisted to SQLite
      final rows = await (db.select(db.openingProgress)
            ..where((t) => t.username.equals('hikaru')))
          .get();
      expect(rows.length, 1);
      expect(rows.first.lineId, line.id);
      expect(rows.first.drillClears, 1);
      expect(rows.first.drillAttempts, 1);
      expect(rows.first.bestAccuracy, greaterThan(0));

      await disposeAndCloseDb(tester);
    });
  });
}
