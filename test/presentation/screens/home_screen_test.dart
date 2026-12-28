import 'dart:async';
import 'dart:convert';

import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/data/remote/chesscom_api_client.dart';
import 'package:chess_analyzer/domain/coach/eco_book.dart';
import 'package:chess_analyzer/domain/engine/game_analyzer.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:chess_analyzer/domain/models/engine_eval.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/theme/app_palette.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Client _createMockHttpClient() {
  return MockClient((request) async {
    final path = request.url.path;

    if (path.contains('/player/unknownplayer/')) {
      return http.Response('Not found', 404);
    }

    if (path.endsWith('/player/magnuscarlsen/games/archives')) {
      return http.Response(
        jsonEncode({
          'archives': [
            'https://api.chess.com/pub/player/magnuscarlsen/games/2026/11',
          ],
        }),
        200,
      );
    }

    if (path.endsWith('/player/magnuscarlsen/games/2026/11')) {
      return http.Response(
        jsonEncode({
          'games': [
            {
              'url': 'https://www.chess.com/game/live/9001',
              'rules': 'chess',
              'pgn': '[Result "1-0"]\n\n1. e4 c5 1-0',
              'time_control': '180',
              'time_class': 'blitz',
              'end_time': 1732600000,
              'white': {
                'username': 'MagnusCarlsen',
                'rating': 3325,
                'result': 'win',
              },
              'black': {
                'username': 'Alireza',
                'rating': 3270,
                'result': 'resigned',
              },
            },
          ],
        }),
        200,
      );
    }

    if (path.endsWith('/player/hikaru/games/archives')) {
      return http.Response(
        jsonEncode({
          'archives': [
            'https://api.chess.com/pub/player/hikaru/games/2026/09',
            'https://api.chess.com/pub/player/hikaru/games/2026/10',
            'https://api.chess.com/pub/player/hikaru/games/2026/11',
          ],
        }),
        200,
      );
    }

    if (path.endsWith('/2026/11')) {
      return http.Response(
        jsonEncode({
          'games': [
            {
              'url': 'https://www.chess.com/game/live/1',
              'rules': 'chess',
              'pgn':
                  '[ECO "B90"]\n[ECOUrl "https://www.chess.com/openings/Sicilian-Defense-Najdorf-Variation"]\n[Result "1-0"]\n\n1. e4 c5 1-0',
              'time_control': '180',
              'time_class': 'blitz',
              'end_time': 1732500000,
              'white': {
                'username': 'Hikaru',
                'rating': 3290,
                'result': 'win',
              },
              'black': {
                'username': 'DanielNaroditsky',
                'rating': 3210,
                'result': 'resigned',
              },
            },
          ],
        }),
        200,
      );
    }

    if (path.endsWith('/2026/10')) {
      return http.Response(
        jsonEncode({
          'games': [
            {
              'url': 'https://www.chess.com/game/live/2',
              'rules': 'chess',
              'pgn': '[ECO "C65"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
              'time_control': '600',
              'time_class': 'rapid',
              'end_time': 1731500000,
              'white': {
                'username': 'MagnusCarlsen',
                'rating': 3310,
                'result': 'win',
              },
              'black': {
                'username': 'Hikaru',
                'rating': 3285,
                'result': 'checkmated',
              },
            },
          ],
        }),
        200,
      );
    }

    if (path.endsWith('/2026/09')) {
      return http.Response(
        jsonEncode({
          'games': [
            {
              'url': 'https://www.chess.com/game/live/3',
              'rules': 'chess',
              'pgn': '[Result "1/2-1/2"]\n\n1. d4 d5 1/2-1/2',
              'time_control': '60',
              'time_class': 'bullet',
              'end_time': 1730500000,
              'white': {
                'username': 'Hikaru',
                'rating': 3300,
                'result': 'agreed',
              },
              'black': {
                'username': 'Firouzja2003',
                'rating': 3280,
                'result': 'agreed',
              },
            },
          ],
        }),
        200,
      );
    }

    return http.Response('Not found', 404);
  });
}

