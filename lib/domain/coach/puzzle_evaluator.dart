import 'dart:math' as math;

import '../../core/constants/classification_thresholds.dart';
import '../../core/utils/win_probability.dart';
import '../engine/chess_rules.dart';
import '../engine/stockfish_isolate.dart';
import '../models/insights_models.dart';

/// Outcome of evaluating a user's candidate move in a Personal Mistake Puzzle.
enum PuzzleMoveVerdict {
  /// Matched the engine's exact #1 best move (`bestMoveUci`).
  exactBest,

  /// Different from #1, but verified by the engine to be Best or Excellent
  /// (`winPctDrop < 2.5%`).
  alternateExcellent,

  /// Decent move (`2.5% <= winPctDrop < 5.0%`), but a noticeably stronger move exists.
  playableButWeaker,

  /// Mistake, blunder, or replaying the original game blunder.
  incorrect,
}

/// Result returned by [PuzzleMoveEvaluator.evaluateAttempt].
class PuzzleAttemptResult {
  const PuzzleAttemptResult({
    required this.verdict,
    required this.playedUci,
    this.playedSan,
    this.afterFen,
    this.winPctDrop,
    this.refutationUci,
    this.refutationSan,
    this.evalAfterCp,
    this.isGameBlunder = false,
  });

  final PuzzleMoveVerdict verdict;
  final String playedUci;
  final String? playedSan;
  final String? afterFen;
  final double? winPctDrop;
  final String? refutationUci;
  final String? refutationSan;
  final int? evalAfterCp;
  final bool isGameBlunder;

  bool get isAccepted =>
      verdict == PuzzleMoveVerdict.exactBest ||
      verdict == PuzzleMoveVerdict.alternateExcellent;
}

/// Evaluates user puzzle attempts, accepting both the engine's #1 `bestMoveUci`
/// and any alternative Best/Excellent move (`winPctDrop < 2.5%`) verified
/// locally with Stockfish.
class PuzzleMoveEvaluator {
  const PuzzleMoveEvaluator();

