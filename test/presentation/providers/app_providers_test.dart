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
  });
}

class _CountingTestEngine implements ChessEngine {
  int initializeCalls = 0;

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