void main() {
  late AppDatabase db;
  late bool dbClosed;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dbClosed = false;
    addTearDown(() async {
      if (!dbClosed) {
        dbClosed = true;
        await db.close();
      }
    });
  });

  /// Runs [body] inside a `testWidgets` callback and guarantees the widget tree
  /// is unmounted, Drift's `StreamQueryStore` timers are flushed, and [db] is
  /// closed inside `FakeAsync` even if an assertion fails.
  Future<void> runWithCleanup(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    try {
      await body();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
      if (!dbClosed) {
        dbClosed = true;
        await db.close();
      }
    }
  }

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        chessComApiClientProvider.overrideWithValue(
          ChessComApiClient(
            httpClient: _createMockHttpClient(),
            sendUserAgentHeader: true,
          ),
        ),
      ],
      child: const ChessAnalyzerApp(),
    );
  }

  group('HomeScreen', () {
    testWidgets('renders empty state, validates empty input, and syncs games',
        (tester) async {
      await runWithCleanup(tester, () async {
        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Chess Analyzer'), findsOneWidget);
        expect(find.text('Offline-First Chess Review'), findsOneWidget);

        // Tapping Sync with empty username displays error banner.
        await tester.tap(find.byKey(const Key('sync_button')));
        await tester.pumpAndSettle();
        expect(find.text('Please enter a Chess.com username.'), findsOneWidget);

        // Dismiss error banner.
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Please enter a Chess.com username.'), findsNothing);

        // Enter username and sync latest 2 archives.
        await tester.enterText(
            find.byKey(const Key('username_input')), 'hikaru');
        await tester.tap(find.byKey(const Key('sync_button')));
        await tester.pumpAndSettle();

        expect(find.text('2 games'), findsOneWidget);
        expect(find.text('WIN'), findsOneWidget);
        expect(find.text('LOSS'), findsOneWidget);
        expect(find.text('Blitz'), findsOneWidget);
        expect(find.text('Rapid'), findsOneWidget);
        expect(find.text('B90 · Sicilian Defense Najdorf Variation'),
            findsOneWidget);
        expect(find.text('Pending'), findsNWidgets(2));
        await tester.scrollUntilVisible(
          find.byKey(const Key('load_older_button')),
          200,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.byKey(const Key('load_older_button')), findsOneWidget);

        // Tap "Load Older" to fetch the 3rd archive.
        await tester.tap(find.byKey(const Key('load_older_button')));
        await tester.pumpAndSettle();

        expect(find.text('3 games'), findsOneWidget);
        expect(find.text('DRAW'), findsOneWidget);
        expect(find.text('Bullet'), findsOneWidget);
        expect(find.byKey(const Key('load_older_button')), findsNothing);
      });
    });

    testWidgets('shows API error banner when player is not found',
        (tester) async {
      await runWithCleanup(tester, () async {
        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('username_input')),
          'unknownplayer',
        );
        await tester.tap(find.byKey(const Key('sync_button')));
        await tester.pumpAndSettle();

        expect(
          find.text('Player or archive not found on Chess.com.'),
          findsOneWidget,
        );
      });
    });

    testWidgets('displays analyzed accuracy and status badges on game cards',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/777',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Carlsen',
            whiteRating: 3300,
            blackRating: 3320,
            result: '1-0',
            timeControl: '86400',
            timeClass: 'daily',
            playedAt: 1732500000,
            pgn: '1. e4 e5 1-0',
          ),
        ]);
        final stored = (await db.getGamesForUser('hikaru')).single;
        await db.saveGameAnalysis(
          gameId: stored.id,
          whiteAccuracy: 94.2,
          blackAccuracy: 88.6,
          moveEntries: const [],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
              chessComApiClientProvider.overrideWithValue(
                ChessComApiClient(
                  httpClient: _createMockHttpClient(),
                  sendUserAgentHeader: true,
                ),
              ),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Daily'), findsOneWidget);
        expect(find.text('Analyzed'), findsOneWidget);
        expect(find.text('94.2%'), findsOneWidget);
        expect(find.text('88.6%'), findsOneWidget);
        // Duplicate accuracy summary pill was removed since per-player accuracy is shown.
        expect(find.text('W: 94% · B: 89%'), findsNothing);
        expect(find.byKey(Key('review_game_${stored.id}')), findsOneWidget);
        expect(find.byKey(Key('delete_game_${stored.id}')), findsOneWidget);
        expect(find.text('Standard Chess'), findsOneWidget);
      });
    });

    testWidgets(
        'triggers Analyze button, shows progress banner, and updates card on completion',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/888',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Carlsen',
            whiteRating: 3300,
            blackRating: 3320,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500000,
            pgn: '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0',
          ),
        ]);
        final stored = (await db.getGamesForUser('hikaru')).single;
        final engine = _GatedTestEngine();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
              ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
              pgnParseRunnerProvider.overrideWithValue(
                (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
              ),
              chessEngineProvider.overrideWithValue(engine),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(Key('analyze_game_${stored.id}')), findsOneWidget);
        expect(find.text('Analyze'), findsOneWidget);

        await tester.tap(find.byKey(Key('analyze_game_${stored.id}')));
        await tester.pump();
        await engine.firstEvalStarted.future;
        await tester.pump();

        // Progress banner and Cancel button should be visible while running.
        expect(
            find.byKey(const Key('analysis_progress_banner')), findsOneWidget);
        expect(
            find.byKey(const Key('cancel_analysis_button')), findsOneWidget);
        expect(find.textContaining('Analyzing ply'), findsOneWidget);

        // Release engine gate so analysis finishes and persists to SQLite.
        engine.release();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('analysis_progress_banner')), findsNothing);
        expect(find.text('Analyzed'), findsOneWidget);
        expect(find.byKey(Key('review_game_${stored.id}')), findsOneWidget);
      });
    });

    testWidgets('cancels active analysis when Cancel button is tapped',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/999',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Carlsen',
            whiteRating: 3300,
            blackRating: 3320,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500000,
            pgn: '1. e4 e5 2. Nf3 Nc6 1-0',
          ),
        ]);
        final stored = (await db.getGamesForUser('hikaru')).single;
        final engine = _GatedTestEngine();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
              ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
              pgnParseRunnerProvider.overrideWithValue(
                (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
              ),
              chessEngineProvider.overrideWithValue(engine),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('analyze_game_${stored.id}')));
        await tester.pump();
        await engine.firstEvalStarted.future;
        await tester.pump();

        expect(
            find.byKey(const Key('cancel_analysis_button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('cancel_analysis_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('analysis_progress_banner')), findsNothing);
        expect(find.text('Pending'), findsOneWidget);
        expect(find.byKey(Key('analyze_game_${stored.id}')), findsOneWidget);
      });
    });

    testWidgets(
        'restores last_username offline on startup, supports delete with confirmation, and enforces >=48dp touch targets',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.setLastUsername('hikaru');
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/del1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Nepo',
            whiteRating: 3300,
            blackRating: 3250,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500000,
            pgn: '1. e4 e5 1-0',
          ),
        ]);
        final stored = (await db.getGamesForUser('hikaru')).single;

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // Offline startup auto-restores 'hikaru' and shows locally cached game.
        expect(find.text('1 game'), findsOneWidget);
        expect(find.text('Nepo'), findsOneWidget);

        // Verify >= 48dp touch targets on Sync, Analyze, and Delete buttons.
        final syncSize = tester.getSize(find.byKey(const Key('sync_button')));
        expect(syncSize.width, greaterThanOrEqualTo(48));
        expect(syncSize.height, greaterThanOrEqualTo(48));

        final analyzeSize =
            tester.getSize(find.byKey(Key('analyze_game_${stored.id}')));
        expect(analyzeSize.width, greaterThanOrEqualTo(48));
        expect(analyzeSize.height, greaterThanOrEqualTo(48));

        final deleteSize =
            tester.getSize(find.byKey(Key('delete_game_${stored.id}')));
        expect(deleteSize.width, greaterThanOrEqualTo(48));
        expect(deleteSize.height, greaterThanOrEqualTo(48));

        // Trigger delete -> Cancel keeps the game.
        await tester.tap(find.byKey(Key('delete_game_${stored.id}')));
        await tester.pumpAndSettle();
        expect(find.text('Delete Game?'), findsOneWidget);
        await tester.tap(find.byKey(const Key('cancel_delete_button')));
        await tester.pumpAndSettle();
        expect(find.text('Nepo'), findsOneWidget);

        // Trigger delete -> Confirm removes the game from SQLite and UI.
        await tester.tap(find.byKey(Key('delete_game_${stored.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();
        expect(find.text('Nepo'), findsNothing);
        expect(await db.getGamesForUser('hikaru'), isEmpty);
      });
    });

    testWidgets('tapping a pending game card starts analysis when idle',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/tap1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Carlsen',
            whiteRating: 3300,
            blackRating: 3320,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500000,
            pgn: '1. e4 e5 1-0',
          ),
        ]);
        final stored = (await db.getGamesForUser('hikaru')).single;
        final engine = _GatedTestEngine();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
              ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
              pgnParseRunnerProvider.overrideWithValue(
                (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
              ),
              chessEngineProvider.overrideWithValue(engine),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('game_card_${stored.id}')));
        await tester.pump();
        await engine.firstEvalStarted.future;
        await tester.pump();

        expect(
            find.byKey(const Key('analysis_progress_banner')), findsOneWidget);
        engine.release();
        await tester.pumpAndSettle();
        expect(find.text('Analyzed'), findsOneWidget);
      });
    });

    testWidgets('shows and dismisses analysis error banner when engine fails',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/fail1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Carlsen',
            whiteRating: 3300,
            blackRating: 3320,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500000,
            pgn: '1. e4 e5 1-0',
          ),
        ]);
        final stored = (await db.getGamesForUser('hikaru')).single;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
              ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
              pgnParseRunnerProvider.overrideWithValue(
                (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
              ),
              chessEngineProvider.overrideWithValue(_FailingTestEngine()),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('analyze_game_${stored.id}')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('analysis_error_banner')), findsOneWidget);
        expect(find.textContaining('Engine failure'), findsOneWidget);

        await tester.tap(find.byKey(const Key('dismiss_feedback_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('analysis_error_banner')), findsNothing);
      });
    });

    testWidgets(
        'Batch Review button opens picker sheet, supports presets & custom input, shows Game X of Y progress banner, and skips done games',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/batch1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp1',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500100,
            pgn: '1. e4 e5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/batch2',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp2',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500200,
            pgn: '1. d4 d5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/batch3',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp3',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500300,
            pgn: '1. c4 e5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/batch4',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp4',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500400,
            pgn: '1. Nf3 d5 1-0',
          ),
        ]);

        final seeded = await db.getGamesForUser('hikaru');
        // Mark the newest game (playedAt 400) as already reviewed ('done').
        await db.updateAnalysisStatus(seeded.first.id, 'done');

        final engine = _GatedTestEngine();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
              ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
              pgnParseRunnerProvider.overrideWithValue(
                (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
              ),
              chessEngineProvider.overrideWithValue(engine),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Batch Review button visible with 3 unreviewed games and >= 48dp height.
        final batchBtn = find.byKey(const Key('batch_review_button'));
        expect(batchBtn, findsOneWidget);
        expect(find.text('Batch Review (3)'), findsOneWidget);
        final batchBtnSize = tester.getSize(batchBtn);
        expect(batchBtnSize.height, greaterThanOrEqualTo(48));

        // Open sheet.
        await tester.tap(batchBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('batch_review_sheet')), findsOneWidget);
        expect(find.text('Review Unreviewed Games'), findsOneWidget);
        expect(
          find.text(
            '3 unreviewed games available (already reviewed games are skipped)',
          ),
          findsOneWidget,
        );

        // Preset chips 3, 5, 10, 20 are rendered.
        expect(find.byKey(const Key('batch_preset_3')), findsOneWidget);
        expect(find.byKey(const Key('batch_preset_5')), findsOneWidget);
        expect(find.byKey(const Key('batch_preset_10')), findsOneWidget);
        expect(find.byKey(const Key('batch_preset_20')), findsOneWidget);

        // Tap preset 5 -> clamped to 3 available.
        await tester.tap(find.byKey(const Key('batch_preset_5')));
        await tester.pumpAndSettle();
        expect(find.text('Review Last 3 Games'), findsOneWidget);

        // Enter invalid 0 -> CTA disabled.
        await tester.enterText(find.byKey(const Key('batch_count_input')), '0');
        await tester.pumpAndSettle();
        final disabledCta = tester.widget<FilledButton>(
          find.byKey(const Key('start_batch_review_button')),
        );
        expect(disabledCta.onPressed, isNull);

        // Enter custom count 2 -> CTA adapts to "Review Last 2 Games".
        await tester.enterText(find.byKey(const Key('batch_count_input')), '2');
        await tester.pumpAndSettle();
        expect(find.text('Review Last 2 Games'), findsOneWidget);

        // Start batch review.
        await tester.tap(find.byKey(const Key('start_batch_review_button')));
        await tester.pump();
        await engine.firstEvalStarted.future;
        await tester.pump();

        // Queue progress banner shows "Batch Review · Game 1 of 2" and ply progress.
        expect(
          find.byKey(const Key('analysis_progress_banner')),
          findsOneWidget,
        );
        expect(find.text('Batch Review · Game 1 of 2'), findsOneWidget);
        expect(find.textContaining('Analyzing ply'), findsOneWidget);

        // Release engine to finish both queued games.
        engine.release();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('analysis_progress_banner')), findsNothing);
        // Now 3 of 4 games are done (the original done + 2 newly analyzed), 1 remains unreviewed.
        expect(find.text('Batch Review (1)'), findsOneWidget);
        final after = await db.getGamesForUser('hikaru');
        expect(after.where((g) => g.analysisStatus == 'done').length, 3);
        expect(after.where((g) => g.analysisStatus == 'pending').length, 1);
      });
    });

    testWidgets(
        'Batch Review disables button when all games are reviewed and cancels mid-batch cleanly',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/bc1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp1',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500100,
            pgn: '1. e4 e5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/bc2',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp2',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500200,
            pgn: '1. d4 d5 1-0',
          ),
        ]);

        final engine = _GatedTestEngine();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
              ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
              pgnParseRunnerProvider.overrideWithValue(
                (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
              ),
              chessEngineProvider.overrideWithValue(engine),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Start a 2-game batch and cancel mid-batch.
        await tester.tap(find.byKey(const Key('batch_review_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('start_batch_review_button')));
        await tester.pump();
        await engine.firstEvalStarted.future;
        await tester.pump();

        expect(find.text('Batch Review · Game 1 of 2'), findsOneWidget);
        await tester.tap(find.byKey(const Key('cancel_analysis_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('analysis_progress_banner')), findsNothing);
        final afterCancel = await db.getGamesForUser('hikaru');
        expect(afterCancel.every((g) => g.analysisStatus == 'pending'), isTrue);

        // Mark all games as done -> Batch Review button disables cleanly.
        for (final g in afterCancel) {
          await db.updateAnalysisStatus(g.id, 'done');
        }
        await tester.pumpAndSettle();

        final disabledBtn = tester.widget<FilledButton>(
          find.byKey(const Key('batch_review_button')),
        );
        expect(disabledBtn.onPressed, isNull);
        expect(find.text('All 2 games reviewed'), findsOneWidget);
      });
    });

    testWidgets(
        'Batch Review speed picker passes Fast and Deep presets to engine and displays active speed badge in progress banner',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/sp1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp1',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500100,
            pgn: '1. e4 e5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/sp2',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp2',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500200,
            pgn: '1. d4 d5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/sp3',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp3',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500300,
            pgn: '1. c4 e5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/sp4',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp4',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500400,
            pgn: '1. Nf3 d5 1-0',
          ),
        ]);

        final engine = _GatedTestEngine();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
              ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
              pgnParseRunnerProvider.overrideWithValue(
                (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
              ),
              chessEngineProvider.overrideWithValue(engine),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 1) Open sheet, verify all 3 speed presets & subtitles, select Fast for 2 games.
        await tester.tap(find.byKey(const Key('batch_review_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('batch_speed_fast')), findsOneWidget);
        expect(find.byKey(const Key('batch_speed_balanced')), findsOneWidget);
        expect(find.byKey(const Key('batch_speed_deep')), findsOneWidget);
        expect(find.text('Depth 12 · 100ms'), findsOneWidget);
        expect(find.text('Depth 15 · 250ms'), findsOneWidget);
        expect(find.text('Depth 18 · 500ms'), findsOneWidget);

        await tester.enterText(find.byKey(const Key('batch_count_input')), '2');
        await tester.tap(find.byKey(const Key('batch_speed_fast')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('start_batch_review_button')));
        await tester.pump();
        await engine.firstEvalStarted.future;
        await tester.pump();

        expect(find.byKey(const Key('analysis_speed_badge')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('analysis_speed_badge')),
            matching: find.text('Fast'),
          ),
          findsOneWidget,
        );
        expect(engine.recordedBudgets.first, (depth: 12, movetimeMs: 100));

        engine.release();
        await tester.pumpAndSettle();

        // 2) Open sheet again for remaining 2 games, select Deep.
        engine.resetGate();
        await tester.tap(find.byKey(const Key('batch_review_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('batch_speed_deep')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('start_batch_review_button')));
        await tester.pump();
        await engine.firstEvalStarted.future;
        await tester.pump();

        expect(find.byKey(const Key('analysis_speed_badge')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('analysis_speed_badge')),
            matching: find.text('Deep'),
          ),
          findsOneWidget,
        );
        expect(engine.recordedBudgets.last, (depth: 18, movetimeMs: 500));

        engine.release();
        await tester.pumpAndSettle();
      });
    });

    testWidgets(
        'adapts navigation to NavigationRail on wide screens (>=840px) and renders 2-column game grid (>=760px)',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/wide1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Opp1',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500100,
            pgn: '1. e4 e5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/wide2',
            username: 'hikaru',
            userColor: 'black',
            whitePlayer: 'Opp2',
            blackPlayer: 'Hikaru',
            whiteRating: 3210,
            blackRating: 3305,
            result: '0-1',
            timeControl: '600',
            timeClass: 'rapid',
            playedAt: 1732500200,
            pgn: '1. d4 d5 0-1',
          ),
        ]);

        // Verify dark TextTheme roles are configured.
        final theme = ChessAnalyzerApp.buildDarkTheme();
        expect(theme.textTheme.headlineSmall?.fontSize, 24);
        expect(theme.textTheme.titleLarge?.fontSize, 20);
        expect(theme.textTheme.titleMedium?.fontSize, 16);
        expect(theme.textTheme.bodyMedium?.fontSize, 14);
        expect(theme.textTheme.bodySmall?.fontSize, 12);
        expect(theme.textTheme.labelSmall?.fontSize, 11);

        // Wide desktop viewport (1024x800): NavigationRail + 2-column grid.
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1024, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('main_navigation_rail')), findsOneWidget);
        expect(find.byKey(const Key('main_navigation_bar')), findsNothing);
        expect(find.byIcon(Icons.sports_esports_outlined), findsNothing);
        expect(find.byKey(const Key('game_grid_row_0')), findsOneWidget);

        // Narrow mobile viewport (390x844): NavigationBar + single-column list.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('main_navigation_bar')), findsOneWidget);
        expect(find.byKey(const Key('main_navigation_rail')), findsNothing);
        expect(find.byKey(const Key('game_grid_row_0')), findsNothing);
      });
    });

    testWidgets(
        'hides inline username bar when activeUsername is set, opens AccountSheet from AppBar pill, and switches account cleanly',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.setLastUsername('hikaru');
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/acc1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'Nepo',
            whiteRating: 3300,
            blackRating: 3250,
            result: '0-1',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500000,
            pgn: '1. e4 e5 0-1',
          ),
        ]);
        final stored = (await db.getGamesForUser('hikaru')).single;
        await db.saveGameAnalysis(
          gameId: stored.id,
          whiteAccuracy: 68.4,
          blackAccuracy: 91.2,
          moveEntries: const [],
        );

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // Active user shows AppBar account pill + Sync and hides inline input.
        expect(find.byKey(const Key('username_input')), findsNothing);
        final pillFinder = find.byKey(const Key('home_account_pill'));
        expect(pillFinder, findsOneWidget);
        expect(tester.getSize(pillFinder).height, greaterThanOrEqualTo(44));

        // Verify LOSS pill uses high-contrast errorText and accuracy polarity.
        final lossText = tester.widget<Text>(find.text('LOSS'));
        expect(lossText.style?.color, AppPalette.dark.errorText);
        final lowAccText = tester.widget<Text>(find.text('68.4%'));
        expect(lowAccText.style?.color, AppPalette.dark.errorText);
        final highAccText = tester.widget<Text>(find.text('91.2%'));
        expect(highAccText.style?.color, AppPalette.dark.emeraldLight);

        // Tap AppBar pill -> opens clean AccountSheet (no SQLite/app_settings).
        await tester.tap(pillFinder);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('account_sheet')), findsOneWidget);
        expect(find.text('Chess.com Account'), findsOneWidget);
        expect(find.text('Connected: hikaru'), findsOneWidget);
        expect(find.textContaining('SQLite'), findsNothing);
        expect(find.textContaining('app_settings'), findsNothing);

        final switchBtn = find.byKey(const Key('account_sheet_switch_button'));
        expect(tester.getSize(switchBtn).height, greaterThanOrEqualTo(44));

        // Enter new username and tap Switch -> syncs MagnusCarlsen's games.
        await tester.enterText(
          find.byKey(const Key('account_sheet_username_input')),
          'magnuscarlsen',
        );
        await tester.pumpAndSettle();
        await tester.tap(switchBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('account_sheet')), findsNothing);
        expect(find.text('Alireza'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('home_account_pill')),
            matching: find.text('magnuscarlsen'),
          ),
          findsOneWidget,
        );
      });
    });

    testWidgets(
        'equalizes 2-column wide grid card heights with IntrinsicHeight',
        (tester) async {
      await runWithCleanup(tester, () async {
        await db.insertGamesIgnoreDuplicates([
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/eq1',
            username: 'hikaru',
            userColor: 'white',
            whitePlayer: 'Hikaru',
            blackPlayer: 'OppShort',
            whiteRating: 3300,
            blackRating: 3200,
            result: '1-0',
            timeControl: '180',
            timeClass: 'blitz',
            playedAt: 1732500200,
            pgn: '1. e4 e5 1-0',
          ),
          GamesCompanion.insert(
            chesscomUrl: 'https://www.chess.com/game/live/eq2',
            username: 'hikaru',
            userColor: 'black',
            whitePlayer: 'OppAnalyzed',
            blackPlayer: 'Hikaru',
            whiteRating: 3210,
            blackRating: 3305,
            result: '0-1',
            timeControl: '600',
            timeClass: 'rapid',
            playedAt: 1732500100,
            pgn: '1. d4 d5 0-1',
          ),
        ]);
        final games = await db.getGamesForUser('hikaru');
        await db.saveGameAnalysis(
          gameId: games.last.id,
          whiteAccuracy: 72.0,
          blackAccuracy: 94.5,
          moveEntries: const [],
        );

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1024, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activeUsernameProvider.overrideWith((ref) => 'hikaru'),
            ],
            child: const ChessAnalyzerApp(),
          ),
        );
        await tester.pumpAndSettle();

        final rowFinder = find.byKey(const Key('game_grid_row_0'));
        expect(rowFinder, findsOneWidget);
        expect(
          find.descendant(
            of: rowFinder,
            matching: find.byType(IntrinsicHeight),
          ),
          findsOneWidget,
        );

        final leftHeight = tester
            .getSize(find.byKey(Key('game_card_${games.first.id}')))
            .height;
        final rightHeight = tester
            .getSize(find.byKey(Key('game_card_${games.last.id}')))
            .height;
        expect(leftHeight, closeTo(rightHeight, 0.5));
      });
    });
  });
}

