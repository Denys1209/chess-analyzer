import 'package:drift/drift.dart';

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

@DriftDatabase(tables: [Games, Moves])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? openDatabaseConnection());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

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
}
