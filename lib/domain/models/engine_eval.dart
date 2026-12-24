/// A single principal variation line returned by a UCI chess engine.
class EngineLine {
  const EngineLine({
    required this.rank,
    this.cpWhite,
    this.mateWhite,
    this.pvUci = const <String>[],
  });

  /// 1-based MultiPV rank (`1` = best line, `2` = second best line).
  final int rank;

  /// Centipawn evaluation normalized to White's perspective, if not a mate.
  final int? cpWhite;

  /// Forced mate-in-N moves normalized to White's perspective, if applicable.
  final int? mateWhite;

  /// Sequence of UCI moves in this principal variation.
  final List<String> pvUci;

  /// First move of this line in UCI format, if available.
  String? get firstMoveUci => pvUci.isNotEmpty ? pvUci.first : null;

  @override
  String toString() =>
      'EngineLine(rank: $rank, cpWhite: $cpWhite, mateWhite: $mateWhite, pv: ${pvUci.join(' ')})';
}

/// Complete MultiPV evaluation result for a single board position.
class EngineEval {
  const EngineEval({
    required this.bestMoveUci,
    required this.primary,
    this.secondary,
  });

  /// Engine's chosen best move in UCI notation (empty string if game over).
  final String bestMoveUci;

  /// Primary (MultiPV #1) evaluation line.
  final EngineLine primary;

  /// Optional secondary (MultiPV #2) evaluation line when >= 2 legal moves exist.
  final EngineLine? secondary;

  @override
  String toString() =>
      'EngineEval(bestMoveUci: $bestMoveUci, primary: $primary, secondary: $secondary)';
}
