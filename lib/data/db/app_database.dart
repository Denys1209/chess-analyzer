import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../domain/models/insights_models.dart';
import '../../domain/models/opening_models.dart';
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
/// into the Solved list and schedule spaced-repetition reviews.
class SolvedPuzzles extends Table {
  IntColumn get moveId =>
      integer().references(Moves, #id, onDelete: KeyAction.cascade)();
  TextColumn get username => text()();
  IntColumn get solvedAt => integer()();
  IntColumn get attempts => integer().withDefault(const Constant(1))();
  IntColumn get hintsUsed => integer().withDefault(const Constant(0))();
  IntColumn get streak => integer().withDefault(const Constant(1))();
  IntColumn get nextReviewAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {moveId};
}

/// Tracks user progress and drill mastery across offline opening lines.
@DataClassName('OpeningProgressData')
class OpeningProgress extends Table {
  TextColumn get lineId => text()();
  TextColumn get username => text()();
  IntColumn get completedSteps => integer().withDefault(const Constant(0))();
  IntColumn get totalSteps => integer().withDefault(const Constant(0))();
  IntColumn get drillAttempts => integer().withDefault(const Constant(0))();
  IntColumn get drillClears => integer().withDefault(const Constant(0))();
  RealColumn get bestAccuracy => real().withDefault(const Constant(0.0))();
  IntColumn get lastPracticedAt => integer()();

  @override
  Set<Column> get primaryKey => {username, lineId};
}

@DriftDatabase(
  tables: [Games, Moves, AppSettings, SolvedPuzzles, OpeningProgress],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? openDatabaseConnection());

  static const String lastUsernameSettingKey = 'last_username';