class _GatedTestEngine implements ChessEngine {
  Completer<void> firstEvalStarted = Completer<void>();
  Completer<void>? _activeWaiter;
  bool _released = false;
  bool _cancelled = false;
  final List<({int depth, int movetimeMs})> recordedBudgets =
      <({int depth, int movetimeMs})>[];

  void resetGate() {
    firstEvalStarted = Completer<void>();
    _released = false;
    _cancelled = false;
  }

  void release() {
    _released = true;
    final waiter = _activeWaiter;
    _activeWaiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    recordedBudgets.add((depth: depth, movetimeMs: movetimeMs));
    _cancelled = false;
    if (!firstEvalStarted.isCompleted) {
      firstEvalStarted.complete();
    }
    if (!_released) {
      final waiter = Completer<void>();
      _activeWaiter = waiter;
      await waiter.future;
      _activeWaiter = null;
    }
    if (_cancelled) {
      throw const EngineCancelledException();
    }
    return const EngineEval(
      bestMoveUci: 'e2e4',
      primary: EngineLine(rank: 1, cpWhite: 30, pvUci: ['e2e4', 'e7e5']),
      secondary: EngineLine(rank: 2, cpWhite: 15, pvUci: ['d2d4', 'd7d5']),
    );
  }

  @override
  void cancelCurrent() {
    _cancelled = true;
    final waiter = _activeWaiter;
    _activeWaiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.completeError(const EngineCancelledException());
    }
  }

  @override
  Future<void> dispose() async {}
}

class _FailingTestEngine implements ChessEngine {
  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    throw StateError('Engine failure');
  }

  @override
  void cancelCurrent() {}

  @override
  Future<void> dispose() async {}
}
