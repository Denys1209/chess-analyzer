import '../../data/db/app_database.dart';

/// A single game's user accuracy data point for the Accuracy Trend chart.
class AccuracyTrendPoint {
  const AccuracyTrendPoint({
    required this.gameId,
    required this.playedAt,
    required this.accuracy,
    required this.result,
    required this.opponentName,
    required this.userColor,
  });

  final int gameId;
  final int playedAt;
  final double accuracy;
  final String result;
  final String opponentName;
  final String userColor;
}

/// Aggregated blunder/mistake/miss counts for a single ECO opening group.
class OpeningBlunderStat {
  const OpeningBlunderStat({
    required this.ecoCode,
    required this.openingName,
    required this.gamesCount,
    required this.blunders,
    required this.mistakes,
    required this.misses,
  });

  final String ecoCode;
  final String openingName;
  final int gamesCount;
  final int blunders;
  final int mistakes;
  final int misses;

  int get totalErrors => blunders + mistakes + misses;
}

/// Aggregated blunder/mistake/miss counts for a game phase:
/// - `'Opening'` (plies 1–20)
/// - `'Middlegame'` (plies 21–50)
/// - `'Endgame'` (plies 51+)
class PhaseBlunderStat {
  const PhaseBlunderStat({
    required this.phase,
    required this.blunders,
    required this.mistakes,
    required this.misses,
    required this.totalMoves,
  });

  final String phase;
  final int blunders;
  final int mistakes;
  final int misses;
  final int totalMoves;

  int get totalErrors => blunders + mistakes + misses;
}

/// A personal tactical puzzle sourced from one of the user's own blunders or misses.
class MistakePuzzle {
  const MistakePuzzle({
    required this.move,
    required this.gameId,
    required this.userColor,
    required this.opponentName,
    required this.playedAt,
    this.openingName,
    this.ecoCode,
  });

  final Move move;
  final int gameId;
  final String userColor;
  final String opponentName;
  final int playedAt;
  final String? openingName;
  final String? ecoCode;
}

/// Complete analytics and puzzle summary for a user's analyzed games.
class InsightsSummary {
  const InsightsSummary({
    required this.accuracyTrend,
    required this.openingStats,
    required this.phaseStats,
    required this.puzzles,
    this.solvedPuzzles = const <MistakePuzzle>[],
    int? totalUnsolvedPuzzlesCount,
    int? totalSolvedPuzzlesCount,
    required this.analyzedGamesCount,
    required this.averageAccuracy,
  })  : _totalUnsolvedPuzzlesCount = totalUnsolvedPuzzlesCount,
        _totalSolvedPuzzlesCount = totalSolvedPuzzlesCount;

  static const InsightsSummary empty = InsightsSummary(
    accuracyTrend: <AccuracyTrendPoint>[],
    openingStats: <OpeningBlunderStat>[],
    phaseStats: <PhaseBlunderStat>[
      PhaseBlunderStat(
        phase: 'Opening',
        blunders: 0,
        mistakes: 0,
        misses: 0,
        totalMoves: 0,
      ),
      PhaseBlunderStat(
        phase: 'Middlegame',
        blunders: 0,
        mistakes: 0,
        misses: 0,
        totalMoves: 0,
      ),
      PhaseBlunderStat(
        phase: 'Endgame',
        blunders: 0,
        mistakes: 0,
        misses: 0,
        totalMoves: 0,
      ),
    ],
    puzzles: <MistakePuzzle>[],
    solvedPuzzles: <MistakePuzzle>[],
    analyzedGamesCount: 0,
    averageAccuracy: 0.0,
  );

  final List<AccuracyTrendPoint> accuracyTrend;
  final List<OpeningBlunderStat> openingStats;
  final List<PhaseBlunderStat> phaseStats;

  /// Unsolved personal mistake puzzles ready to train.
  final List<MistakePuzzle> puzzles;

  /// Personal mistake puzzles the user has already solved (persisted in SQLite).
  final List<MistakePuzzle> solvedPuzzles;
  final int? _totalUnsolvedPuzzlesCount;
  final int? _totalSolvedPuzzlesCount;
  final int analyzedGamesCount;
  final double averageAccuracy;

  int get totalBlundersAndMisses => phaseStats.fold<int>(
        0,
        (sum, stat) => sum + stat.blunders + stat.misses,
      );

  /// Exact count of all unsolved puzzles in SQLite (not capped by `puzzleLimit`).
  int get puzzlesCount => _totalUnsolvedPuzzlesCount ?? puzzles.length;

  /// Exact count of all solved puzzles in SQLite (not capped by `puzzleLimit`).
  int get solvedPuzzlesCount =>
      _totalSolvedPuzzlesCount ?? solvedPuzzles.length;

  bool get isEmpty => analyzedGamesCount == 0;
}