  @override
  int get schemaVersion => 5;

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
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_opening_progress_user ON opening_progress (username, last_practiced_at DESC)',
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
          if (from >= 3 && from < 4) {
            await customStatement(
              'ALTER TABLE solved_puzzles ADD COLUMN attempts INTEGER NOT NULL DEFAULT 1',
            );
            await customStatement(
              'ALTER TABLE solved_puzzles ADD COLUMN hints_used INTEGER NOT NULL DEFAULT 0',
            );
            await customStatement(
              'ALTER TABLE solved_puzzles ADD COLUMN streak INTEGER NOT NULL DEFAULT 1',
            );
            await customStatement(
              'ALTER TABLE solved_puzzles ADD COLUMN next_review_at INTEGER NULL',
            );
          }
          if (from < 5) {
            await m.createTable(openingProgress);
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

  /// Records a puzzle solve with Leitner spaced-repetition scheduling.
  ///
  /// - If `hintsUsed > 0 || attempts > 1`, resets `streak` to `1` and schedules
  ///   `nextReviewAt` to `+1 day`.
  /// - On a clean first try (`attempts <= 1 && hintsUsed <= 0`), increments
  ///   `streak` and schedules `+1d → +3d → +7d → +21d`.
  Future<void> recordPuzzleSolve({
    required int moveId,
    required int attempts,
    required int hintsUsed,
    String? username,
    int? solvedAt,
  }) async {
    const secondsPerDay = 86400;
    final ts = solvedAt ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final safeAttempts = attempts < 1 ? 1 : attempts;
    final safeHints = hintsUsed < 0 ? 0 : hintsUsed;

    var resolvedUsername = username?.trim().toLowerCase() ?? '';
    if (resolvedUsername.isEmpty) {
      final ownerRow = await customSelect(
        '''
        SELECT g.username AS username
        FROM moves m
        INNER JOIN games g ON g.id = m.game_id
        WHERE m.id = ?
        LIMIT 1
        ''',
        variables: [Variable.withInt(moveId)],
        readsFrom: {moves, games},
      ).getSingleOrNull();
      resolvedUsername =
          ownerRow?.read<String>('username').trim().toLowerCase() ?? '';
    }

    final existing = await (select(solvedPuzzles)
          ..where((tbl) => tbl.moveId.equals(moveId)))
        .getSingleOrNull();

    final isCleanFirstTry = safeHints == 0 && safeAttempts == 1;
    final int nextStreak;
    final int intervalDays;
    if (isCleanFirstTry) {
      nextStreak = (existing?.streak ?? 0) + 1;
      intervalDays = switch (nextStreak) {
        1 => 1,
        2 => 3,
        3 => 7,
        _ => 21,
      };
    } else {
      nextStreak = 1;
      intervalDays = 1;
    }

    final nextReviewAt = ts + intervalDays * secondsPerDay;

    await into(solvedPuzzles).insertOnConflictUpdate(
      SolvedPuzzlesCompanion.insert(
        moveId: Value(moveId),
        username: resolvedUsername,
        solvedAt: ts,
        attempts: Value(safeAttempts),
        hintsUsed: Value(safeHints),
        streak: Value(nextStreak),
        nextReviewAt: Value(nextReviewAt),
      ),
    );
  }

  /// Removes [moveId] from `solved_puzzles` so the user can practice it again.
  Future<int> unmarkPuzzleSolved(int moveId) {
    return (delete(solvedPuzzles)..where((tbl) => tbl.moveId.equals(moveId)))
        .go();
  }

  /// Marks an already-solved puzzle [moveId] as due immediately without wiping
  /// its Leitner `streak` history so it resurfaces in `To Solve`.
  Future<int> requeuePuzzleKeepStreak(int moveId, {int? dueAt}) {
    final ts = dueAt ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return (update(solvedPuzzles)..where((tbl) => tbl.moveId.equals(moveId)))
        .write(SolvedPuzzlesCompanion(nextReviewAt: Value(ts)));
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

  /// Fetches a single game by [gameId], or `null` if not found.
  Future<Game?> getGameById(int gameId) {
    return (select(games)..where((tbl) => tbl.id.equals(gameId)))
        .getSingleOrNull();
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
          SUM(CASE WHEN m.classification = 'miss' THEN 1 ELSE 0 END) AS misses,
          SUM(CASE WHEN LOWER(g.user_color) = 'white' AND m.classification IN ('blunder', 'mistake', 'miss') THEN 1 ELSE 0 END) AS white_errors,
          SUM(CASE WHEN LOWER(g.user_color) = 'black' AND m.classification IN ('blunder', 'mistake', 'miss') THEN 1 ELSE 0 END) AS black_errors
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
              whiteErrors: row.readNullable<int>('white_errors') ?? 0,
              blackErrors: row.readNullable<int>('black_errors') ?? 0,
            ),
          )
          .toList(growable: false);

      final now = DateTime.now();
      final nowSec = now.millisecondsSinceEpoch ~/ 1000;

      // 4. Personal mistake puzzles: user's own UNSOLVED or DUE spaced-repetition
      //    blunders & misses with bestMoveUci. Due reviews sort ahead of fresh backlog.
      final prevMoves = alias(moves, 'prev_moves');
      final puzzleQuery = select(moves).join([
        innerJoin(games, games.id.equalsExp(moves.gameId)),
        leftOuterJoin(
          solvedPuzzles,
          solvedPuzzles.moveId.equalsExp(moves.id),
        ),
        leftOuterJoin(
          prevMoves,
          prevMoves.gameId.equalsExp(moves.gameId) &
              prevMoves.ply.equalsExp(moves.ply - const Constant(1)),
        ),
      ])
        ..where(
          games.username.equals(normalized) &
              games.analysisStatus.equals('done') &
              moves.classification.isIn(const ['blunder', 'miss']) &
              moves.bestMoveUci.isNotNull() &
              (solvedPuzzles.moveId.isNull() |
                  (solvedPuzzles.nextReviewAt.isNotNull() &
                      solvedPuzzles.nextReviewAt
                          .isSmallerOrEqualValue(nowSec))) &
              const CustomExpression<bool>("TRIM(moves.best_move_uci) != ''") &
              const CustomExpression<bool>(
                "((LOWER(games.user_color) = 'white' AND (moves.ply % 2) = 1) "
                "OR (LOWER(games.user_color) = 'black' AND (moves.ply % 2) = 0))",
              ),
        )
        ..orderBy([
          OrderingTerm.asc(
            CustomExpression<int>(
              'CASE WHEN solved_puzzles.next_review_at IS NOT NULL '
              'AND solved_puzzles.next_review_at <= $nowSec THEN 0 ELSE 1 END',
            ),
          ),
          OrderingTerm.asc(solvedPuzzles.nextReviewAt),
          OrderingTerm.desc(games.playedAt),
          OrderingTerm.asc(moves.ply),
        ]);

      if (puzzleLimit > 0) {
        puzzleQuery.limit(puzzleLimit);
      }

      MistakePuzzle toPuzzle(TypedResult row) {
        final move = row.readTable(moves);
        final game = row.readTable(games);
        final prevMove = row.readTableOrNull(prevMoves);
        final solved = row.readTableOrNull(solvedPuzzles);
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
          prevMoveUci: prevMove?.uciMove,
          attempts: solved?.attempts ?? 0,
          hintsUsed: solved?.hintsUsed ?? 0,
          streak: solved?.streak ?? 0,
          nextReviewAt: solved?.nextReviewAt,
        );
      }

