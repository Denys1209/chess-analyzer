import 'package:drift/drift.dart';

import '../../domain/models/insights_models.dart';
import 'db_connection.dart';

part 'app_database.g.dart';

/// Synced Chess.com games stored locally for offline review and analysis.
class Games extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get chesscomUrl => text().unique()();
  TextColumn get username => text()();
  TextColumn get userColor => text()(); // "white" or "black"
  TextColumn get whitePlayer => text()();
  TextColumn get blackPlayer => text()();
  IntColumn get whiteRating => integer()();
  IntColumn get blackRating => integer()();
  TextColumn get result => text()(); // "1-0", "0-1", "1/2-1/2"
  TextColumn get timeControl => text()();
  TextColumn get timeClass => text()(); // "bullet", "blitz", "rapid", "daily"
  TextColumn get openingName => text().nullable()();
  TextColumn get ecoCode => text().nullable()();
  IntColumn get playedAt => integer()(); // Unix timestamp (seconds)
  TextColumn get pgn => text()();
  TextColumn get analysisStatus =>
      text().withDefault(const Constant('pending'))();
  RealColumn get whiteAccuracy => real().nullable()();
  RealColumn get blackAccuracy => real().nullable()();
}

/// Analyzed plies belonging to a game, including evaluations and motif facts.
class Moves extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get gameId =>
      integer().references(Games, #id, onDelete: KeyAction.cascade)();
  IntColumn get ply => integer()();
  TextColumn get fenBefore => text()();
  TextColumn get fenAfter => text()();
  TextColumn get uciMove => text()();
  TextColumn get sanMove => text()();
  TextColumn get bestMoveUci => text().nullable()();
  TextColumn get bestMoveSan => text().nullable()();
  IntColumn get cpEvalBefore => integer().nullable()();
  IntColumn get mateEvalBefore => integer().nullable()();
  IntColumn get cpEvalAfter => integer().nullable()();
  IntColumn get mateEvalAfter => integer().nullable()();
  IntColumn get secondBestCp => integer().nullable()();
  IntColumn get secondBestMate => integer().nullable()();
  TextColumn get bestPvUci => text().nullable()();
  TextColumn get refutationPvUci => text().nullable()();
  RealColumn get winPctDrop => real()();
  RealColumn get moveAccuracy => real()();
  TextColumn get classification => text()();
  TextColumn get motifFactsJson => text().nullable()();
}

