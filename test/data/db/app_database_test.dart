import 'dart:io';

import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3;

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

    test(
        'migrates schema v1 -> v2 creating app_settings, secondary indexes, and resetting stale running games',
        () async {
      final tempDir =
          Directory.systemTemp.createTempSync('chess_analyzer_v1_v2_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final dbFile = File(p.join(tempDir.path, 'legacy_v1.sqlite'));
      final rawDb = sqlite3.sqlite3.open(dbFile.path);
      try {
        // Seed a schema v1 database (games + moves only, no app_settings, no secondary indexes).
        rawDb.execute('PRAGMA user_version = 1;');
        rawDb.execute('''
          CREATE TABLE games (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            chesscom_url TEXT NOT NULL UNIQUE,
            username TEXT NOT NULL,
            user_color TEXT NOT NULL,
            white_player TEXT NOT NULL,
            black_player TEXT NOT NULL,
            white_rating INTEGER NOT NULL,
            black_rating INTEGER NOT NULL,
            result TEXT NOT NULL,
            time_control TEXT NOT NULL,
            time_class TEXT NOT NULL,
            opening_name TEXT NULL,
            eco_code TEXT NULL,
            played_at INTEGER NOT NULL,
            pgn TEXT NOT NULL,
            analysis_status TEXT NOT NULL DEFAULT 'pending',
            white_accuracy REAL NULL,
            black_accuracy REAL NULL
          );
        ''');
        rawDb.execute('''
          CREATE TABLE moves (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            game_id INTEGER NOT NULL REFERENCES games (id) ON DELETE CASCADE,
            ply INTEGER NOT NULL,
            fen_before TEXT NOT NULL,
            fen_after TEXT NOT NULL,
            uci_move TEXT NOT NULL,
            san_move TEXT NOT NULL,
            best_move_uci TEXT NULL,
            best_move_san TEXT NULL,
            cp_eval_before INTEGER NULL,
            mate_eval_before INTEGER NULL,
            cp_eval_after INTEGER NULL,
            mate_eval_after INTEGER NULL,
            second_best_cp INTEGER NULL,
            second_best_mate INTEGER NULL,
            best_pv_uci TEXT NULL,
            refutation_pv_uci TEXT NULL,
            win_pct_drop REAL NOT NULL,
            move_accuracy REAL NOT NULL,
            classification TEXT NOT NULL,
            motif_facts_json TEXT NULL
          );
        ''');
        rawDb.execute('''
          INSERT INTO games (
            chesscom_url, username, user_color, white_player, black_player,
            white_rating, black_rating, result, time_control, time_class,
            played_at, pgn, analysis_status
          ) VALUES
            ('https://www.chess.com/game/live/v1-running', 'hikaru', 'white',
             'Hikaru', 'Carlsen', 3300, 3320, '1-0', '180', 'blitz',
             1700000100, '1. e4 e5 1-0', 'running'),
            ('https://www.chess.com/game/live/v1-done', 'hikaru', 'white',
             'Hikaru', 'Nepo', 3300, 3260, '1-0', '180', 'blitz',
             1700000200, '1. d4 d5 1-0', 'done');
        ''');
      } finally {
        rawDb.dispose();
      }

      // Open AppDatabase over the v1 SQLite file to trigger onUpgrade + beforeOpen.
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final migratedDb = AppDatabase(NativeDatabase(dbFile));
      addTearDown(migratedDb.close);

      // Schema version upgraded to 4.
      final versionRow =
          await migratedDb.customSelect('PRAGMA user_version').getSingle();
      expect(versionRow.read<int>('user_version'), 5);

      // app_settings table created and usable.
      await migratedDb.setLastUsername('Hikaru');
      expect(await migratedDb.getLastUsername(), 'hikaru');

      // Secondary indexes created by onUpgrade (including solved_puzzles).
      final indexRows = await migratedDb.customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'index' "
        "AND name IN ('idx_moves_game_ply', 'idx_games_user_played', 'idx_solved_puzzles_user_at')",
      ).get();
      expect(
        indexRows.map((r) => r.read<String>('name')).toSet(),
        containsAll([
          'idx_moves_game_ply',
          'idx_games_user_played',
          'idx_solved_puzzles_user_at',
        ]),
      );

      // Stale 'running' row reset to 'pending' by beforeOpen; 'done' preserved.
      final games = await migratedDb.getGamesForUser('hikaru');
      expect(games, hasLength(2));
      final byUrl = {for (final g in games) g.chesscomUrl: g};
      expect(
        byUrl['https://www.chess.com/game/live/v1-running']!.analysisStatus,
        'pending',
      );
      expect(
        byUrl['https://www.chess.com/game/live/v1-done']!.analysisStatus,
        'done',
      );
    });

    test(
        'getLatestUnreviewedGames skips done games, includes pending and failed, orders by playedAt DESC, and respects limit',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(
          url: 'https://www.chess.com/game/live/u1',
          username: 'hikaru',
          playedAt: 100,
        ),
        _sampleGame(
          url: 'https://www.chess.com/game/live/u2',
          username: 'hikaru',
          playedAt: 200,
        ),
        _sampleGame(
          url: 'https://www.chess.com/game/live/u3',
          username: 'hikaru',
          playedAt: 300,
        ),
        _sampleGame(
          url: 'https://www.chess.com/game/live/u4',
          username: 'hikaru',
          playedAt: 400,
        ),
        _sampleGame(
          url: 'https://www.chess.com/game/live/u5',
          username: 'hikaru',
          playedAt: 500,
        ),
        _sampleGame(
          url: 'https://www.chess.com/game/live/other',
          username: 'carlsen',
          playedAt: 999,
        ),
      ]);

      final all = await db.getGamesForUser('hikaru');
      final byUrl = {for (final g in all) g.chesscomUrl: g};
      // Mark newest (500) and middle (300) as 'done'; mark 400 as 'failed'; leave 200 & 100 'pending'.
      await db.updateAnalysisStatus(
        byUrl['https://www.chess.com/game/live/u5']!.id,
        'done',
      );
      await db.updateAnalysisStatus(
        byUrl['https://www.chess.com/game/live/u3']!.id,
        'done',
      );
      await db.updateAnalysisStatus(
        byUrl['https://www.chess.com/game/live/u4']!.id,
        'failed',
      );

      // Edge cases: empty username or non-positive limit -> empty list.
      expect(await db.getLatestUnreviewedGames('   ', limit: 5), isEmpty);
      expect(await db.getLatestUnreviewedGames('hikaru', limit: 0), isEmpty);
      expect(await db.getLatestUnreviewedGames('hikaru', limit: -3), isEmpty);

      // Case-insensitive username, strictly skips 'done', includes 'failed' & 'pending', newest first.
      final allUnreviewed =
          await db.getLatestUnreviewedGames('  HiKaRu ', limit: 10);
      expect(
        allUnreviewed.map((g) => g.playedAt).toList(),
        [400, 200, 100],
      );
      expect(
        allUnreviewed.map((g) => g.analysisStatus).toList(),
        ['failed', 'pending', 'pending'],
      );

      // Respects limit.
      final limited = await db.getLatestUnreviewedGames('hikaru', limit: 2);
      expect(limited.map((g) => g.playedAt).toList(), [400, 200]);
    });

    test(
        'migrates schema v3 -> v4 adding spaced-repetition columns to solved_puzzles without data loss',
        () async {
      final tempDir =
          Directory.systemTemp.createTempSync('chess_analyzer_v3_v4_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final dbFile = File(p.join(tempDir.path, 'legacy_v3.sqlite'));
      final rawDb = sqlite3.sqlite3.open(dbFile.path);
      try {
        rawDb.execute('PRAGMA user_version = 3;');
        rawDb.execute('''
          CREATE TABLE games (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            chesscom_url TEXT NOT NULL UNIQUE,
            username TEXT NOT NULL,
            user_color TEXT NOT NULL,
            white_player TEXT NOT NULL,
            black_player TEXT NOT NULL,
            white_rating INTEGER NOT NULL,
            black_rating INTEGER NOT NULL,
            result TEXT NOT NULL,
            time_control TEXT NOT NULL,
            time_class TEXT NOT NULL,
            opening_name TEXT NULL,
            eco_code TEXT NULL,
            played_at INTEGER NOT NULL,
            pgn TEXT NOT NULL,
            analysis_status TEXT NOT NULL DEFAULT 'pending',
            white_accuracy REAL NULL,
            black_accuracy REAL NULL
          );
        ''');
        rawDb.execute('''
          CREATE TABLE moves (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            game_id INTEGER NOT NULL REFERENCES games (id) ON DELETE CASCADE,
            ply INTEGER NOT NULL,
            fen_before TEXT NOT NULL,
            fen_after TEXT NOT NULL,
            uci_move TEXT NOT NULL,
            san_move TEXT NOT NULL,
            best_move_uci TEXT NULL,
            best_move_san TEXT NULL,
            cp_eval_before INTEGER NULL,
            mate_eval_before INTEGER NULL,
            cp_eval_after INTEGER NULL,
            mate_eval_after INTEGER NULL,
            second_best_cp INTEGER NULL,
            second_best_mate INTEGER NULL,
            best_pv_uci TEXT NULL,
            refutation_pv_uci TEXT NULL,
            win_pct_drop REAL NOT NULL,
            move_accuracy REAL NOT NULL,
            classification TEXT NOT NULL,
            motif_facts_json TEXT NULL
          );
        ''');
        rawDb.execute('''
          CREATE TABLE app_settings (
            key TEXT NOT NULL PRIMARY KEY,
            value TEXT NOT NULL
          );
        ''');
        rawDb.execute('''
          CREATE TABLE solved_puzzles (
            move_id INTEGER NOT NULL PRIMARY KEY REFERENCES moves (id) ON DELETE CASCADE,
            username TEXT NOT NULL,
            solved_at INTEGER NOT NULL
          );
        ''');
        rawDb.execute('''
          INSERT INTO games (
            id, chesscom_url, username, user_color, white_player, black_player,
            white_rating, black_rating, result, time_control, time_class,
            played_at, pgn, analysis_status
          ) VALUES (
            1, 'https://www.chess.com/game/live/v3-1', 'hikaru', 'white',
            'Hikaru', 'Carlsen', 3300, 3320, '1-0', '180', 'blitz',
            1700000100, '1. e4 e5 1-0', 'done'
          );
        ''');
        rawDb.execute('''
          INSERT INTO moves (
            id, game_id, ply, fen_before, fen_after, uci_move, san_move,
            best_move_uci, best_move_san, win_pct_drop, move_accuracy, classification
          ) VALUES (
            10, 1, 1, 'start', 'after', 'a2a3', 'a3', 'e2e4', 'e4', 25.0, 20.0, 'blunder'
          );
        ''');
        rawDb.execute('''
          INSERT INTO solved_puzzles (move_id, username, solved_at)
          VALUES (10, 'hikaru', 1700000500);
        ''');
      } finally {
        rawDb.dispose();
      }

      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final migratedDb = AppDatabase(NativeDatabase(dbFile));
      addTearDown(migratedDb.close);

      final versionRow =
          await migratedDb.customSelect('PRAGMA user_version').getSingle();
      expect(versionRow.read<int>('user_version'), 5);

      final solvedRows = await migratedDb.select(migratedDb.solvedPuzzles).get();
      expect(solvedRows, hasLength(1));
      final existing = solvedRows.single;
      expect(existing.moveId, 10);
      expect(existing.username, 'hikaru');
      expect(existing.solvedAt, 1700000500);
      expect(existing.attempts, 1);
      expect(existing.hintsUsed, 0);
      expect(existing.streak, 1);
      expect(existing.nextReviewAt, isNull);
    });

    test(
        'recordPuzzleSolve computes Leitner spaced-repetition intervals and resets streak on hints/retries',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(url: 'https://www.chess.com/game/live/sr1', playedAt: 1000),
      ]);
      final game = (await db.getGamesForUser('hikaru')).single;
      await db.saveGameAnalysis(
        gameId: game.id,
        whiteAccuracy: 75.0,
        blackAccuracy: 80.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: game.id,
            ply: 1,
            fenBefore: 'f1',
            fenAfter: 'f2',
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            winPctDrop: 20.0,
            moveAccuracy: 30.0,
            classification: 'blunder',
          ),
        ],
      );
      final move = (await db.getMovesForGame(game.id)).single;
      const day = 86400;
      const t0 = 1700000000;

      // 1st clean solve -> streak 1, +1 day (resolves username from games table)
      await db.recordPuzzleSolve(
        moveId: move.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: t0,
      );
      var row = (await db.select(db.solvedPuzzles).get()).single;
      expect(row.username, 'hikaru');
      expect(row.streak, 1);
      expect(row.nextReviewAt, t0 + 1 * day);

      // 2nd clean solve -> streak 2, +3 days
      await db.recordPuzzleSolve(
        moveId: move.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: t0 + day,
      );
      row = (await db.select(db.solvedPuzzles).get()).single;
      expect(row.streak, 2);
      expect(row.nextReviewAt, t0 + day + 3 * day);

      // 3rd clean solve -> streak 3, +7 days
      await db.recordPuzzleSolve(
        moveId: move.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: t0 + 4 * day,
      );
      row = (await db.select(db.solvedPuzzles).get()).single;
      expect(row.streak, 3);
      expect(row.nextReviewAt, t0 + 4 * day + 7 * day);

      // 4th clean solve -> streak 4, +21 days
      await db.recordPuzzleSolve(
        moveId: move.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: t0 + 11 * day,
      );
      row = (await db.select(db.solvedPuzzles).get()).single;
      expect(row.streak, 4);
      expect(row.nextReviewAt, t0 + 11 * day + 21 * day);

      // Solve with a hint -> resets streak to 1 and schedules +1 day
      await db.recordPuzzleSolve(
        moveId: move.id,
        attempts: 1,
        hintsUsed: 1,
        solvedAt: t0 + 32 * day,
      );
      row = (await db.select(db.solvedPuzzles).get()).single;
      expect(row.streak, 1);
      expect(row.hintsUsed, 1);
      expect(row.nextReviewAt, t0 + 32 * day + 1 * day);

      // Solve with multiple attempts -> streak 1 and +1 day
      await db.recordPuzzleSolve(
        moveId: move.id,
        attempts: 3,
        hintsUsed: 0,
        solvedAt: t0 + 33 * day,
      );
      row = (await db.select(db.solvedPuzzles).get()).single;
      expect(row.streak, 1);
      expect(row.attempts, 3);
      expect(row.nextReviewAt, t0 + 33 * day + 1 * day);

      // Backwards-compatible markPuzzleSolved still works cleanly.
      await db.markPuzzleSolved(
        moveId: move.id,
        username: 'Hikaru',
        solvedAt: t0 + 40 * day,
      );
      row = (await db.select(db.solvedPuzzles).get()).single;
      expect(row.solvedAt, t0 + 40 * day);
    });

    test(
        'requeuePuzzleKeepStreak marks puzzle due immediately while preserving streak history',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _sampleGame(url: 'https://www.chess.com/game/live/req1', playedAt: 1000),
      ]);
      final game = (await db.getGamesForUser('hikaru')).single;
      await db.saveGameAnalysis(
        gameId: game.id,
        whiteAccuracy: 75.0,
        blackAccuracy: 80.0,
        moveEntries: [
          MovesCompanion.insert(
            gameId: game.id,
            ply: 1,
            fenBefore: 'f1',
            fenAfter: 'f2',
            uciMove: 'a2a3',
            sanMove: 'a3',
            bestMoveUci: const Value('e2e4'),
            bestMoveSan: const Value('e4'),
            winPctDrop: 20.0,
            moveAccuracy: 30.0,
            classification: 'blunder',
          ),
        ],
      );
      final move = (await db.getMovesForGame(game.id)).single;
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      // Build streak = 2 (scheduled 3 days in the future).
      await db.recordPuzzleSolve(
        moveId: move.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: nowSec - 10,
      );
      await db.recordPuzzleSolve(
        moveId: move.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: nowSec,
      );

      var summary = await db.getInsightsSummary('hikaru');
      expect(summary.puzzles, isEmpty);
      expect(summary.solvedPuzzles, hasLength(1));
      expect(summary.solvedPuzzles.single.streak, 2);

      // requeuePuzzleKeepStreak resurfaces it into To Solve without wiping streak!
      await db.requeuePuzzleKeepStreak(move.id);
      summary = await db.getInsightsSummary('hikaru');
      expect(summary.puzzles, hasLength(1));
      expect(summary.puzzles.single.move.id, move.id);
      expect(summary.puzzles.single.streak, 2);
      expect(summary.puzzles.single.nextReviewAt, isNotNull);
      expect(summary.puzzles.single.nextReviewAt!, lessThanOrEqualTo(nowSec + 2));
      expect(summary.solvedPuzzles, isEmpty);
    });
  });
}