      final puzzleRows = await puzzleQuery.get();
      final puzzles = puzzleRows.map(toPuzzle).toList(growable: false);

      // 5. Solved personal mistake puzzles (mastered or scheduled for future review),
      //    ordered most recently solved first.
      final solvedQuery = select(moves).join([
        innerJoin(games, games.id.equalsExp(moves.gameId)),
        innerJoin(
          solvedPuzzles,
          solvedPuzzles.moveId.equalsExp(moves.id),
        ),
        leftOuterJoin(
          prevMoves,
          prevMoves.gameId.equalsExp(moves.gameId) &
              prevMoves.ply.equalsExp(moves.ply - const Constant(1)),
        ),
      ])
        ..where(
          games.username.equals(normalized) &
              games.analysisStatus.equals('done') &
              (solvedPuzzles.nextReviewAt.isNull() |
                  solvedPuzzles.nextReviewAt.isBiggerThanValue(nowSec)),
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

      // 6. Motif breakdown across user blunders, misses, and mistakes.
      final motifRows = await customSelect(
        '''
        SELECT m.motif_facts_json
        FROM moves m
        INNER JOIN games g ON g.id = m.game_id
        WHERE g.username = ?
          AND g.analysis_status = 'done'
          AND m.classification IN ('blunder', 'miss', 'mistake')
          AND m.motif_facts_json IS NOT NULL
          AND TRIM(m.motif_facts_json) != ''
          AND (
            (LOWER(g.user_color) = 'white' AND (m.ply % 2) = 1)
            OR
            (LOWER(g.user_color) = 'black' AND (m.ply % 2) = 0)
          )
        ''',
        variables: [Variable.withString(normalized)],
        readsFrom: {games, moves},
      ).get();

      final motifCounts = <String, int>{};
      var totalMotifs = 0;
      for (final row in motifRows) {
        final raw = row.readNullable<String>('motif_facts_json');
        if (raw == null || raw.trim().isEmpty) continue;
        for (final motifKey in extractMotifKeys(raw)) {
          if (motifKey.isEmpty || motifKey == 'book') continue;
          motifCounts[motifKey] = (motifCounts[motifKey] ?? 0) + 1;
          totalMotifs++;
        }
      }

      final sortedMotifEntries = motifCounts.entries.toList(growable: false)
        ..sort((a, b) {
          final byCount = b.value.compareTo(a.value);
          return byCount != 0 ? byCount : a.key.compareTo(b.key);
        });

      final motifStats = sortedMotifEntries
          .map(
            (e) => MotifBlunderStat(
              motif: e.key,
              label: formatMotifLabel(e.key),
              count: e.value,
              percentage: totalMotifs > 0 ? (e.value / totalMotifs) * 100.0 : 0.0,
            ),
          )
          .toList(growable: false);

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
          AND (sp.move_id IS NULL OR (sp.next_review_at IS NOT NULL AND sp.next_review_at <= ?))
          AND (
            (LOWER(g.user_color) = 'white' AND (m.ply % 2) = 1)
            OR
            (LOWER(g.user_color) = 'black' AND (m.ply % 2) = 0)
          )
        ''',
        variables: [
          Variable.withString(normalized),
          Variable.withInt(nowSec),
        ],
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
          AND (sp.next_review_at IS NULL OR sp.next_review_at > ?)
        ''',
        variables: [
          Variable.withString(normalized),
          Variable.withInt(nowSec),
        ],
        readsFrom: {games, moves, solvedPuzzles},
      ).getSingle();
      final totalSolvedCount = solvedCountRow.read<int>('c');

      final startOfTodaySec =
          DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 1000;
      final solvedTodayRow = await customSelect(
        '''
        SELECT COUNT(*) AS c
        FROM solved_puzzles sp
        INNER JOIN moves m ON m.id = sp.move_id
        INNER JOIN games g ON g.id = m.game_id
        WHERE g.username = ?
          AND g.analysis_status = 'done'
          AND sp.solved_at >= ?
        ''',
        variables: [
          Variable.withString(normalized),
          Variable.withInt(startOfTodaySec),
        ],
        readsFrom: {games, moves, solvedPuzzles},
      ).getSingle();
      final solvedTodayCount = solvedTodayRow.read<int>('c');

