/// Thresholds and constants used by the deterministic move classifier.
abstract final class ClassificationThresholds {
  /// Maximum ply (inclusive) eligible for ECO opening book classification.
  static const int bookMaxPly = 16;

  /// Maximum Win% drop (exclusive) for a sacrifice to qualify as Brilliant.
  static const double brilliantMaxWinPctDrop = 2.0;

  /// Maximum pre-move Win% (exclusive) for a Brilliant move (must not already
  /// be completely winning before the sacrifice).
  static const double brilliantMaxPreMoveWinPct = 85.0;

  /// Minimum MultiPV #1 vs #2 Win% gap (inclusive) for a Great (only) move.
  static const double greatMinMultiPvGap = 15.0;

  /// Minimum opponent previous Win% drop (inclusive) to flag a missed tactic.
  static const double missMinOpponentPrevWinPctDrop = 15.0;

  /// Minimum current player Win% drop (inclusive) to flag a Miss.
  static const double missMinCurrentWinPctDrop = 12.0;

  /// Standard Win% drop upper bounds (exclusive).
  static const double bestMaxWinPctDrop = 1.0;
  static const double excellentMaxWinPctDrop = 2.5;
  static const double goodMaxWinPctDrop = 5.0;
  static const double inaccuracyMaxWinPctDrop = 10.0;
  static const double mistakeMaxWinPctDrop = 20.0;
}
