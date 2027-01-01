import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/screens/insights_screen.dart';
import 'package:chess_analyzer/presentation/screens/review_screen.dart';
import 'package:drift/backends.dart' show DelegatedDatabase;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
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
  group('InsightsScreen', () {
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
      // Puzzles are now on LearningScreen, not InsightsScreen.
      expect(find.byKey(const Key('mistake_puzzle_section')), findsNothing);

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

    testWidgets(
        'navigates between Games, Learning, and Insights tabs in ChessAnalyzerApp',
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

      // Switch to Learning tab.
      await tester.tap(find.byKey(const Key('nav_learning')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('learning_empty_state')), findsOneWidget);
      expect(find.text('Sync & analyze games to train'), findsOneWidget);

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

    testWidgets(
        'renders Top Mistake Patterns, Errors / 100 moves, interactive Drill / Puzzles Ready / Opening jumps cleanly on 390px',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/hub1',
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
      ]);
      final g = (await db.getGamesForUser('hikaru')).single;
      await db.saveGameAnalysis(
        gameId: g.id,
        whiteAccuracy: 82.5,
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
            motifFactsJson: const Value('{"motif":"hangs_piece"}'),
          ),
          MovesCompanion.insert(
            gameId: g.id,
            ply: 21,
            fenBefore: _startFen,
            fenAfter: _afterE4Fen,
            uciMove: 'b2b3',
            sanMove: 'b3',
            bestMoveUci: const Value('d2d4'),
            bestMoveSan: const Value('d4'),
            winPctDrop: 18.0,
            moveAccuracy: 40.0,
            classification: 'miss',
            motifFactsJson: const Value('{"motif":"hangs_piece"}'),
          ),
          MovesCompanion.insert(
            gameId: g.id,
            ply: 51,
            fenBefore: _startFen,
            fenAfter: _afterE4Fen,
            uciMove: 'c2c3',
            sanMove: 'c3',
            bestMoveUci: const Value('c2c4'),
            bestMoveSan: const Value('c4'),
            winPctDrop: 10.0,
            moveAccuracy: 60.0,
            classification: 'mistake',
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

      expect(tester.takeException(), isNull);

      // 1. Tapping Puzzles Ready KPI card jumps activeNavTabProvider to 1 (Learning).
      expect(container.read(activeNavTabProvider), 0);
      await tester.tap(find.byKey(const Key('kpi_puzzles_ready')));
      await tester.pumpAndSettle();
      expect(container.read(activeNavTabProvider), 1);

      // Reset tab to Insights (2) before testing motif drill.
      container.read(activeNavTabProvider.notifier).state = 2;

      // 2. Top Mistake Patterns card renders and Drill -> sets motif filter + jumps to Learning.
      await tester.scrollUntilVisible(
        find.byKey(const Key('motif_breakdown_card')),
        200,
      );
      await tester.pumpAndSettle();
      expect(find.text('Top Mistake Patterns'), findsOneWidget);
      expect(find.text('Hanging Pieces · 67%'), findsOneWidget);

      await tester.tap(find.byKey(const Key('drill_motif_hangs_piece')));
      await tester.pumpAndSettle();
      expect(container.read(learningMotifFilterProvider), 'hangs_piece');
      expect(container.read(learningEcoFilterProvider), isNull);
      expect(container.read(activeNavTabProvider), 1);

      // Verify Drill -> button meets >= 44dp touch target height.
      final drillSize = tester.getSize(
        find.byKey(const Key('drill_motif_hangs_piece')),
      );
      expect(drillSize.height, greaterThanOrEqualTo(44.0));

      // 3. Phase breakdown shows Middlegame (unified) and errors / 100 moves.
      await tester.scrollUntilVisible(
        find.byKey(const Key('phase_breakdown_chart')),
        250,
      );
      await tester.pumpAndSettle();
      expect(find.text('Middle'), findsNothing);
      expect(find.text('Middlegame'), findsWidgets);
      expect(find.text('100.0 / 100 moves'), findsNWidgets(3));

      // 4. Opening breakdown shows err/game, W/B error split, and tapping row sets ECO filter + jumps to Learning.
      container.read(activeNavTabProvider.notifier).state = 2;
      await tester.scrollUntilVisible(
        find.byKey(const Key('opening_row_B90')),
        250,
      );
      await tester.pumpAndSettle();
      expect(find.text('1 game · 3.0 err/game'), findsOneWidget);
      expect(find.text('W: 3 · B: 0'), findsOneWidget);

      await tester.tap(find.byKey(const Key('opening_row_B90')));
      await tester.pumpAndSettle();
      expect(container.read(learningEcoFilterProvider), 'B90');
      expect(container.read(learningMotifFilterProvider), isNull);
      expect(container.read(activeNavTabProvider), 1);
      expect(tester.takeException(), isNull);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'tapping a point on Accuracy Trend shows trend_game_preview_bar instead of abrupt navigation, and tapping preview bar opens ReviewScreen',
        (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://chess.com/game/trend1',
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
      final g = (await db.getGamesForUser('hikaru')).single;
      await db.saveGameAnalysis(
        gameId: g.id,
        whiteAccuracy: 84.2,
        blackAccuracy: 80.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: g.id,
            ply: 1,
            fenBefore: _startFen,
            fenAfter: _afterE4Fen,
            uciMove: 'e2e4',
            sanMove: 'e4',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            winPctDrop: 0.0,
            moveAccuracy: 100.0,
            classification: 'best',
          ),
        ],
      );

      await tester.pumpWidget(buildInsightsApp(username: 'hikaru'));
      await tester.pumpAndSettle();

      // Initially no preview bar and not on ReviewScreen.
      expect(find.byKey(const Key('trend_game_preview_bar')), findsNothing);
      expect(find.byType(ReviewScreen), findsNothing);

      // Tap the first point on the LineChart (x=0 is at leftTitles.reservedSize=38, y=84.2% near top).
      final lineChartRect = tester.getRect(find.byType(LineChart));
      final plotHeight = lineChartRect.height - 24.0; // bottomTitles reservedSize
      final spot0Y = lineChartRect.top + plotHeight * (1.0 - 0.842);
      await tester.tapAt(
        Offset(lineChartRect.left + 38.0, spot0Y),
      );
      await tester.pumpAndSettle();

      // Still on InsightsScreen (no abrupt navigation!), and preview bar is shown!
      expect(find.byType(ReviewScreen), findsNothing);
      expect(find.byKey(const Key('trend_game_preview_bar')), findsOneWidget);
      expect(find.text('vs Carlsen · 84.2%'), findsOneWidget);
      expect(find.text('Review →'), findsOneWidget);

      final barSize = tester.getSize(
        find.byKey(const Key('trend_game_preview_bar')),
      );
      expect(barSize.height, greaterThanOrEqualTo(44.0));

      // Tapping the preview bar opens ReviewScreen cleanly!
      await tester.tap(find.byKey(const Key('trend_game_preview_bar')));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewScreen), findsOneWidget);

      await disposeAndCloseDb(tester);
    });

    testWidgets(
        'AccuracyTrendCard defaults to Smooth with toggle pill, switches to Raw, and keeps trend_game_preview_bar intact',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final accuracies = [40.0, 95.0, 35.0, 90.0, 50.0, 88.0];
      await db.insertGamesIgnoreDuplicates([
        for (var i = 0; i < accuracies.length; i++)
          GamesCompanion.insert(
            chesscomUrl: 'https://chess.com/game/smooth_$i',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp$i',
            whiteRating: 3250,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            openingName: const Value('Italian Game'),
            ecoCode: const Value('C50'),
            playedAt: 1732500000 + i * 1000,
            pgn: '1. e4 e5 1-0',
          ),
      ]);
      final games = await db.getGamesForUser('hikaru');
      games.sort((a, b) => a.playedAt.compareTo(b.playedAt));
      for (var i = 0; i < games.length; i++) {
        await db.saveGameAnalysis(
          gameId: games[i].id,
          whiteAccuracy: accuracies[i],
          blackAccuracy: 75.0,
          moveEntries: [
            MovesCompanion.insert(
              gameId: games[i].id,
              ply: 1,
              fenBefore: _startFen,
              fenAfter: _afterE4Fen,
              uciMove: 'e2e4',
              sanMove: 'e4',
              bestMoveUci: const Value('e2e4'),
              bestMoveSan: const Value('e4'),
              winPctDrop: 0.0,
              moveAccuracy: 100.0,
              classification: 'best',
            ),
          ],
        );
      }

      await tester.pumpWidget(buildInsightsApp(username: 'hikaru'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Defaults to Smooth mode with accessible toggle pill.
      final toggleFinder = find.byKey(const Key('trend_smooth_toggle'));
      expect(toggleFinder, findsOneWidget);
      expect(find.text('Smooth'), findsOneWidget);
      expect(find.text('Raw'), findsNothing);
      expect(tester.getSize(toggleFinder).height, greaterThanOrEqualTo(36.0));

      // In Smooth mode with >= 4 games: 2 bars (faint raw trace + primary smoothed curve),
      // both with preventCurveOverShooting: true.
      var chart = tester.widget<LineChart>(find.byType(LineChart));
      expect(chart.data.lineBarsData.length, 2);
      expect(chart.data.lineBarsData[0].preventCurveOverShooting, isTrue);
      expect(chart.data.lineBarsData[1].preventCurveOverShooting, isTrue);
      expect(chart.data.lineBarsData[1].curveSmoothness, closeTo(0.38, 1e-6));

      final smoothed = computeSmoothedAccuracy(accuracies);
      expect(
        chart.data.lineBarsData[1].spots[0].y,
        closeTo(smoothed[0], 1e-6),
      );

      // Tap first point in Smooth mode -> shows trend_game_preview_bar.
      final lineChartRect = tester.getRect(find.byType(LineChart));
      final plotHeight = lineChartRect.height - 24.0;
      final smoothSpot0Y =
          lineChartRect.top + plotHeight * (1.0 - smoothed[0] / 100.0);
      await tester.tapAt(Offset(lineChartRect.left + 38.0, smoothSpot0Y));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('trend_game_preview_bar')), findsOneWidget);
      expect(find.text('vs Opp0 · 40.0%'), findsOneWidget);

      // Toggle to Raw mode.
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();

      expect(find.text('Raw'), findsOneWidget);
      expect(find.text('Smooth'), findsNothing);

      chart = tester.widget<LineChart>(find.byType(LineChart));
      expect(chart.data.lineBarsData.length, 1);
      expect(chart.data.lineBarsData[0].preventCurveOverShooting, isTrue);
      expect(chart.data.lineBarsData[0].spots[0].y, closeTo(40.0, 1e-6));

      // Preview bar remains intact after toggling modes.
      expect(find.byKey(const Key('trend_game_preview_bar')), findsOneWidget);
      expect(find.text('vs Opp0 · 40.0%'), findsOneWidget);

      // Toggle back to Smooth mode.
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(find.text('Smooth'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await disposeAndCloseDb(tester);
    });
  });

  group('computeSmoothedAccuracy', () {
    double variance(List<double> xs) {
      final mean = xs.reduce((a, b) => a + b) / xs.length;
      var sumSq = 0.0;
      for (final x in xs) {
        final d = x - mean;
        sumSq += d * d;
      }
      return sumSq / xs.length;
    }

    test('handles empty, single, and two-point series without smoothing', () {
      expect(computeSmoothedAccuracy(const []), isEmpty);
      expect(computeSmoothedAccuracy(const [72.5]), [72.5]);
      expect(computeSmoothedAccuracy(const [60.0, 90.0]), [60.0, 90.0]);
    });

    test('clamps out-of-range inputs cleanly to [0.0, 100.0]', () {
      final single = computeSmoothedAccuracy(const [125.0]);
      expect(single, [100.0]);

      final series = computeSmoothedAccuracy(
        const [-15.0, 120.0, -5.0, 110.0, 50.0],
      );
      expect(series.length, 5);
      for (final v in series) {
        expect(v, inInclusiveRange(0.0, 100.0));
      }
    });

    test('smooths a spiky series with strictly reduced variance', () {
      final spiky = <double>[20, 95, 25, 90, 30, 88, 22, 92];
      final smoothed = computeSmoothedAccuracy(spiky);

      expect(smoothed.length, spiky.length);
      expect(variance(smoothed), lessThan(variance(spiky) * 0.5));
      for (final v in smoothed) {
        expect(v, inInclusiveRange(0.0, 100.0));
      }
    });

    test('applies adaptive window for 100-game noisy series', () {
      // Alternating noise (+/- 20) around a rising linear trend 60 -> 85.
      final raw = List<double>.generate(100, (i) {
        final trend = 60.0 + (25.0 * i / 99.0);
        final noise = i.isEven ? 20.0 : -20.0;
        return (trend + noise).clamp(0.0, 100.0);
      });
      final smoothed = computeSmoothedAccuracy(raw);

      expect(smoothed.length, 100);
      // Variance drops dramatically because window=11 cancels alternating noise.
      expect(variance(smoothed), lessThan(variance(raw) * 0.25));
      // Preserves upward trend from start to end without lag distortion.
      expect(smoothed.last, greaterThan(smoothed.first + 15.0));
      for (final v in smoothed) {
        expect(v, inInclusiveRange(0.0, 100.0));
      }
    });
  });
}
