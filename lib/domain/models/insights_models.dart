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

/// Aggregated count and share of user errors attributed to a tactical/positional motif.
class MotifBlunderStat {
  const MotifBlunderStat({
    required this.motif,
    required this.label,
    required this.count,
    required this.percentage,
  });

  final String motif;
  final String label;
  final int count;
  final double percentage;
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
    this.whiteErrors = 0,
    this.blackErrors = 0,
  });

  final String ecoCode;
  final String openingName;
  final int gamesCount;
  final int blunders;
  final int mistakes;
  final int misses;
  final int whiteErrors;
  final int blackErrors;

  int get totalErrors => blunders + mistakes + misses;

  double get errorsPerGame => gamesCount > 0 ? totalErrors / gamesCount : 0.0;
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

  double get errorsPer100Moves =>
      totalMoves > 0 ? (totalErrors / totalMoves) * 100.0 : 0.0;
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
    this.prevMoveUci,
    this.attempts = 0,
    this.hintsUsed = 0,
    this.streak = 0,
    this.nextReviewAt,
  });

  final Move move;
  final int gameId;
  final String userColor;
  final String opponentName;
  final int playedAt;
  final String? openingName;
  final String? ecoCode;
  final String? prevMoveUci;
  final int attempts;
  final int hintsUsed;
  final int streak;
  final int? nextReviewAt;
}

/// Complete analytics and puzzle summary for a user's analyzed games.
class InsightsSummary {
  const InsightsSummary({
    required this.accuracyTrend,
    required this.openingStats,
    required this.phaseStats,
    required this.puzzles,
    this.solvedPuzzles = const <MistakePuzzle>[],
    this.motifStats = const <MotifBlunderStat>[],
    this.solvedTodayCount = 0,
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
    motifStats: <MotifBlunderStat>[],
    solvedTodayCount: 0,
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

  /// Breakdown of user errors by detected tactical/positional motif.
  final List<MotifBlunderStat> motifStats;

  /// Number of personal mistake puzzles solved since local midnight today.
  final int solvedTodayCount;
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
