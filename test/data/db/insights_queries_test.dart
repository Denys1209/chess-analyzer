import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/models/insights_models.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

GamesCompanion _game({
  required String url,
  String username = 'hikaru',
  String userColor = 'white',
  String whitePlayer = 'Hikaru',
  String blackPlayer = 'MagnusCarlsen',
  String result = '1-0',
  String? openingName = 'Sicilian Defense',
  String? ecoCode = 'B90',
  required int playedAt,
}) {
  return GamesCompanion.insert(
    chesscomUrl: url,
    username: username,
    userColor: userColor,
    whitePlayer: whitePlayer,
    blackPlayer: blackPlayer,
    whiteRating: 3200,
    blackRating: 3210,
    result: result,
    timeControl: '180',
    timeClass: 'blitz',
    openingName: Value(openingName),
    ecoCode: Value(ecoCode),
    playedAt: playedAt,
    pgn: '1. e4 c5 1-0',
  );
}

MovesCompanion _move({
  required int gameId,
  required int ply,
  required String classification,
  String? bestMoveUci = 'e2e4',
  String? bestMoveSan = 'e4',
  String uciMove = 'a2a3',
  String sanMove = 'a3',
  String? motifFactsJson,
}) {
  return MovesCompanion.insert(
    gameId: gameId,
    ply: ply,
    fenBefore: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    fenAfter: 'rnbqkbnr/pppppppp/8/8/8/P7/1PPPPPPP/RNBQKBNR b KQkq - 0 1',
    uciMove: uciMove,
    sanMove: sanMove,
    bestMoveUci: Value(bestMoveUci),
    bestMoveSan: Value(bestMoveSan),
    winPctDrop: 12.0,
    moveAccuracy: 40.0,
    classification: classification,
    motifFactsJson: Value(motifFactsJson),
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

  group('Insights SQLite queries', () {
    test('returns empty summary for blank username or unanalyzed games',
        () async {
      expect((await db.getInsightsSummary('')).isEmpty, isTrue);
      expect((await db.getInsightsSummary('hikaru')).isEmpty, isTrue);

      await db.insertGamesIgnoreDuplicates([
        _game(url: 'https://chess.com/game/1', playedAt: 1000),
      ]);

      final pendingOnly = await db.getInsightsSummary('hikaru');
      expect(pendingOnly.isEmpty, isTrue);
      expect(pendingOnly.analyzedGamesCount, 0);
      expect(pendingOnly.puzzles, isEmpty);
    });

    test(
        'computes accuracy trend ordered by playedAt ASC and selects userColor accuracy',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(
          url: 'https://chess.com/game/new',
          userColor: 'black',
          whitePlayer: 'Alireza',
          blackPlayer: 'Hikaru',
          result: '0-1',
          playedAt: 2000,
        ),
        _game(
          url: 'https://chess.com/game/old',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          result: '1-0',
          playedAt: 1000,
        ),
        _game(
          url: 'https://chess.com/game/other',
          username: 'otheruser',
          playedAt: 1500,
        ),
      ]);

      final hikaruGames = await db.getGamesForUser('hikaru');
      final newer = hikaruGames.firstWhere((g) => g.playedAt == 2000);
      final older = hikaruGames.firstWhere((g) => g.playedAt == 1000);
      final other = (await db.getGamesForUser('otheruser')).single;

      await db.saveGameAnalysis(
        gameId: older.id,
        whiteAccuracy: 92.0,
        blackAccuracy: 70.0,
        moveEntries: const [],
      );
      await db.saveGameAnalysis(
        gameId: newer.id,
        whiteAccuracy: 65.0,
        blackAccuracy: 84.0,
        moveEntries: const [],
      );
      await db.saveGameAnalysis(
        gameId: other.id,
        whiteAccuracy: 50.0,
        blackAccuracy: 50.0,
        moveEntries: const [],
      );

      final summary = await db.getInsightsSummary('HIKARU');
      expect(summary.analyzedGamesCount, 2);
      expect(summary.averageAccuracy, closeTo(88.0, 0.001));
      expect(summary.accuracyTrend, hasLength(2));

      expect(summary.accuracyTrend[0].gameId, older.id);
      expect(summary.accuracyTrend[0].accuracy, closeTo(92.0, 0.001));
      expect(summary.accuracyTrend[0].opponentName, 'Carlsen');
      expect(summary.accuracyTrend[0].userColor, 'white');

      expect(summary.accuracyTrend[1].gameId, newer.id);
      expect(summary.accuracyTrend[1].accuracy, closeTo(84.0, 0.001));
      expect(summary.accuracyTrend[1].opponentName, 'Alireza');
      expect(summary.accuracyTrend[1].userColor, 'black');
    });

    test(
        'buckets exact phase boundaries (1-20, 21-50, 51+) and counts only user moves',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(
          url: 'https://chess.com/game/white',
          userColor: 'white',
          playedAt: 1000,
        ),
        _game(
          url: 'https://chess.com/game/black',
          userColor: 'black',
          whitePlayer: 'Opponent',
          blackPlayer: 'Hikaru',
          playedAt: 2000,
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      final whiteGame = games.firstWhere((g) => g.userColor == 'white');
      final blackGame = games.firstWhere((g) => g.userColor == 'black');

      // White user: odd plies are user's moves, even plies are opponent's moves.
      await db.saveGameAnalysis(
        gameId: whiteGame.id,
        whiteAccuracy: 80.0,
        blackAccuracy: 80.0,
        moveEntries: [
          _move(gameId: whiteGame.id, ply: 1, classification: 'blunder'), // Opening (user)
          _move(gameId: whiteGame.id, ply: 2, classification: 'blunder'), // Opponent -> ignored
          _move(gameId: whiteGame.id, ply: 21, classification: 'miss'), // Middlegame (user)
          _move(gameId: whiteGame.id, ply: 22, classification: 'miss'), // Opponent -> ignored
          _move(gameId: whiteGame.id, ply: 51, classification: 'mistake'), // Endgame (user)
          _move(gameId: whiteGame.id, ply: 52, classification: 'blunder'), // Opponent -> ignored
        ],
      );

      // Black user: even plies are user's moves, odd plies are opponent's moves.
      await db.saveGameAnalysis(
        gameId: blackGame.id,
        whiteAccuracy: 85.0,
        blackAccuracy: 75.0,
        moveEntries: [
          _move(gameId: blackGame.id, ply: 19, classification: 'blunder'), // Opponent -> ignored
          _move(gameId: blackGame.id, ply: 20, classification: 'mistake'), // Opening boundary (user)
          _move(gameId: blackGame.id, ply: 50, classification: 'blunder'), // Middlegame boundary (user)
          _move(gameId: blackGame.id, ply: 51, classification: 'miss'), // Opponent -> ignored
          _move(gameId: blackGame.id, ply: 52, classification: 'miss'), // Endgame (user)
        ],
      );

      final summary = await db.getInsightsSummary('hikaru');
      expect(summary.phaseStats.map((p) => p.phase).toList(), [
        'Opening',
        'Middlegame',
        'Endgame',
      ]);

      final opening = summary.phaseStats[0];
      expect(opening.blunders, 1); // ply 1
      expect(opening.mistakes, 1); // ply 20
      expect(opening.misses, 0);
      expect(opening.totalMoves, 2);

      final middle = summary.phaseStats[1];
      expect(middle.blunders, 1); // ply 50
      expect(middle.misses, 1); // ply 21
      expect(middle.mistakes, 0);
      expect(middle.totalMoves, 2);

      final endgame = summary.phaseStats[2];
      expect(endgame.blunders, 0);
      expect(endgame.misses, 1); // ply 52
      expect(endgame.mistakes, 1); // ply 51
      expect(endgame.totalMoves, 2);

      expect(summary.totalBlundersAndMisses, 4);
    });

    test('groups openings by ecoCode and sorts by total errors descending',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(
          url: 'https://chess.com/game/o1',
          ecoCode: 'B90',
          openingName: 'Sicilian Najdorf',
          playedAt: 1000,
        ),
        _game(
          url: 'https://chess.com/game/o2',
          ecoCode: 'B90',
          openingName: 'Sicilian Najdorf',
          playedAt: 1100,
        ),
        _game(
          url: 'https://chess.com/game/o3',
          ecoCode: 'C65',
          openingName: 'Ruy Lopez Berlin',
          playedAt: 1200,
        ),
        _game(
          url: 'https://chess.com/game/o4',
          ecoCode: null,
          openingName: null,
          playedAt: 1300,
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      final g1 = games.firstWhere((g) => g.playedAt == 1000);
      final g2 = games.firstWhere((g) => g.playedAt == 1100);
      final g3 = games.firstWhere((g) => g.playedAt == 1200);
      final g4 = games.firstWhere((g) => g.playedAt == 1300);

      await db.saveGameAnalysis(
        gameId: g1.id,
        whiteAccuracy: 80,
        blackAccuracy: 80,
        moveEntries: [
          _move(gameId: g1.id, ply: 3, classification: 'blunder'),
          _move(gameId: g1.id, ply: 4, classification: 'blunder'), // opponent
        ],
      );
      await db.saveGameAnalysis(
        gameId: g2.id,
        whiteAccuracy: 82,
        blackAccuracy: 80,
        moveEntries: [
          _move(gameId: g2.id, ply: 5, classification: 'miss'),
          _move(gameId: g2.id, ply: 7, classification: 'mistake'),
        ],
      );
      await db.saveGameAnalysis(
        gameId: g3.id,
        whiteAccuracy: 95,
        blackAccuracy: 90,
        moveEntries: [
          _move(gameId: g3.id, ply: 3, classification: 'best'),
        ],
      );
      await db.saveGameAnalysis(
        gameId: g4.id,
        whiteAccuracy: 70,
        blackAccuracy: 80,
        moveEntries: [
          _move(gameId: g4.id, ply: 3, classification: 'blunder'),
        ],
      );

      final summary = await db.getInsightsSummary('hikaru');
      expect(summary.openingStats, hasLength(3));

      expect(summary.openingStats[0].ecoCode, 'B90');
      expect(summary.openingStats[0].openingName, 'Sicilian Najdorf');
      expect(summary.openingStats[0].gamesCount, 2);
      expect(summary.openingStats[0].blunders, 1);
      expect(summary.openingStats[0].misses, 1);
      expect(summary.openingStats[0].mistakes, 1);
      expect(summary.openingStats[0].totalErrors, 3);

      expect(summary.openingStats[1].ecoCode, 'Unknown');
      expect(summary.openingStats[1].openingName, 'Unknown Opening');
      expect(summary.openingStats[1].blunders, 1);

      expect(summary.openingStats[2].ecoCode, 'C65');
      expect(summary.openingStats[2].totalErrors, 0);
    });

    test(
        'mistake puzzle queue returns only user blunders & misses with bestMoveUci ordered by playedAt DESC, ply ASC',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(
          url: 'https://chess.com/game/p1',
          userColor: 'white',
          playedAt: 1000,
        ),
        _game(
          url: 'https://chess.com/game/p2',
          userColor: 'black',
          whitePlayer: 'Caruana',
          blackPlayer: 'Hikaru',
          playedAt: 2000,
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      final older = games.firstWhere((g) => g.playedAt == 1000);
      final newer = games.firstWhere((g) => g.playedAt == 2000);

      await db.saveGameAnalysis(
        gameId: older.id,
        whiteAccuracy: 75,
        blackAccuracy: 85,
        moveEntries: [
          _move(gameId: older.id, ply: 5, classification: 'blunder', bestMoveUci: 'd2d4'),
          _move(gameId: older.id, ply: 7, classification: 'miss', bestMoveUci: ''), // empty -> excluded
          _move(gameId: older.id, ply: 9, classification: 'blunder', bestMoveUci: null), // null -> excluded
          _move(gameId: older.id, ply: 11, classification: 'mistake', bestMoveUci: 'c2c4'), // mistake -> excluded
          _move(gameId: older.id, ply: 6, classification: 'blunder', bestMoveUci: 'e7e5'), // opponent -> excluded
        ],
      );

      await db.saveGameAnalysis(
        gameId: newer.id,
        whiteAccuracy: 88,
        blackAccuracy: 72,
        moveEntries: [
          _move(gameId: newer.id, ply: 10, classification: 'miss', bestMoveUci: 'g8f6'),
          _move(gameId: newer.id, ply: 4, classification: 'blunder', bestMoveUci: 'd7d5'),
          _move(gameId: newer.id, ply: 3, classification: 'blunder', bestMoveUci: 'e2e4'), // opponent -> excluded
        ],
      );

      final summary = await db.getInsightsSummary('hikaru');
      expect(summary.puzzles, hasLength(3));

      // Newer game first, ordered by ply ASC: ply 4, ply 10; then older game ply 5.
      expect(summary.puzzles[0].gameId, newer.id);
      expect(summary.puzzles[0].move.ply, 4);
      expect(summary.puzzles[0].opponentName, 'Caruana');

      expect(summary.puzzles[1].gameId, newer.id);
      expect(summary.puzzles[1].move.ply, 10);

      expect(summary.puzzles[2].gameId, older.id);
      expect(summary.puzzles[2].move.ply, 5);
    });

    test('watchInsightsSummary reactively emits when new analysis is saved',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(url: 'https://chess.com/game/reactive', playedAt: 3000),
      ]);
      final stored = (await db.getGamesForUser('hikaru')).single;

      final stream = db.watchInsightsSummary('hikaru');
      final future = expectLater(
        stream,
        emitsInOrder([
          isA<InsightsSummary>().having((s) => s.analyzedGamesCount, 'count', 0),
          isA<InsightsSummary>()
              .having((s) => s.analyzedGamesCount, 'count', 1)
              .having((s) => s.puzzlesCount, 'puzzles', 1),
        ]),
      );

      await pumpEventQueue();
      await db.saveGameAnalysis(
        gameId: stored.id,
        whiteAccuracy: 86.5,
        blackAccuracy: 82.0,
        moveEntries: [
          _move(gameId: stored.id, ply: 3, classification: 'blunder', bestMoveUci: 'g1f3'),
        ],
      );

      await future;
    });

    test(
        'opening aggregation prefers real openingName over null/empty rows in same ECO group',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(
          url: 'https://chess.com/game/eco1',
          ecoCode: 'B90',
          openingName: 'Sicilian Najdorf',
          playedAt: 1000,
        ),
        _game(
          url: 'https://chess.com/game/eco2',
          ecoCode: 'B90',
          openingName: null,
          playedAt: 2000,
        ),
        _game(
          url: 'https://chess.com/game/eco3',
          ecoCode: 'B90',
          openingName: '   ',
          playedAt: 3000,
        ),
      ]);
      final games = await db.getGamesForUser('hikaru');
      for (final g in games) {
        await db.saveGameAnalysis(
          gameId: g.id,
          whiteAccuracy: 85.0,
          blackAccuracy: 80.0,
          moveEntries: const [],
        );
      }

      final summary = await db.getInsightsSummary('hikaru');
      expect(summary.openingStats, hasLength(1));
      expect(summary.openingStats.single.ecoCode, 'B90');
      expect(summary.openingStats.single.openingName, 'Sicilian Najdorf');
      expect(summary.openingStats.single.gamesCount, 3);
    });

    test('getInsightsSummary respects puzzleLimit to cap memory usage',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(url: 'https://chess.com/game/lim1', playedAt: 1000),
      ]);
      final g = (await db.getGamesForUser('hikaru')).single;
      await db.saveGameAnalysis(
        gameId: g.id,
        whiteAccuracy: 60.0,
        blackAccuracy: 80.0,
        moveEntries: [
          _move(gameId: g.id, ply: 1, classification: 'blunder'),
          _move(gameId: g.id, ply: 3, classification: 'blunder'),
          _move(gameId: g.id, ply: 5, classification: 'miss'),
          _move(gameId: g.id, ply: 7, classification: 'blunder'),
        ],
      );

      final limited = await db.getInsightsSummary('hikaru', puzzleLimit: 2);
      expect(limited.puzzles, hasLength(2));
      expect(limited.puzzles.map((p) => p.move.ply).toList(), [1, 3]);
    });

    test(
        'aggregates motifStats, prevMoveUci, errorsPer100Moves, errorsPerGame, and solvedTodayCount',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(
          url: 'https://chess.com/game/rich1',
          userColor: 'white',
          ecoCode: 'B90',
          openingName: 'Sicilian Najdorf',
          playedAt: 1000,
        ),
        _game(
          url: 'https://chess.com/game/rich2',
          userColor: 'black',
          ecoCode: 'B90',
          openingName: 'Sicilian Najdorf',
          playedAt: 2000,
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      final whiteGame = games.firstWhere((g) => g.userColor == 'white');
      final blackGame = games.firstWhere((g) => g.userColor == 'black');

      await db.saveGameAnalysis(
        gameId: whiteGame.id,
        whiteAccuracy: 75.0,
        blackAccuracy: 82.0,
        moveEntries: [
          _move(
            gameId: whiteGame.id,
            ply: 1,
            classification: 'book',
            uciMove: 'e2e4',
            motifFactsJson: '{"motif":"book"}',
          ),
          _move(
            gameId: whiteGame.id,
            ply: 2,
            classification: 'best',
            uciMove: 'c7c5', // opponent move before ply 3
          ),
          _move(
            gameId: whiteGame.id,
            ply: 3,
            classification: 'blunder',
            uciMove: 'd1h5',
            bestMoveUci: 'g1f3',
            motifFactsJson: '{"motif":"hangs_piece","piece":"queen"}',
          ),
          _move(
            gameId: whiteGame.id,
            ply: 4,
            classification: 'blunder', // opponent blunder -> ignored in motifStats
            uciMove: 'g7g6',
            motifFactsJson: '{"motif":"allows_mate"}',
          ),
          _move(
            gameId: whiteGame.id,
            ply: 51,
            classification: 'miss',
            uciMove: 'a2a3',
            bestMoveUci: 'e4e5',
            motifFactsJson: '{"motif":"hangs_piece"}',
          ),
          _move(
            gameId: whiteGame.id,
            ply: 53,
            classification: 'best',
            uciMove: 'b2b3',
          ),
        ],
      );

      await db.saveGameAnalysis(
        gameId: blackGame.id,
        whiteAccuracy: 88.0,
        blackAccuracy: 78.0,
        moveEntries: [
          _move(
            gameId: blackGame.id,
            ply: 21,
            classification: 'best',
            uciMove: 'f1c4', // opponent move before ply 22
          ),
          _move(
            gameId: blackGame.id,
            ply: 22,
            classification: 'mistake',
            uciMove: 'b8c6',
            motifFactsJson: '{"motif":"allows_fork"}',
          ),
        ],
      );

      final whiteMoves = await db.getMovesForGame(whiteGame.id);
      final ply3 = whiteMoves.firstWhere((m) => m.ply == 3);
      final ply51 = whiteMoves.firstWhere((m) => m.ply == 51);

      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final twoDaysAgoSec = nowSec - 2 * 86400;

      // Mark ply 3 solved today via recordPuzzleSolve; ply 51 solved 2 days ago.
      await db.recordPuzzleSolve(
        moveId: ply3.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: nowSec,
      );
      await db.recordPuzzleSolve(
        moveId: ply51.id,
        attempts: 2,
        hintsUsed: 1,
        solvedAt: twoDaysAgoSec,
      );

      final summary = await db.getInsightsSummary('hikaru');

      // Motif stats: 2 hangs_piece (66.7%), 1 allows_fork (33.3%); book & opponent excluded.
      expect(summary.motifStats, hasLength(2));
      expect(summary.motifStats[0].motif, 'hangs_piece');
      expect(summary.motifStats[0].label, 'Hanging Pieces');
      expect(summary.motifStats[0].count, 2);
      expect(summary.motifStats[0].percentage, closeTo(66.667, 0.01));
      expect(summary.motifStats[1].motif, 'allows_fork');
      expect(summary.motifStats[1].label, 'Allowed Forks');
      expect(summary.motifStats[1].count, 1);
      expect(summary.motifStats[1].percentage, closeTo(33.333, 0.01));

      // Phase errorsPer100Moves:
      // Opening: 1 error (ply 3) / 2 user moves (ply 1, 3) -> 50.0
      // Middlegame: 1 error (ply 22) / 1 user move (ply 22) -> 100.0
      // Endgame: 1 error (ply 51) / 2 user moves (ply 51, 53) -> 50.0
      expect(summary.phaseStats[0].errorsPer100Moves, closeTo(50.0, 0.01));
      expect(summary.phaseStats[1].errorsPer100Moves, closeTo(100.0, 0.01));
      expect(summary.phaseStats[2].errorsPer100Moves, closeTo(50.0, 0.01));

      // Opening errorsPerGame + whiteErrors/blackErrors:
      // B90 has 2 games, 3 total errors -> 1.5 err/game (2 white, 1 black).
      final b90 = summary.openingStats.single;
      expect(b90.errorsPerGame, closeTo(1.5, 0.01));
      expect(b90.whiteErrors, 2);
      expect(b90.blackErrors, 1);

      // Solved today count: only ply3 was solved today.
      expect(summary.solvedTodayCount, 1);

      // ply3 is scheduled in the future (+1d) -> stays in solvedPuzzles with prevMoveUci.
      expect(summary.solvedPuzzles, hasLength(1));
      final solvedPly3 = summary.solvedPuzzles.single;
      expect(solvedPly3.move.id, ply3.id);
      expect(solvedPly3.prevMoveUci, 'c7c5');
      expect(solvedPly3.attempts, 1);
      expect(solvedPly3.hintsUsed, 0);
      expect(solvedPly3.streak, 1);
      expect(solvedPly3.nextReviewAt, nowSec + 86400);

      // ply51 was solved 2 days ago (+1d = yesterday <= now) -> resurfaces in puzzles (To Solve)!
      expect(summary.puzzles, hasLength(1));
      final duePly51 = summary.puzzles.single;
      expect(duePly51.move.id, ply51.id);
      expect(duePly51.prevMoveUci, isNull); // no ply 50 in DB
      expect(duePly51.attempts, 2);
      expect(duePly51.hintsUsed, 1);
      expect(duePly51.streak, 1);
    });

    test(
        'resurfaces due spaced-repetition puzzles ahead of fresh backlog and splits material_swing / allows_skewer labels',
        () async {
      await db.insertGamesIgnoreDuplicates([
        _game(
          url: 'https://chess.com/game/sr_old',
          userColor: 'white',
          playedAt: 1000,
        ),
        _game(
          url: 'https://chess.com/game/sr_new',
          userColor: 'white',
          playedAt: 2000,
        ),
      ]);

      final games = await db.getGamesForUser('hikaru');
      final older = games.firstWhere((g) => g.playedAt == 1000);
      final newer = games.firstWhere((g) => g.playedAt == 2000);

      await db.saveGameAnalysis(
        gameId: older.id,
        whiteAccuracy: 70.0,
        blackAccuracy: 80.0,
        moveEntries: [
          _move(
            gameId: older.id,
            ply: 3,
            classification: 'blunder',
            bestMoveUci: 'g1f3',
            motifFactsJson: '{"motif":"material_swing","materialDelta":-3}',
          ),
          _move(
            gameId: older.id,
            ply: 5,
            classification: 'miss',
            bestMoveUci: 'd2d4',
            motifFactsJson: '{"motif":"material_swing","materialDelta":4}',
          ),
        ],
      );
      await db.saveGameAnalysis(
        gameId: newer.id,
        whiteAccuracy: 72.0,
        blackAccuracy: 80.0,
        moveEntries: [
          _move(
            gameId: newer.id,
            ply: 3,
            classification: 'blunder',
            bestMoveUci: 'e2e4',
            motifFactsJson: '{"motif":"allows_skewer"}',
          ),
        ],
      );

      final olderMoves = await db.getMovesForGame(older.id);
      final newerMoves = await db.getMovesForGame(newer.id);
      final dueMove = olderMoves.firstWhere((m) => m.ply == 3);
      final futureMove = olderMoves.firstWhere((m) => m.ply == 5);
      final freshNewerMove = newerMoves.single;

      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      // Make older game's ply 3 due (solved 3 days ago -> next_review_at 2 days ago).
      await db.recordPuzzleSolve(
        moveId: dueMove.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: nowSec - 3 * 86400,
      );
      // Make older game's ply 5 scheduled in future (solved now -> +1 day).
      await db.recordPuzzleSolve(
        moveId: futureMove.id,
        attempts: 1,
        hintsUsed: 0,
        solvedAt: nowSec,
      );

      final summary = await db.getInsightsSummary('hikaru');

      // Due puzzle from older game sorts AHEAD of fresh backlog puzzle from newer game!
      expect(summary.puzzles.map((p) => p.move.id).toList(), [
        dueMove.id,
        freshNewerMove.id,
      ]);
      expect(summary.puzzlesCount, 2);

      // Only the future-scheduled puzzle is in solvedPuzzles.
      expect(summary.solvedPuzzles.map((p) => p.move.id).toList(), [
        futureMove.id,
      ]);
      expect(summary.solvedPuzzlesCount, 1);

      // Motif labels: material_swing split cleanly & allows_skewer normalized.
      final byMotif = {for (final s in summary.motifStats) s.motif: s};
      expect(byMotif['material_loss']?.label, 'Material Loss');
      expect(byMotif['missed_tactics']?.label, 'Missed Tactics');
      expect(byMotif['allows_skewer']?.label, 'Allowed Skewers');
    });
  });
}