/// Key-value settings persisted locally (e.g. `last_username` for offline startup).
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Tracks personal mistake puzzles the user has already solved so they move
/// into the Solved list and do not reappear in the active Puzzles queue.
class SolvedPuzzles extends Table {
  IntColumn get moveId =>
      integer().references(Moves, #id, onDelete: KeyAction.cascade)();
  TextColumn get username => text()();
  IntColumn get solvedAt => integer()();

  @override
  Set<Column> get primaryKey => {moveId};
}

@DriftDatabase(tables: [Games, Moves, AppSettings, SolvedPuzzles])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? openDatabaseConnection());

  static const String lastUsernameSettingKey = 'last_username';

  @override
  int get schemaVersion => 3;

  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_moves_game_ply ON moves (game_id, ply)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_games_user_played ON games (username, played_at DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_solved_puzzles_user_at ON solved_puzzles (username, solved_at DESC)',
    );
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          await _createIndexes();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.createTable(appSettings);
          }
          if (from < 3) {
            await m.createTable(solvedPuzzles);
          }
          await _createIndexes();
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await resetStaleRunningGames();
        },
      );

  /// Resets any games left in `'running'` status (e.g. after an app kill) back
  /// to `'pending'` so analysis can be cleanly restarted.
  Future<int> resetStaleRunningGames() {
    return (update(games)..where((tbl) => tbl.analysisStatus.equals('running')))
        .write(const GamesCompanion(analysisStatus: Value('pending')));
  }

  /// Reads a string setting by [key], returning `null` if not present.
  Future<String?> getSetting(String key) async {
    final row = await (select(appSettings)..where((tbl) => tbl.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  /// Writes or updates a string setting [key] -> [value].
  Future<void> setSetting(String key, String value) async {
    await into(appSettings).insertOnConflictUpdate(
      AppSettingsCompanion.insert(key: key, value: value),
    );
  }

  /// Returns the persisted last active Chess.com username, or `null` if unset.
  Future<String?> getLastUsername() async {
    final value = await getSetting(lastUsernameSettingKey);
    if (value == null) return null;
    final normalized = value.trim().toLowerCase();
    return normalized.isEmpty ? null : normalized;
  }

  /// Persists the last active Chess.com username (lowercased) for offline startup.
  Future<void> setLastUsername(String username) {
    return setSetting(lastUsernameSettingKey, username.trim().toLowerCase());
  }

  /// Marks [moveId] as solved for [username] so it moves to the Solved list
  /// and no longer appears in the active Puzzles queue.
  Future<void> markPuzzleSolved({
    required int moveId,
    required String username,
    int? solvedAt,
  }) async {
    final normalized = username.trim().toLowerCase();
    final ts = solvedAt ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await into(solvedPuzzles).insertOnConflictUpdate(
      SolvedPuzzlesCompanion.insert(
        moveId: Value(moveId),
        username: normalized,
        solvedAt: ts,
      ),
    );
  }

  /// Removes [moveId] from `solved_puzzles` so the user can practice it again.
  Future<int> unmarkPuzzleSolved(int moveId) {
    return (delete(solvedPuzzles)..where((tbl) => tbl.moveId.equals(moveId)))
        .go();
  }

  /// Returns all solved puzzle `moveId`s for [username].
  Future<Set<int>> getSolvedPuzzleMoveIds(String username) async {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty) return const <int>{};
    final rows = await (select(solvedPuzzles)
          ..where((tbl) => tbl.username.equals(normalized)))
        .get();
    return rows.map((r) => r.moveId).toSet();
  }

  /// Inserts games while ignoring any rows whose `chesscomUrl` already exists.
  ///
  /// Returns the number of newly inserted games.
  Future<int> insertGamesIgnoreDuplicates(List<GamesCompanion> entries) async {
    if (entries.isEmpty) return 0;

    return transaction(() async {
      final beforeRow =
          await customSelect('SELECT COUNT(*) AS c FROM games').getSingle();
      final beforeCount = beforeRow.read<int>('c');

      await batch((b) {
        b.insertAll(
          games,
          entries,
          mode: InsertMode.insertOrIgnore,
        );
      });

      final afterRow =
          await customSelect('SELECT COUNT(*) AS c FROM games').getSingle();
      final afterCount = afterRow.read<int>('c');
      return afterCount - beforeCount;
    });
  }

  /// Watches all synced games for [username] (case-insensitive), newest first.
  Stream<List<Game>> watchGamesForUser(String username) {
    final normalized = username.trim().toLowerCase();
    return (select(games)
          ..where((tbl) => tbl.username.equals(normalized))
          ..orderBy([(tbl) => OrderingTerm.desc(tbl.playedAt)]))
        .watch();
  }

  /// Fetches all synced games for [username] (case-insensitive), newest first.
  Future<List<Game>> getGamesForUser(String username) {
    final normalized = username.trim().toLowerCase();
    return (select(games)
          ..where((tbl) => tbl.username.equals(normalized))
          ..orderBy([(tbl) => OrderingTerm.desc(tbl.playedAt)]))
        .get();
  }

  /// Fetches up to [limit] most recent unreviewed games (`analysisStatus != 'done'`)
  /// for [username] (case-insensitive), ordered newest first (`playedAt DESC`).
  ///
  /// Strictly skips already-reviewed (`'done'`) games while including `'pending'`
  /// and `'failed'` games.
  Future<List<Game>> getLatestUnreviewedGames(
    String username, {
    required int limit,
  }) async {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty || limit <= 0) {
      return const <Game>[];
    }
    return (select(games)
          ..where(
            (tbl) =>
                tbl.username.equals(normalized) &
                tbl.analysisStatus.equals('done').not(),
          )
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.playedAt),
            (tbl) => OrderingTerm.desc(tbl.id),
          ])
          ..limit(limit))
        .get();
  }

  /// Updates the `analysisStatus` (`pending`, `running`, `done`, `failed`) for [gameId].
  Future<int> updateAnalysisStatus(int gameId, String status) {
    return (update(games)..where((tbl) => tbl.id.equals(gameId))).write(
      GamesCompanion(analysisStatus: Value(status)),
    );
  }

  /// Atomically replaces analyzed moves for [gameId] and records game accuracy.
  Future<void> saveGameAnalysis({
    required int gameId,
    required double whiteAccuracy,
    required double blackAccuracy,
    required List<MovesCompanion> moveEntries,
    String? openingName,
    String? ecoCode,
    String status = 'done',
  }) async {
    await transaction(() async {
      await (delete(moves)..where((tbl) => tbl.gameId.equals(gameId))).go();

      if (moveEntries.isNotEmpty) {
        await batch((b) {
          b.insertAll(moves, moveEntries);
        });
      }

      await (update(games)..where((tbl) => tbl.id.equals(gameId))).write(
        GamesCompanion(
          whiteAccuracy: Value(whiteAccuracy),
          blackAccuracy: Value(blackAccuracy),
          openingName:
              openingName != null ? Value(openingName) : const Value.absent(),
          ecoCode: ecoCode != null ? Value(ecoCode) : const Value.absent(),
          analysisStatus: Value(status),
        ),
      );
    });
  }

  /// Returns all analyzed moves for [gameId], ordered by `ply` ascending.
  Future<List<Move>> getMovesForGame(int gameId) {
    return (select(moves)
          ..where((tbl) => tbl.gameId.equals(gameId))
          ..orderBy([(tbl) => OrderingTerm.asc(tbl.ply)]))
        .get();
  }

  /// Deletes a game by [gameId] (cascading to its rows in `moves`).
  Future<int> deleteGame(int gameId) {
    return (delete(games)..where((tbl) => tbl.id.equals(gameId))).go();
  }

  /// Computes full Insights analytics and personal mistake puzzles for [username].
  ///
  /// Only considers analyzed games (`analysisStatus == 'done'`) and only counts
  /// the user's own moves (odd plies when `userColor == 'white'`, even plies
  /// when `userColor == 'black'`).
  Future<InsightsSummary> getInsightsSummary(
    String username, {
    int puzzleLimit = 100,
  }) async {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty) {
      return InsightsSummary.empty;
    }

    return transaction(() async {
      // 1. Accuracy trend ordered chronologically (playedAt ASC).
      final trendRows = await customSelect(
        '''
        SELECT
          id,
          played_at,
          result,
          user_color,
          white_player,
          black_player,
          CASE
            WHEN LOWER(user_color) = 'white' THEN white_accuracy
            ELSE black_accuracy
          END AS user_accuracy
        FROM games
        WHERE username = ?
          AND analysis_status = 'done'
        ORDER BY played_at ASC, id ASC
        ''',
        variables: [Variable.withString(normalized)],
        readsFrom: {games},
      ).get();

      final analyzedGamesCount = trendRows.length;
      if (analyzedGamesCount == 0) {
        return InsightsSummary.empty;
      }

      final accuracyTrend = <AccuracyTrendPoint>[];
      var accuracySum = 0.0;
      for (final row in trendRows) {
        final userColor = row.read<String>('user_color').trim().toLowerCase();
        final accuracy = row.readNullable<double>('user_accuracy');
        if (accuracy != null) {
          accuracySum += accuracy;
          final opponentName = userColor == 'white'
              ? row.read<String>('black_player')
              : row.read<String>('white_player');
          accuracyTrend.add(
            AccuracyTrendPoint(
              gameId: row.read<int>('id'),
              playedAt: row.read<int>('played_at'),
              accuracy: accuracy,
              result: row.read<String>('result'),
              opponentName: opponentName,
              userColor: userColor,
            ),
          );
        }
      }

      final averageAccuracy =
          accuracyTrend.isNotEmpty ? accuracySum / accuracyTrend.length : 0.0;

      // 2. Blunder breakdown by game phase (user's own moves only).
      final phaseRows = await customSelect(
        '''
        SELECT
          CASE
            WHEN m.ply <= 20 THEN 'Opening'
            WHEN m.ply <= 50 THEN 'Middlegame'
            ELSE 'Endgame'
          END AS phase,
          SUM(CASE WHEN m.classification = 'blunder' THEN 1 ELSE 0 END) AS blunders,
          SUM(CASE WHEN m.classification = 'mistake' THEN 1 ELSE 0 END) AS mistakes,
          SUM(CASE WHEN m.classification = 'miss' THEN 1 ELSE 0 END) AS misses,
          COUNT(*) AS total_moves
        FROM moves m
        INNER JOIN games g ON g.id = m.game_id
        WHERE g.username = ?
          AND g.analysis_status = 'done'
          AND (
            (LOWER(g.user_color) = 'white' AND (m.ply % 2) = 1)
            OR
            (LOWER(g.user_color) = 'black' AND (m.ply % 2) = 0)
          )
        GROUP BY phase
        ''',
        variables: [Variable.withString(normalized)],
        readsFrom: {games, moves},
      ).get();

      final phaseMap = <String, PhaseBlunderStat>{};
      for (final row in phaseRows) {
        final phase = row.read<String>('phase');
        phaseMap[phase] = PhaseBlunderStat(
          phase: phase,
          blunders: row.readNullable<int>('blunders') ?? 0,
          mistakes: row.readNullable<int>('mistakes') ?? 0,
          misses: row.readNullable<int>('misses') ?? 0,
          totalMoves: row.readNullable<int>('total_moves') ?? 0,
        );
      }

      const canonicalPhases = ['Opening', 'Middlegame', 'Endgame'];
      final phaseStats = canonicalPhases
          .map(
            (phase) =>
                phaseMap[phase] ??
                PhaseBlunderStat(
                  phase: phase,
                  blunders: 0,
                  mistakes: 0,
                  misses: 0,
                  totalMoves: 0,
                ),
          )
          .toList(growable: false);

      // 3. Blunder breakdown by opening (ECO code), user's own moves only.
      // COALESCE wraps MAX so non-empty names always beat NULL/empty fallbacks.
      final openingRows = await customSelect(
        '''
        SELECT
          COALESCE(NULLIF(TRIM(g.eco_code), ''), 'Unknown') AS eco_code,
          COALESCE(MAX(NULLIF(TRIM(g.opening_name), '')), 'Unknown Opening') AS opening_name,
          COUNT(DISTINCT g.id) AS games_count,
          SUM(CASE WHEN m.classification = 'blunder' THEN 1 ELSE 0 END) AS blunders,
          SUM(CASE WHEN m.classification = 'mistake' THEN 1 ELSE 0 END) AS mistakes,
          SUM(CASE WHEN m.classification = 'miss' THEN 1 ELSE 0 END) AS misses
        FROM games g
        LEFT JOIN moves m
          ON m.game_id = g.id
          AND (
            (LOWER(g.user_color) = 'white' AND (m.ply % 2) = 1)
            OR
            (LOWER(g.user_color) = 'black' AND (m.ply % 2) = 0)
          )
        WHERE g.username = ?
          AND g.analysis_status = 'done'
        GROUP BY COALESCE(NULLIF(TRIM(g.eco_code), ''), 'Unknown')
        ORDER BY
          (SUM(CASE WHEN m.classification IN ('blunder', 'mistake', 'miss') THEN 1 ELSE 0 END)) DESC,
          SUM(CASE WHEN m.classification = 'blunder' THEN 1 ELSE 0 END) DESC,
          COUNT(DISTINCT g.id) DESC,
          eco_code ASC
        ''',
        variables: [Variable.withString(normalized)],
        readsFrom: {games, moves},
      ).get();

      final openingStats = openingRows
          .map(
            (row) => OpeningBlunderStat(
              ecoCode: row.read<String>('eco_code'),
              openingName: row.read<String>('opening_name'),
              gamesCount: row.readNullable<int>('games_count') ?? 0,
              blunders: row.readNullable<int>('blunders') ?? 0,
              mistakes: row.readNullable<int>('mistakes') ?? 0,
              misses: row.readNullable<int>('misses') ?? 0,
            ),
          )
          .toList(growable: false);

      // 4. Personal mistake puzzles: user's own UNSOLVED blunders & misses with bestMoveUci.
      final puzzleQuery = select(moves).join([
        innerJoin(games, games.id.equalsExp(moves.gameId)),
        leftOuterJoin(
          solvedPuzzles,
          solvedPuzzles.moveId.equalsExp(moves.id),
        ),
      ])
        ..where(
          games.username.equals(normalized) &
              games.analysisStatus.equals('done') &
              moves.classification.isIn(const ['blunder', 'miss']) &
              moves.bestMoveUci.isNotNull() &
              solvedPuzzles.moveId.isNull() &
              const CustomExpression<bool>("TRIM(moves.best_move_uci) != ''") &
              const CustomExpression<bool>(
                "((LOWER(games.user_color) = 'white' AND (moves.ply % 2) = 1) "
                "OR (LOWER(games.user_color) = 'black' AND (moves.ply % 2) = 0))",
              ),
        )
        ..orderBy([
          OrderingTerm.desc(games.playedAt),
          OrderingTerm.asc(moves.ply),
        ]);

      if (puzzleLimit > 0) {
        puzzleQuery.limit(puzzleLimit);
      }

      MistakePuzzle toPuzzle(TypedResult row) {
        final move = row.readTable(moves);
        final game = row.readTable(games);
        final userColor = game.userColor.trim().toLowerCase();
        final opponentName =
            userColor == 'white' ? game.blackPlayer : game.whitePlayer;
        return MistakePuzzle(
          move: move,
          gameId: game.id,
          userColor: userColor,
          opponentName: opponentName,
          playedAt: game.playedAt,
          openingName: game.openingName,
          ecoCode: game.ecoCode,
        );
      }

      final puzzleRows = await puzzleQuery.get();
      final puzzles = puzzleRows.map(toPuzzle).toList(growable: false);

      // 5. Solved personal mistake puzzles ordered most recently solved first.
      final solvedQuery = select(moves).join([
        innerJoin(games, games.id.equalsExp(moves.gameId)),
        innerJoin(
          solvedPuzzles,
          solvedPuzzles.moveId.equalsExp(moves.id),
        ),
      ])
        ..where(
          games.username.equals(normalized) &
              games.analysisStatus.equals('done'),
        )
        ..orderBy([
          OrderingTerm.desc(solvedPuzzles.solvedAt),
          OrderingTerm.desc(games.playedAt),
        ]);

      if (puzzleLimit > 0) {
        solvedQuery.limit(puzzleLimit);
      }

      final solvedRows = await solvedQuery.get();
      final solvedList = solvedRows.map(toPuzzle).toList(growable: false);

      // Exact uncapped counts so "Unsolved" / "Solved" always reflect the true
      // totals even when the user has more than `puzzleLimit` puzzles.
      final unsolvedCountRow = await customSelect(
        '''
        SELECT COUNT(*) AS c
        FROM moves m
        INNER JOIN games g ON g.id = m.game_id
        LEFT JOIN solved_puzzles sp ON sp.move_id = m.id
        WHERE g.username = ?
          AND g.analysis_status = 'done'
          AND m.classification IN ('blunder', 'miss')
          AND m.best_move_uci IS NOT NULL
          AND TRIM(m.best_move_uci) != ''
          AND sp.move_id IS NULL
          AND (
            (LOWER(g.user_color) = 'white' AND (m.ply % 2) = 1)
            OR
            (LOWER(g.user_color) = 'black' AND (m.ply % 2) = 0)
          )
        ''',
        variables: [Variable.withString(normalized)],
        readsFrom: {games, moves, solvedPuzzles},
      ).getSingle();
      final totalUnsolvedCount = unsolvedCountRow.read<int>('c');

      final solvedCountRow = await customSelect(
        '''
        SELECT COUNT(*) AS c
        FROM solved_puzzles sp
        INNER JOIN moves m ON m.id = sp.move_id
        INNER JOIN games g ON g.id = m.game_id
        WHERE g.username = ?
          AND g.analysis_status = 'done'
        ''',
        variables: [Variable.withString(normalized)],
        readsFrom: {games, moves, solvedPuzzles},
      ).getSingle();
      final totalSolvedCount = solvedCountRow.read<int>('c');

      return InsightsSummary(
        accuracyTrend: accuracyTrend,
        openingStats: openingStats,
        phaseStats: phaseStats,
        puzzles: puzzles,
        solvedPuzzles: solvedList,
        totalUnsolvedPuzzlesCount: totalUnsolvedCount,
        totalSolvedPuzzlesCount: totalSolvedCount,
        analyzedGamesCount: analyzedGamesCount,
        averageAccuracy: averageAccuracy,
      );
    });
  }

  /// Reactively watches [InsightsSummary] for [username], re-querying whenever
  /// `games`, `moves`, or `solved_puzzles` tables are updated.
  Stream<InsightsSummary> watchInsightsSummary(
    String username, {
    int puzzleLimit = 100,
  }) {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty) {
      return Stream.value(InsightsSummary.empty);
    }
    return customSelect(
      'SELECT COUNT(*) AS c FROM games WHERE username = ?',
      variables: [Variable.withString(normalized)],
      readsFrom: {games, moves, solvedPuzzles},
    ).watch().asyncMap(
          (_) => getInsightsSummary(normalized, puzzleLimit: puzzleLimit),
        );
  }
}
