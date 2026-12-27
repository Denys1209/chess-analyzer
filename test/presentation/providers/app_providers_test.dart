import 'dart:async';
import 'dart:convert';

import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/data/remote/chesscom_api_client.dart';
import 'package:chess_analyzer/domain/coach/eco_book.dart';
import 'package:chess_analyzer/domain/engine/game_analyzer.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:chess_analyzer/domain/models/engine_eval.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('Riverpod providers lifecycle & race conditions', () {
    test('sessionBootstrapProvider restores persisted last_username offline',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.setLastUsername('Hikaru');

      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      expect(container.read(activeUsernameProvider), isEmpty);
      final restored = await container.read(sessionBootstrapProvider.future);
      expect(restored, 'hikaru');
      expect(container.read(activeUsernameProvider), 'hikaru');
    });

    test(
        'SyncController resets archive pagination offset when switching users and persists last_username',
        () async {
      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/player/alice/games/archives')) {
          return http.Response(
            jsonEncode({
              'archives': [
                'https://api.chess.com/pub/player/alice/games/2026/08',
                'https://api.chess.com/pub/player/alice/games/2026/09',
                'https://api.chess.com/pub/player/alice/games/2026/10',
                'https://api.chess.com/pub/player/alice/games/2026/11',
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/player/bob/games/archives')) {
          return http.Response(
            jsonEncode({
              'archives': [
                'https://api.chess.com/pub/player/bob/games/2026/11',
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'games': []}), 200);
      });

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          chessComApiClientProvider.overrideWithValue(
            ChessComApiClient(
              httpClient: mockClient,
              sendUserAgentHeader: true,
              retryDelay: (_) async {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final sync = container.read(syncControllerProvider.notifier);

      // Sync Alice (2 archives fetched out of 4), then load older (offset -> 4).
      await sync.syncLatest('alice', monthsToFetch: 2);
      expect(container.read(syncControllerProvider).nextArchiveOffset, 2);
      expect(container.read(syncControllerProvider).hasMoreArchives, isTrue);
      expect(await db.getLastUsername(), 'alice');

      await sync.loadOlder(monthsToFetch: 2);
      expect(container.read(syncControllerProvider).nextArchiveOffset, 4);
      expect(container.read(syncControllerProvider).hasMoreArchives, isFalse);

      // Switch to Bob (only 1 archive). Alice's offset=4 must NOT bleed over!
      await sync.syncLatest('bob', monthsToFetch: 2);
      final bobState = container.read(syncControllerProvider);
      expect(bobState.lastSyncedUsername, 'bob');
      expect(bobState.nextArchiveOffset, 1);
      expect(bobState.totalArchiveCount, 1);
      expect(bobState.hasMoreArchives, isFalse);
      expect(await db.getLastUsername(), 'bob');
    });

    test('SyncController guards state updates if disposed during async sync',
        () async {
      final gate = Completer<void>();
      final mockClient = MockClient((_) async {
        await gate.future;
        return http.Response(jsonEncode({'archives': []}), 200);
      });

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          chessComApiClientProvider.overrideWithValue(
            ChessComApiClient(
              httpClient: mockClient,
              sendUserAgentHeader: true,
            ),
          ),
        ],
      );

      final syncFuture =
          container.read(syncControllerProvider.notifier).syncLatest('hikaru');
      container.dispose();
      gate.complete();

      // Must complete cleanly without StateError from updating a disposed notifier.
      await expectLater(syncFuture, completes);
    });

    test(
        'AnalysisController prevents double-start race before ecoBookProvider resolves and invalidates gameMovesProvider',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/race1',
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
      final game = (await db.getGamesForUser('hikaru')).single;

      final ecoGate = Completer<EcoBook>();
      final engine = _CountingTestEngine();

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) => ecoGate.future),
          pgnParseRunnerProvider.overrideWithValue(
            (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
          ),
          chessEngineProvider.overrideWithValue(engine),
        ],
      );
      addTearDown(container.dispose);

      // Keep gameMovesProvider alive so we can observe invalidation after save.
      final sub = container.listen(gameMovesProvider(game.id), (_, __) {});
      addTearDown(sub.close);
      expect(await container.read(gameMovesProvider(game.id).future), isEmpty);

      final controller = container.read(analysisControllerProvider.notifier);

      // Trigger two concurrent analyzeGame calls BEFORE ecoGate completes!
      final firstCall = controller.analyzeGame(game);
      final secondCall = controller.analyzeGame(game);

      // Synchronous lock should have set initial progress immediately.
      expect(container.read(analysisControllerProvider).progress?.gameId,
          game.id);

      ecoGate.complete(EcoBook.empty());
      await Future.wait([firstCall, secondCall]);

      // Engine must only have been initialized ONCE (second call was blocked).
      expect(engine.initializeCalls, 1);

      // gameMovesProvider must have been invalidated and now return saved moves.
      final freshMoves =
          await container.read(gameMovesProvider(game.id).future);
      expect(freshMoves, isNotEmpty);
    });

    test(
        'SyncController out-of-order concurrent syncLatest does not let stale user overwrite last_username',
        () async {
      final aliceGate = Completer<void>();
      final bobGate = Completer<void>();

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/player/alice/games/archives')) {
          await aliceGate.future;
          return http.Response(jsonEncode({'archives': []}), 200);
        }
        if (path.endsWith('/player/bob/games/archives')) {
          await bobGate.future;
          return http.Response(jsonEncode({'archives': []}), 200);
        }
        return http.Response(jsonEncode({'games': []}), 200);
      });

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          chessComApiClientProvider.overrideWithValue(
            ChessComApiClient(
              httpClient: mockClient,
              sendUserAgentHeader: true,
              retryDelay: (_) async {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final sync = container.read(syncControllerProvider.notifier);

      // Start Alice first, then switch to Bob before Alice completes.
      final aliceFuture = sync.syncLatest('alice');
      final bobFuture = sync.syncLatest('bob');

      // Complete Bob FIRST, then let stale Alice finish afterward.
      bobGate.complete();
      await bobFuture;
      expect(await db.getLastUsername(), 'bob');
      expect(container.read(syncControllerProvider).lastSyncedUsername, 'bob');

      aliceGate.complete();
      await aliceFuture;

      // Stale Alice sync must NOT overwrite Bob's persisted last_username or state.
      expect(await db.getLastUsername(), 'bob');
      expect(container.read(syncControllerProvider).lastSyncedUsername, 'bob');
      expect(container.read(activeUsernameProvider), 'bob');
    });

    test(
        'AnalysisController surfaces unexpected engine errors in state and clears them via clearError',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/err1',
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
      final game = (await db.getGamesForUser('hikaru')).single;

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
          pgnParseRunnerProvider.overrideWithValue(
            (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
          ),
          chessEngineProvider.overrideWithValue(_ThrowingTestEngine()),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(analysisControllerProvider.notifier);
      await controller.analyzeGame(game);

      final afterError = container.read(analysisControllerProvider);
      expect(afterError.isBusy, isFalse);
      expect(afterError.progress, isNull);
      expect(afterError.errorMessage, contains('Stockfish crashed'));

      controller.clearError();
      expect(container.read(analysisControllerProvider).errorMessage, isNull);
    });

    test(
        'AnalysisController keeps busy lock during cancel-in-pending-init until teardown completes',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/cancel-init',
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
      final game = (await db.getGamesForUser('hikaru')).single;

      final ecoGate = Completer<EcoBook>();
      final engine = _CountingTestEngine();

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) => ecoGate.future),
          pgnParseRunnerProvider.overrideWithValue(
            (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
          ),
          chessEngineProvider.overrideWithValue(engine),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(analysisControllerProvider.notifier);
      final firstCall = controller.analyzeGame(game);

      // Cancel while still awaiting ecoBookProvider.future.
      controller.cancelAnalysis();

      final cancellingState = container.read(analysisControllerProvider);
      expect(cancellingState.progress, isNull);
      expect(cancellingState.isCancelling, isTrue);
      expect(cancellingState.isBusy, isTrue);

      // A second analyzeGame call during teardown must be rejected.
      final blockedCall = controller.analyzeGame(game);

      ecoGate.complete(EcoBook.empty());
      await Future.wait([firstCall, blockedCall]);

      final finalState = container.read(analysisControllerProvider);
      expect(finalState.isBusy, isFalse);
      expect(finalState.isCancelling, isFalse);
      expect(finalState.progress, isNull);
      expect(finalState.errorMessage, isNull);
      expect(engine.initializeCalls, 0);
    });

    test(
        'AnalysisController.analyzeLatestUnreviewed analyzes latest N unreviewed games sequentially, skips done games, and reports queue progress',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/b1',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp1',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 100,
          pgn: '1. e4 e5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/b2',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp2',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 200,
          pgn: '1. d4 d5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/b3',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp3',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 300,
          pgn: '1. c4 e5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/b4',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp4',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 400,
          pgn: '1. Nf3 d5 1-0',
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      final byPlayedAt = {for (final g in games) g.playedAt: g};
      // Mark newest game (400) as already 'done'; mark 300 as 'failed'.
      await db.updateAnalysisStatus(byPlayedAt[400]!.id, 'done');
      await db.updateAnalysisStatus(byPlayedAt[300]!.id, 'failed');

      final engine = _CountingTestEngine();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
          pgnParseRunnerProvider.overrideWithValue(
            (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
          ),
          chessEngineProvider.overrideWithValue(engine),
        ],
      );
      addTearDown(container.dispose);

      final observedStates = <AnalysisState>[];
      final sub = container.listen(
        analysisControllerProvider,
        (_, next) => observedStates.add(next),
      );
      addTearDown(sub.close);

      final controller = container.read(analysisControllerProvider.notifier);
      await controller.analyzeLatestUnreviewed(username: 'Hikaru', count: 2);

      // Should have analyzed playedAt=300 (failed) and playedAt=200 (pending),
      // skipped playedAt=400 (already done), and left playedAt=100 untouched.
      final after = await db.getGamesForUser('hikaru');
      final afterByPlayedAt = {for (final g in after) g.playedAt: g};
      expect(afterByPlayedAt[400]!.analysisStatus, 'done');
      expect(afterByPlayedAt[300]!.analysisStatus, 'done');
      expect(afterByPlayedAt[200]!.analysisStatus, 'done');
      expect(afterByPlayedAt[100]!.analysisStatus, 'pending');

      // Verify queueIndex/queueTotal/isBatchRunning transitions were reported.
      final batchStates =
          observedStates.where((s) => s.isBatchRunning).toList();
      expect(batchStates, isNotEmpty);
      expect(
        batchStates.any(
          (s) =>
              s.queueIndex == 1 &&
              s.queueTotal == 2 &&
              s.progress?.gameId == byPlayedAt[300]!.id,
        ),
        isTrue,
      );
      expect(
        batchStates.any(
          (s) =>
              s.queueIndex == 2 &&
              s.queueTotal == 2 &&
              s.progress?.gameId == byPlayedAt[200]!.id,
        ),
        isTrue,
      );

      // Final state must be clean.
      final finalState = container.read(analysisControllerProvider);
      expect(finalState.isBusy, isFalse);
      expect(finalState.isBatchRunning, isFalse);
      expect(finalState.queueIndex, isNull);
      expect(finalState.queueTotal, isNull);
      expect(finalState.errorMessage, isNull);

      // Verify gameMovesProvider returns freshly persisted moves for analyzed games.
      expect(
        await container.read(gameMovesProvider(byPlayedAt[300]!.id).future),
        isNotEmpty,
      );
      expect(
        await container.read(gameMovesProvider(byPlayedAt[200]!.id).future),
        isNotEmpty,
      );
      // Already-done game (400) was never touched by the engine.
      expect(
        await container.read(gameMovesProvider(byPlayedAt[400]!.id).future),
        isEmpty,
      );
    });

    test(
        'AnalysisController.cancelAnalysis mid-batch aborts active game and leaves remaining queued games pending',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/c1',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp1',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 100,
          pgn: '1. e4 e5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/c2',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp2',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 200,
          pgn: '1. d4 d5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/c3',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp3',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 300,
          pgn: '1. c4 e5 1-0',
        ),
      ]);

      final engine = _GatedBatchEngine();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
          pgnParseRunnerProvider.overrideWithValue(
            (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
          ),
          chessEngineProvider.overrideWithValue(engine),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(analysisControllerProvider.notifier);
      final batchFuture =
          controller.analyzeLatestUnreviewed(username: 'hikaru', count: 3);

      // Wait until the engine begins evaluating game #1, then cancel immediately.
      await engine.firstEvalStarted.future;
      expect(container.read(analysisControllerProvider).queueIndex, 1);
      expect(container.read(analysisControllerProvider).queueTotal, 3);

      controller.cancelAnalysis();
      await batchFuture;

      final after = await db.getGamesForUser('hikaru');
      expect(after.every((g) => g.analysisStatus == 'pending'), isTrue);

      final finalState = container.read(analysisControllerProvider);
      expect(finalState.isBusy, isFalse);
      expect(finalState.queueIndex, isNull);
      expect(finalState.queueTotal, isNull);
      expect(finalState.errorMessage, isNull);
    });

    test(
        'AnalysisController.analyzeBatch continues after a single game failure and surfaces error summary',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/f1',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp1',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 100,
          pgn: '1. e4 e5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/f2',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp2',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 200,
          pgn: '1. d4 d5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/f3',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp3',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 300,
          pgn: '1. c4 e5 1-0',
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      // games[0] is playedAt=300, games[1] is 200, games[2] is 100.
      // Fail on the 2nd game's initialization (initialize call #2).
      final engine = _FailOnSecondInitEngine();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
          pgnParseRunnerProvider.overrideWithValue(
            (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
          ),
          chessEngineProvider.overrideWithValue(engine),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(analysisControllerProvider.notifier);
      await controller.analyzeBatch(games);

      final after = await db.getGamesForUser('hikaru');
      final byPlayedAt = {for (final g in after) g.playedAt: g};
      expect(byPlayedAt[300]!.analysisStatus, 'done');
      expect(byPlayedAt[200]!.analysisStatus, 'failed');
      expect(byPlayedAt[100]!.analysisStatus, 'done');

      final finalState = container.read(analysisControllerProvider);
      expect(finalState.isBusy, isFalse);
      expect(finalState.queueIndex, isNull);
      expect(finalState.queueTotal, isNull);
      expect(finalState.errorMessage, contains('1 game failed'));
      expect(finalState.errorMessage, contains('Simulated game 2 crash'));
    });

    test(
        'AnalysisController.analyzeLatestUnreviewed passes Fast and Deep depth/movetime budgets and exposes speed state',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/speed1',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp1',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 100,
          pgn: '1. e4 e5 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/speed2',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Opp2',
          whiteRating: 3300,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 200,
          pgn: '1. d4 d5 1-0',
        ),
      ]);

      final engine = _CountingTestEngine();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
          pgnParseRunnerProvider.overrideWithValue(
            (pgn) async => GameAnalyzer.parsePgnMainline(pgn),
          ),
          chessEngineProvider.overrideWithValue(engine),
        ],
      );
      addTearDown(container.dispose);

      final observedSpeeds = <AnalysisSpeed?>[];
      final sub = container.listen(
        analysisControllerProvider,
        (_, next) => observedSpeeds.add(next.speed),
      );
      addTearDown(sub.close);

      final controller = container.read(analysisControllerProvider.notifier);

      // Run 1 game with AnalysisSpeed.fast (depth 12, movetime 100ms).
      await controller.analyzeLatestUnreviewed(
        username: 'hikaru',
        count: 1,
        speed: AnalysisSpeed.fast,
      );
      expect(engine.recordedBudgets, isNotEmpty);
      expect(
        engine.recordedBudgets.every((b) => b.depth == 12 && b.movetimeMs == 100),
        isTrue,
      );
      expect(observedSpeeds, contains(AnalysisSpeed.fast));
      expect(container.read(analysisControllerProvider).speed, isNull);

      // Run next game with AnalysisSpeed.deep (depth 18, movetime 500ms).
      engine.recordedBudgets.clear();
      observedSpeeds.clear();
      await controller.analyzeLatestUnreviewed(
        username: 'hikaru',
        count: 1,
        speed: AnalysisSpeed.deep,
      );
      expect(engine.recordedBudgets, isNotEmpty);
      expect(
        engine.recordedBudgets.every((b) => b.depth == 18 && b.movetimeMs == 500),
        isTrue,
      );
      expect(observedSpeeds, contains(AnalysisSpeed.deep));
      expect(container.read(analysisControllerProvider).speed, isNull);
    });
  });
}

