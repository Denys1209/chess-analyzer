import 'package:flutter/foundation.dart';

/// A single ply inside an offline opening line, with dynamically computed FENs.
@immutable
class OpeningStep {
  const OpeningStep({
    required this.ply,
    required this.uci,
    required this.san,
    required this.fenBefore,
    required this.fenAfter,
    required this.idea,
    required this.isUserMove,
  });

  /// 1-based ply index (`1` = White's move 1, `2` = Black's move 1, etc.).
  final int ply;
  final String uci;
  final String san;
  final String fenBefore;
  final String fenAfter;
  final String idea;
  final bool isUserMove;

  /// Fullmove number (`1`, `2`, `3`, ...).
  int get moveNumber => (ply + 1) ~/ 2;

  /// Whether this ply is played by White.
  bool get isWhiteMove => ply.isOdd;

  /// Compact chess notation label, e.g. `1. e4` or `1... e5`.
  String get moveLabel => isWhiteMove ? '$moveNumber. $san' : '$moveNumber... $san';

  /// Origin square of [uci], e.g. `e2`.
  String get fromSquare => uci.length >= 2 ? uci.substring(0, 2) : '';

  /// Destination square of [uci], e.g. `e4`.
  String get toSquare => uci.length >= 4 ? uci.substring(2, 4) : '';
}

/// A named variation line inside an [OpeningCourse].
@immutable
class OpeningLine {
  const OpeningLine({
    required this.id,
    required this.name,
    required this.description,
    required this.steps,
  });

  final String id;
  final String name;
  final String description;
  final List<OpeningStep> steps;

  /// Total number of plies in this line.
  int get totalSteps => steps.length;

  /// Number of moves the user plays in Drill mode.
  int get userMoveCount => steps.where((s) => s.isUserMove).length;

  /// Compact PGN-style preview of the first [maxPlies] plies, e.g.
  /// `1. e4 e5 2. Nf3 Nc6 3. Bc4`.
  String previewMoves({int maxPlies = 6}) {
    final limit = steps.length < maxPlies ? steps.length : maxPlies;
    final parts = <String>[];
    for (var i = 0; i < limit; i++) {
      final step = steps[i];
      if (step.isWhiteMove) {
        parts.add('${step.moveNumber}. ${step.san}');
      } else {
        parts.add(step.san);
      }
    }
    return parts.join(' ');
  }
}

/// A curated offline opening course containing multiple trainable lines.
@immutable
class OpeningCourse {
  const OpeningCourse({
    required this.id,
    required this.name,
    required this.eco,
    required this.side,
    required this.difficulty,
    required this.tagline,
    required this.lines,
  });

  final String id;
  final String name;
  final String eco;

  /// `"white"` or `"black"`.
  final String side;

  /// `"Beginner"`, `"Intermediate"`, or `"Club"`.
  final String difficulty;
  final String tagline;
  final List<OpeningLine> lines;

  bool get isWhite => side.toLowerCase() == 'white';

  /// Preview string from the primary line.
  String get firstLinePreview =>
      lines.isNotEmpty ? lines.first.previewMoves(maxPlies: 6) : '';
}

/// Domain summary of a user's saved practice progress for one [OpeningLine].
@immutable
class OpeningProgressRecord {
  const OpeningProgressRecord({
    required this.lineId,
    required this.username,
    required this.completedSteps,
    required this.totalSteps,
    required this.drillAttempts,
    required this.drillClears,
    required this.bestAccuracy,
    required this.lastPracticedAt,
  });

  final String lineId;
  final String username;
  final int completedSteps;
  final int totalSteps;
  final int drillAttempts;
  final int drillClears;
  final double bestAccuracy;
  final int lastPracticedAt;

  /// Whether the user has completed a memory drill for this line.
  bool get isDrillMastered => drillClears > 0;

  /// Whether the user has walked through all steps in Learn mode.
  bool get isLearned => totalSteps > 0 && completedSteps >= totalSteps;

  /// Overall mastery fraction in `[0.0, 1.0]`:
  /// - Drill cleared = 100%
  /// - Otherwise Learn progress contributes up to 50%.
  double get masteryFraction {
    if (isDrillMastered) return 1.0;
    if (totalSteps <= 0) return 0.0;
    final learnRatio = (completedSteps / totalSteps).clamp(0.0, 1.0);
    return learnRatio * 0.5;
  }
}

/// Summary of the user's weakest opening from analyzed Chess.com games
/// (computed over opening plies `1..20`).
@immutable
class OpeningLeakSummary {
  const OpeningLeakSummary({
    required this.openingName,
    required this.ecoCode,
    required this.gameCount,
    required this.blunderCount,
    required this.avgOpeningAccuracy,
    this.mistakeCount = 0,
    this.userColor,
  });

  final String openingName;
  final String ecoCode;
  final int gameCount;
  final int blunderCount;
  final int mistakeCount;
  final double avgOpeningAccuracy;

  /// Dominant side the user plays in this opening (`"white"` or `"black"`), if known.
  final String? userColor;

  /// Total blunders + mistakes in the opening phase.
  int get totalErrors => blunderCount + mistakeCount;
}
