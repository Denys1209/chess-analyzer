import 'dart:math' as math;

/// Centipawn clamp applied when converting forced mate scores to centipawns.
const int mateCpClamp = 10000;

/// Converts White-perspective centipawn or mate evaluation to a clamped
/// White-perspective centipawn integer.
///
/// Positive [mateWhite] clamps to `+10000`; negative [mateWhite] clamps to
/// `-10000`. Falls back to [cpWhite] (or `0` if both are null).
int evalToWhiteCp({int? cpWhite, int? mateWhite}) {
  if (mateWhite != null) {
    if (mateWhite > 0) return mateCpClamp;
    if (mateWhite < 0) return -mateCpClamp;
    return 0;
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
