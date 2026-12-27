import 'dart:math' as math;

/// Centipawn clamp applied when converting forced mate scores to centipawns.
const int mateCpClamp = 10000;

/// Converts White-perspective centipawn or mate evaluation to a clamped
/// White-perspective centipawn integer.
///
/// Positive [mateWhite] clamps to `+10000`; negative [mateWhite] clamps to
/// `-10000`. When [mateWhite] is `0` (side-to-move is already checkmated),
/// returns `-10000` if [isWhiteToMove] is `true` (White is mated), `+10000`
/// if [isWhiteToMove] is `false` (Black is mated), or falls back to
/// [cpWhite] (or `0`) when [isWhiteToMove] is omitted.
int evalToWhiteCp({
  int? cpWhite,
  int? mateWhite,
  bool? isWhiteToMove,
}) {
  if (mateWhite != null) {
    if (mateWhite > 0) return mateCpClamp;
    if (mateWhite < 0) return -mateCpClamp;
    if (isWhiteToMove != null) {
      return isWhiteToMove ? -mateCpClamp : mateCpClamp;
    }
    return cpWhite ?? 0;
  }
  return cpWhite ?? 0;
}

/// Normalizes a side-to-move centipawn score from UCI into White's perspective.
int normalizeToWhiteCp(int rawCp, {required bool isWhiteToMove}) {
  return isWhiteToMove ? rawCp : -rawCp;
}

/// Normalizes a side-to-move mate-in-N score from UCI into White's perspective.
int normalizeToWhiteMate(int rawMate, {required bool isWhiteToMove}) {
  return isWhiteToMove ? rawMate : -rawMate;
}

/// Converts a White-perspective centipawn score into White's expected Win%
/// in `[0.0, 100.0]`.
double cpToWinPct(int cp) {
  return 50.0 + 50.0 * (2.0 / (1.0 + math.exp(-0.00368208 * cp)) - 1.0);
}

/// Returns the expected Win% for the specified player ([isWhite]) given a
/// White-perspective centipawn score [whiteCp].
double playerWinPct(int whiteCp, {required bool isWhite}) {
  final whiteWinPct = cpToWinPct(whiteCp);
  return isWhite ? whiteWinPct : 100.0 - whiteWinPct;
}

/// Computes single-move accuracy in `[0.0, 100.0]` from [winPctDrop].
double moveAccuracy(double winPctDrop) {
  final clampedDrop = math.max(0.0, winPctDrop);
  final raw = 103.1668 * math.exp(-0.04354 * clampedDrop) - 3.1669;
  return raw.clamp(0.0, 100.0).toDouble();
}

/// Computes game-level accuracy in `[0.0, 100.0]` using Lichess's open-source
/// aggregation method: the average of the **volatility-weighted mean** and the
/// **harmonic mean** of a player's per-move accuracies.
///
/// [whiteWinPcts] contains White's Win% starting from the initial position
/// (`50.0`) followed by White's Win% after each ply (`length == plies + 1`).
/// [moveAccuracies] contains each ply's `(isWhite, accuracy)` in ply order.
double lichessGameAccuracy({
  required List<double> whiteWinPcts,
  required List<({bool isWhite, double accuracy})> moveAccuracies,
  required bool forWhite,
}) {
  final totalPlies = moveAccuracies.length;
  if (totalPlies == 0) return 100.0;

  // Lichess sliding-window size: clamp(round(plies / 10), 2, 8).
  final windowSize = (totalPlies / 10).round().clamp(2, 8);
  final winSeries = whiteWinPcts.length >= totalPlies + 1
      ? whiteWinPcts
      : <double>[
          ...whiteWinPcts,
          ...List<double>.filled(
            (totalPlies + 1) - whiteWinPcts.length,
            whiteWinPcts.isEmpty ? 50.0 : whiteWinPcts.last,
          ),
        ];

  double weightedSum = 0.0;
  double totalWeight = 0.0;
  double inverseSum = 0.0;
  int playerMoveCount = 0;

  for (var i = 0; i < totalPlies; i++) {
    final entry = moveAccuracies[i];
    if (entry.isWhite != forWhite) continue;

    final end = math.max(windowSize, i + 2).clamp(1, winSeries.length);
    final start = math.max(0, end - windowSize);
    final sigma = _stdDev(winSeries, start, end);
    final weight = sigma.clamp(0.5, 12.0);

    final clampedAcc = entry.accuracy.clamp(0.0, 100.0);
    weightedSum += weight * clampedAcc;
    totalWeight += weight;
    inverseSum += 1.0 / math.max(clampedAcc, 0.01);
    playerMoveCount++;
  }

  if (playerMoveCount == 0 || totalWeight <= 0.0) return 100.0;

  final weightedMean = weightedSum / totalWeight;
  final harmonicMean = playerMoveCount / inverseSum;
  return ((weightedMean + harmonicMean) / 2.0).clamp(0.0, 100.0).toDouble();
}

double _stdDev(List<double> values, int start, int end) {
  final count = end - start;
  if (count <= 1) return 0.0;
  double sum = 0.0;
  for (var i = start; i < end; i++) {
    sum += values[i];
  }
  final mean = sum / count;
  double varianceSum = 0.0;
  for (var i = start; i < end; i++) {
    final diff = values[i] - mean;
    varianceSum += diff * diff;
  }
  return math.sqrt(varianceSum / count);
}