  /// Evaluates [playedUci] for [puzzle].
  ///
  /// When [engine] is provided and [canUseEngine] is `true`, alternative moves
  /// (other than `bestMoveUci` and the original game blunder) are evaluated
  /// locally to check if they are also Best/Excellent (`winPctDrop < 2.5%`).
  Future<PuzzleAttemptResult> evaluateAttempt({
    required MistakePuzzle puzzle,
    required String playedUci,
    ChessEngine? engine,
    bool canUseEngine = true,
    int depth = 12,
    int movetimeMs = 180,
  }) async {
    final actual = playedUci.trim().toLowerCase();
    final expected = (puzzle.move.bestMoveUci ?? '').trim().toLowerCase();
    final gameBlunder = puzzle.move.uciMove.trim().toLowerCase();
    final san = uciToSanRules(puzzle.move.fenBefore, actual);
    final afterFen = applyUciMoveRules(puzzle.move.fenBefore, actual);

    // 1. Exact match with top engine choice -> immediate accept.
    if (expected.isNotEmpty && actual == expected) {
      return PuzzleAttemptResult(
        verdict: PuzzleMoveVerdict.exactBest,
        playedUci: actual,
        playedSan: san ?? puzzle.move.bestMoveSan,
        afterFen: afterFen ?? puzzle.move.fenBefore,
        winPctDrop: 0.0,
      );
    }

    // 2. Re-playing the exact mistake/blunder from the game -> immediate reject.
    if (actual.isNotEmpty && actual == gameBlunder) {
      String? refUci;
      String? refSan;
      final rawRefPv = puzzle.move.refutationPvUci?.trim() ?? '';
      if (rawRefPv.isNotEmpty) {
        final first = rawRefPv
            .split(RegExp(r'\s+'))
            .firstWhere((t) => t.length >= 4, orElse: () => '');
        if (first.isNotEmpty) {
          refUci = first.toLowerCase();
          refSan = uciToSanRules(puzzle.move.fenAfter, refUci);
        }
      }
      return PuzzleAttemptResult(
        verdict: PuzzleMoveVerdict.incorrect,
        playedUci: actual,
        playedSan: san ?? puzzle.move.sanMove,
        afterFen: puzzle.move.fenBefore,
        refutationUci: refUci,
        refutationSan: refSan,
        evalAfterCp: puzzle.move.cpEvalAfter,
        isGameBlunder: true,
      );
    }

    if (actual.isEmpty || afterFen == null) {
      return PuzzleAttemptResult(
        verdict: PuzzleMoveVerdict.incorrect,
        playedUci: actual,
        playedSan: san,
        afterFen: puzzle.move.fenBefore,
      );
    }

    // 3. Check if this alternative move is also Best/Excellent via local engine.
    final hasBaselineEval = puzzle.move.cpEvalBefore != null ||
        puzzle.move.mateEvalBefore != null;
    if (!canUseEngine || engine == null || !hasBaselineEval) {
      return PuzzleAttemptResult(
        verdict: PuzzleMoveVerdict.incorrect,
        playedUci: actual,
        playedSan: san,
        afterFen: puzzle.move.fenBefore,
      );
    }

    try {
      final isWhiteMove = puzzle.move.ply.isOdd;
      final bestWhiteCp = evalToWhiteCp(
        cpWhite: puzzle.move.cpEvalBefore,
        mateWhite: puzzle.move.mateEvalBefore,
        isWhiteToMove: isWhiteMove,
      );
      final bestWinPct = playerWinPct(bestWhiteCp, isWhite: isWhiteMove);

      final evalAfter = await engine.evaluate(
        afterFen,
        depth: depth,
        movetimeMs: movetimeMs,
      );
      final candidateWhiteCp = evalToWhiteCp(
        cpWhite: evalAfter.primary.cpWhite,
        mateWhite: evalAfter.primary.mateWhite,
        isWhiteToMove: !isWhiteMove,
      );
      final candidateWinPct = playerWinPct(
        candidateWhiteCp,
        isWhite: isWhiteMove,
      );
      final evalAfterCp = evalAfter.primary.cpWhite ?? candidateWhiteCp;

      String? refUci;
      String? refSan;
      final rawRefUci = evalAfter.primary.pvUci.isNotEmpty
          ? evalAfter.primary.pvUci.first
          : evalAfter.bestMoveUci;
      final first = rawRefUci.trim().toLowerCase();
      if (first.length >= 4) {
        refUci = first;
        refSan = uciToSanRules(afterFen, first);
      }

      final mateBefore = puzzle.move.mateEvalBefore;
      final hasShortForcedMate = mateBefore != null &&
          (isWhiteMove
              ? (mateBefore > 0 && mateBefore <= 3)
              : (mateBefore < 0 && mateBefore >= -3));
      final mateAfter = evalAfter.primary.mateWhite;
      final candidateHasForcedMate = mateAfter != null &&
          (mateAfter == 0 || (isWhiteMove ? mateAfter > 0 : mateAfter < 0));

      final drop = math.max(0.0, bestWinPct - candidateWinPct);
      if ((!hasShortForcedMate || candidateHasForcedMate) &&
          drop < ClassificationThresholds.excellentMaxWinPctDrop) {
        return PuzzleAttemptResult(
          verdict: PuzzleMoveVerdict.alternateExcellent,
          playedUci: actual,
          playedSan: san,
          afterFen: afterFen,
          winPctDrop: drop,
          evalAfterCp: evalAfterCp,
        );
      }
      if (drop < ClassificationThresholds.goodMaxWinPctDrop) {
        return PuzzleAttemptResult(
          verdict: PuzzleMoveVerdict.playableButWeaker,
          playedUci: actual,
          playedSan: san,
          afterFen: puzzle.move.fenBefore,
          winPctDrop: drop,
          refutationUci: refUci,
          refutationSan: refSan,
          evalAfterCp: evalAfterCp,
        );
      }
      return PuzzleAttemptResult(
        verdict: PuzzleMoveVerdict.incorrect,
        playedUci: actual,
        playedSan: san,
        afterFen: puzzle.move.fenBefore,
        winPctDrop: drop,
        refutationUci: refUci,
        refutationSan: refSan,
        evalAfterCp: evalAfterCp,
      );
    } catch (_) {
      return PuzzleAttemptResult(
        verdict: PuzzleMoveVerdict.incorrect,
        playedUci: actual,
        playedSan: san,
        afterFen: puzzle.move.fenBefore,
      );
    }
  }
}