      return InsightsSummary(
        accuracyTrend: accuracyTrend,
        openingStats: openingStats,
        phaseStats: phaseStats,
        puzzles: puzzles,
        solvedPuzzles: solvedList,
        motifStats: motifStats,
        solvedTodayCount: solvedTodayCount,
        totalUnsolvedPuzzlesCount: totalUnsolvedCount,
        totalSolvedPuzzlesCount: totalSolvedCount,
        analyzedGamesCount: analyzedGamesCount,
        averageAccuracy: averageAccuracy,
      );
    });
  }

  static String _normalizeMotifFromMap(Map<String, dynamic> map) {
    final raw = map['motif'];
    if (raw is! String) return '';
    final key = raw.trim().toLowerCase();
    if (key == 'material_swing') {
      final delta = (map['materialDelta'] as num?)?.toInt();
      if (delta != null && delta > 0) {
        return 'missed_tactics';
      }
      return 'material_loss';
    }
    return key;
  }

  /// Extracts normalized motif keys from a stored `motif_facts_json` payload.
  ///
  /// Splits `material_swing` into `'material_loss'` (`materialDelta <= 0`) and
  /// `'missed_tactics'` (`materialDelta > 0`) for clean Insights & Learning
  /// aggregation.
  static List<String> extractMotifKeys(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map<String, dynamic>) {
        final key = _normalizeMotifFromMap(decoded);
        if (key.isNotEmpty) {
          return <String>[key];
        }
      } else if (decoded is List) {
        final keys = <String>[];
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final key = _normalizeMotifFromMap(item);
            if (key.isNotEmpty) {
              keys.add(key);
            }
          } else if (item is String && item.trim().isNotEmpty) {
            keys.add(item.trim().toLowerCase());
          }
        }
        return keys;
      }
    } catch (_) {
      // Ignore malformed JSON gracefully.
    }
    return const <String>[];
  }

  /// Formats a canonical motif key into a concise human-readable label.
  static String formatMotifLabel(String motifKey) {
    return switch (motifKey.trim().toLowerCase()) {
      'hangs_piece' => 'Hanging Pieces',
      'missed_free_piece' => 'Missed Free Pieces',
      'allows_fork' => 'Allowed Forks',
      'missed_fork' => 'Missed Forks',
      'finds_fork' => 'Forks',
      'allows_skewer' => 'Allowed Skewers',
      'finds_skewer' => 'Skewers',
      'missed_skewer' => 'Missed Skewers',
      'allows_pin' => 'Allowed Pins',
      'creates_pin' => 'Pins',
      'missed_pin' => 'Missed Pins',
      'allows_mate' => 'Allowed Checkmate',
      'back_rank_mate' => 'Back-Rank Mate',
      'missed_mate' => 'Missed Checkmate',
      'allows_discovered_attack' => 'Allowed Discovered Attacks',
      'missed_discovered_attack' => 'Missed Discovered Attacks',
      'finds_discovered_attack' => 'Discovered Attacks',
      'discovered_attack' => 'Discovered Attacks',
      'trapped_piece' => 'Trapped Pieces',
      'material_loss' => 'Material Loss',
      'missed_tactics' => 'Missed Tactics',
      'material_swing' => 'Material Loss',
      'positional_fallback' => 'Positional Errors',
      _ => motifKey
          .split('_')
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
          .join(' '),
    };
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

  /// Watches all saved opening training progress rows for [username], most
  /// recently practiced first.
  Stream<List<OpeningProgressData>> watchOpeningProgress(String username) {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty) {
      return Stream.value(const <OpeningProgressData>[]);
    }
    return (select(openingProgress)
          ..where((tbl) => tbl.username.equals(normalized))
          ..orderBy([(tbl) => OrderingTerm.desc(tbl.lastPracticedAt)]))
        .watch();
  }

  /// Upserts opening training progress for ([username], [lineId]) in SQLite.
  Future<void> recordOpeningPractice({
    required String username,
    required String lineId,
    required int completedSteps,
    required int totalSteps,
    required bool drillCleared,
    required double accuracy,
    bool isDrillAttempt = false,
    int? practicedAt,
  }) async {
    final normalizedUser = username.trim().toLowerCase();
    final normalizedLineId = lineId.trim();
    if (normalizedUser.isEmpty || normalizedLineId.isEmpty) return;

    final existing = await (select(openingProgress)
          ..where(
            (tbl) =>
                tbl.username.equals(normalizedUser) &
                tbl.lineId.equals(normalizedLineId),
          ))
        .getSingleOrNull();

    final safeTotal =
        totalSteps > 0 ? totalSteps : (existing?.totalSteps ?? 0);
    final clampedCompleted =
        safeTotal > 0 ? completedSteps.clamp(0, safeTotal) : completedSteps;
    final nextCompleted = math.max(
      existing?.completedSteps ?? 0,
      clampedCompleted,
    );
    final countAttempt = drillCleared || isDrillAttempt;
    final nextAttempts =
        (existing?.drillAttempts ?? 0) + (countAttempt ? 1 : 0);
    final nextClears =
        (existing?.drillClears ?? 0) + (drillCleared ? 1 : 0);
    final nextBestAccuracy = math.max(
      existing?.bestAccuracy ?? 0.0,
      accuracy.clamp(0.0, 100.0),
    );
    final ts = practicedAt ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;

    await into(openingProgress).insertOnConflictUpdate(
      OpeningProgressCompanion.insert(
        lineId: normalizedLineId,
        username: normalizedUser,
        completedSteps: Value(nextCompleted),
        totalSteps: Value(safeTotal),
        drillAttempts: Value(nextAttempts),
        drillClears: Value(nextClears),
        bestAccuracy: Value(nextBestAccuracy),
        lastPracticedAt: ts,
      ),
    );
  }

  /// Identifies the user's biggest opening leak across analyzed games in
  /// opening plies (`1..20`), preferring openings played at least twice.
  Future<OpeningLeakSummary?> getTopOpeningLeak(String username) async {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty) return null;

    final rows = await customSelect(
      '''
      SELECT
        COALESCE(NULLIF(TRIM(g.eco_code), ''), 'Unknown') AS eco_code,
        COALESCE(MAX(NULLIF(TRIM(g.opening_name), '')), 'Unknown Opening') AS opening_name,
        COUNT(DISTINCT g.id) AS game_count,
        SUM(CASE WHEN m.classification = 'blunder' THEN 1 ELSE 0 END) AS blunder_count,
        SUM(CASE WHEN m.classification IN ('mistake', 'miss') THEN 1 ELSE 0 END) AS mistake_count,
        COUNT(m.id) AS opening_move_count,
        AVG(m.move_accuracy) AS avg_opening_accuracy,
        SUM(CASE WHEN LOWER(g.user_color) = 'white' THEN 1 ELSE 0 END) AS white_moves,
        SUM(CASE WHEN LOWER(g.user_color) = 'black' THEN 1 ELSE 0 END) AS black_moves
      FROM games g
      INNER JOIN moves m
        ON m.game_id = g.id
        AND m.ply <= 20
        AND (
          (LOWER(g.user_color) = 'white' AND (m.ply % 2) = 1)
          OR
          (LOWER(g.user_color) = 'black' AND (m.ply % 2) = 0)
        )
      WHERE g.username = ?
        AND g.analysis_status = 'done'
      GROUP BY COALESCE(NULLIF(TRIM(g.eco_code), ''), 'Unknown')
      HAVING COUNT(m.id) > 0
      ORDER BY
        CASE WHEN COUNT(DISTINCT g.id) >= 2 THEN 0 ELSE 1 END ASC,
        (
          CAST(
            SUM(CASE WHEN m.classification = 'blunder' THEN 2 WHEN m.classification IN ('mistake', 'miss') THEN 1 ELSE 0 END)
            AS REAL
          ) / COUNT(m.id)
        ) DESC,
        AVG(m.move_accuracy) ASC,
        SUM(CASE WHEN m.classification = 'blunder' THEN 1 ELSE 0 END) DESC,
        COUNT(DISTINCT g.id) DESC,
        eco_code ASC
      LIMIT 1
      ''',
      variables: [Variable.withString(normalized)],
      readsFrom: {games, moves},
    ).get();

    if (rows.isEmpty) return null;
    final row = rows.first;
    final whiteMoves = row.readNullable<int>('white_moves') ?? 0;
    final blackMoves = row.readNullable<int>('black_moves') ?? 0;
    final String? dominantColor = whiteMoves == blackMoves
        ? null
        : (whiteMoves > blackMoves ? 'white' : 'black');

    return OpeningLeakSummary(
      openingName: row.read<String>('opening_name'),
      ecoCode: row.read<String>('eco_code'),
      gameCount: row.readNullable<int>('game_count') ?? 0,
      blunderCount: row.readNullable<int>('blunder_count') ?? 0,
      mistakeCount: row.readNullable<int>('mistake_count') ?? 0,
      avgOpeningAccuracy:
          (row.readNullable<double>('avg_opening_accuracy') ?? 0.0)
              .clamp(0.0, 100.0),
      userColor: dominantColor,
    );
  }
}