class _GatedBatchEngine implements ChessEngine {
  final Completer<void> firstEvalStarted = Completer<void>();
  Completer<void>? _activeWaiter;
  bool _cancelled = false;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    _cancelled = false;
    if (!firstEvalStarted.isCompleted) {
      firstEvalStarted.complete();
    }
    final waiter = Completer<void>();
    _activeWaiter = waiter;
    await waiter.future;
    _activeWaiter = null;
    if (_cancelled) {
      throw const EngineCancelledException();
    }
    return const EngineEval(
      bestMoveUci: 'e2e4',
      primary: EngineLine(rank: 1, cpWhite: 20, pvUci: ['e2e4', 'e7e5']),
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

class _FailOnSecondInitEngine implements ChessEngine {
  int _initCount = 0;

  @override
  Future<void> initialize() async {
    _initCount++;
    if (_initCount == 2) {
      throw StateError('Simulated game 2 crash');
    }
  }

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    return const EngineEval(
      bestMoveUci: 'e2e4',
      primary: EngineLine(rank: 1, cpWhite: 20, pvUci: ['e2e4', 'e7e5']),
      secondary: EngineLine(rank: 2, cpWhite: 10, pvUci: ['d2d4', 'd7d5']),
    );
  }

  @override
  void cancelCurrent() {}

  @override
  Future<void> dispose() async {}
}

class _CountingTestEngine implements ChessEngine {
  int initializeCalls = 0;
  final List<({int depth, int movetimeMs})> recordedBudgets =
      <({int depth, int movetimeMs})>[];

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    recordedBudgets.add((depth: depth, movetimeMs: movetimeMs));
    return const EngineEval(
      bestMoveUci: 'e2e4',
      primary: EngineLine(rank: 1, cpWhite: 25, pvUci: ['e2e4', 'e7e5']),
      secondary: EngineLine(rank: 2, cpWhite: 10, pvUci: ['d2d4', 'd7d5']),
    );
  }

  @override
  void cancelCurrent() {}

  @override
  Future<void> dispose() async {}
}

class _ThrowingTestEngine implements ChessEngine {
  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    throw StateError('Stockfish crashed');
  }

  @override
  void cancelCurrent() {}

  @override
  Future<void> dispose() async {}
}
