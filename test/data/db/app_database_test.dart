import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

GamesCompanion _sampleGame({
  required String url,
  String username = 'hikaru',
  String userColor = 'white',
  String whitePlayer = 'Hikaru',
  String blackPlayer = 'MagnusCarlsen',
  int whiteRating = 3200,
  int blackRating = 3210,
  String result = '1-0',
  String timeControl = '180',
  String timeClass = 'blitz',
  String? openingName = 'Sicilian Defense',
  String? ecoCode = 'B20',
  required int playedAt,
  String pgn = '[Event "Live Chess"]\n1. e4 c5 1-0',
}) {
  return GamesCompanion.insert(
    chesscomUrl: url,
    username: username,
    userColor: userColor,
    whitePlayer: whitePlayer,
    blackPlayer: blackPlayer,
    whiteRating: whiteRating,
    blackRating: blackRating,
    result: result,
    timeControl: timeControl,
    timeClass: timeClass,
    openingName: Value(openingName),
    ecoCode: Value(ecoCode),
    playedAt: playedAt,
    pgn: pgn,
  );
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('AppDatabase', () {
    test('insertGamesIgnoreDuplicates inserts new games and skips duplicates',
        () async {
      expect(await db.insertGamesIgnoreDuplicates(const []), 0);

      final firstInsert = await db.insertGamesIgnoreDuplicates([
        _sampleGame(url: 'https://www.chess.com/game/live/1', playedAt: 1000),
        _sampleGame(url: 'https://www.chess.com/game/live/2', playedAt: 2000),
      ]);
      expect(firstInsert, 2);

      // Re-inserting one duplicate + one new game should only insert 1.
      final secondInsert = await db.insertGamesIgnoreDuplicates([
        _sampleGame(url: 'https://www.chess.com/game/live/2', playedAt: 2000),
        _sampleGame(url: 'https://www.chess.com/game/live/3', playedAt: 3000),
      ]);
      expect(secondInsert, 1);

      final games = await db.getGamesForUser('HIKARU');
      expect(games.length, 3);
      expect(
        games.map((g) => g.playedAt).toList(),
        [3000, 2000, 1000],
      );
      expect(games.first.analysisStatus, 'pending');
    });

    test('watchGamesForUser streams updates scoped to lowercased username',
        () async {
      final stream = db.watchGamesForUser('Hikaru');

      final futureEmissions = expectLater(
        stream,
        emitsInOrder([
          isEmpty,
          hasLength(1),
          hasLength(2),
        ]),
      );

      await pumpEventQueue();
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(
          url: 'https://www.chess.com/game/live/10',
          username: 'hikaru',
          playedAt: 100,
        ),
        _sampleGame(
          url: 'https://www.chess.com/game/live/99',
          username: 'otheruser',
          playedAt: 150,
        ),
      ]);

      await pumpEventQueue();
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(
          url: 'https://www.chess.com/game/live/11',
          username: 'hikaru',
          playedAt: 200,
        ),
      ]);

      await futureEmissions;
    });

    test('updateAnalysisStatus updates status for target game', () async {
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(url: 'https://www.chess.com/game/live/20', playedAt: 500),
      ]);
      final game = (await db.getGamesForUser('hikaru')).single;
      expect(game.analysisStatus, 'pending');

      await db.updateAnalysisStatus(game.id, 'running');
      final runningGame = (await db.getGamesForUser('hikaru')).single;
      expect(runningGame.analysisStatus, 'running');

      await db.updateAnalysisStatus(game.id, 'failed');
      final failedGame = (await db.getGamesForUser('hikaru')).single;
      expect(failedGame.analysisStatus, 'failed');
    });

    test('saveGameAnalysis stores moves in ply order and replaces on re-save',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(url: 'https://www.chess.com/game/live/30', playedAt: 600),
      ]);
      final game = (await db.getGamesForUser('hikaru')).single;

      await db.saveGameAnalysis(
        gameId: game.id,
        whiteAccuracy: 92.4,
        blackAccuracy: 87.1,
        moveEntries: [
          MovesCompanion.insert(
            gameId: game.id,
            ply: 2,
            fenBefore: 'fen2_before',
            fenAfter: 'fen2_after',
            uciMove: 'c7c5',
            sanMove: 'c5',
            bestMoveUci: const Value('e7e5'),
            bestMoveSan: const Value('e5'),
            cpEvalBefore: const Value(20),
            cpEvalAfter: const Value(35),
            winPctDrop: 1.2,
            moveAccuracy: 95.0,
            classification: 'good',
          ),
          MovesCompanion.insert(
            gameId: game.id,
            ply: 1,
            fenBefore: 'fen1_before',
            fenAfter: 'fen1_after',
            uciMove: 'e2e4',
            sanMove: 'e4',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            cpEvalBefore: const Value(15),
            cpEvalAfter: const Value(20),
            winPctDrop: 0.0,
            moveAccuracy: 100.0,
            classification: 'book',
            motifFactsJson: const Value('[]'),
          ),
        ],
      );

      final updated = (await db.getGamesForUser('hikaru')).single;
      expect(updated.analysisStatus, 'done');
      expect(updated.whiteAccuracy, closeTo(92.4, 0.001));
      expect(updated.blackAccuracy, closeTo(87.1, 0.001));

      final storedMoves = await db.getMovesForGame(game.id);
      expect(storedMoves.map((m) => m.ply).toList(), [1, 2]);
      expect(storedMoves.first.sanMove, 'e4');

      // Re-saving replaces old moves rather than duplicating them.
      await db.saveGameAnalysis(
        gameId: game.id,
        whiteAccuracy: 94.0,
        blackAccuracy: 88.5,
        moveEntries: [
          MovesCompanion.insert(
            gameId: game.id,
            ply: 1,
            fenBefore: 'fen1_before',
            fenAfter: 'fen1_after',
            uciMove: 'e2e4',
            sanMove: 'e4',
            winPctDrop: 0.0,
            moveAccuracy: 99.0,
            classification: 'best',
          ),
        ],
      );

      final replacedMoves = await db.getMovesForGame(game.id);
      expect(replacedMoves.length, 1);
      expect(replacedMoves.single.classification, 'best');
    });

    test('deleteGame cascades deletion to moves table', () async {
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(url: 'https://www.chess.com/game/live/40', playedAt: 700),
      ]);
      final game = (await db.getGamesForUser('hikaru')).single;

      await db.saveGameAnalysis(
        gameId: game.id,
        whiteAccuracy: 90.0,
        blackAccuracy: 85.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: game.id,
            ply: 1,
            fenBefore: 'start',
            fenAfter: 'after',
            uciMove: 'd2d4',
            sanMove: 'd4',
            winPctDrop: 0.0,
            moveAccuracy: 100.0,
            classification: 'best',
          ),
        ],
      );

      expect(await db.getMovesForGame(game.id), hasLength(1));

      final deletedRows = await db.deleteGame(game.id);
      expect(deletedRows, 1);
      expect(await db.getGamesForUser('hikaru'), isEmpty);
      expect(await db.getMovesForGame(game.id), isEmpty);
    });

    test('schema v2 creates secondary indexes idx_moves_game_ply and idx_games_user_played',
        () async {
      final indexRows = await db.customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND name IN ('idx_moves_game_ply', 'idx_games_user_played')",
      ).get();
      final indexNames = indexRows.map((r) => r.read<String>('name')).toSet();
      expect(
        indexNames,
        containsAll(['idx_moves_game_ply', 'idx_games_user_played']),
      );

      final planRows = await db.customSelect(
        "EXPLAIN QUERY PLAN SELECT * FROM games WHERE username = 'hikaru' ORDER BY played_at DESC",
      ).get();
      final planText = planRows.map((r) => r.data.values.join(' ')).join('\n');
      expect(planText, contains('idx_games_user_played'));
    });

    test('resetStaleRunningGames resets only running games back to pending',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(url: 'https://www.chess.com/game/live/51', playedAt: 100),
        _sampleGame(url: 'https://www.chess.com/game/live/52', playedAt: 200),
        _sampleGame(url: 'https://www.chess.com/game/live/53', playedAt: 300),
        _sampleGame(url: 'https://www.chess.com/game/live/54', playedAt: 400),
      ]);
      final all = await db.getGamesForUser('hikaru');
      await db.updateAnalysisStatus(all[0].id, 'running');
      await db.updateAnalysisStatus(all[1].id, 'done');
      await db.updateAnalysisStatus(all[2].id, 'failed');
      // all[3] remains 'pending'

      final resetCount = await db.resetStaleRunningGames();
      expect(resetCount, 1);

      final after = await db.getGamesForUser('hikaru');
      expect(after[0].analysisStatus, 'pending');
      expect(after[1].analysisStatus, 'done');
      expect(after[2].analysisStatus, 'failed');
      expect(after[3].analysisStatus, 'pending');
    });

    test('AppSettings persists and normalizes last_username across updates',
        () async {
      expect(await db.getLastUsername(), isNull);

      await db.setLastUsername('  Hikaru  ');
      expect(await db.getLastUsername(), 'hikaru');

      await db.setLastUsername('MagnusCarlsen');
      expect(await db.getLastUsername(), 'magnuscarlsen');

      await db.setSetting('custom_key', 'custom_val');
      expect(await db.getSetting('custom_key'), 'custom_val');
    });
  });
}
