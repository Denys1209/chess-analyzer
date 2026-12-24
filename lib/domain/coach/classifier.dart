import 'dart:math' as math;

import '../../core/constants/classification_thresholds.dart';
import '../../core/utils/win_probability.dart';
import '../engine/chess_rules.dart';
import '../models/move_classification.dart';
import 'eco_book.dart';

/// Deterministic move classifier following the exact priority order:
/// 1. Book (`ecoEntry != null && ply <= 16`)
/// 2. Horizon-effect safeguard: if `uciMove == bestMoveUci`, effective Win%
///    drop is clamped to `0.0` so the engine's top choice is guaranteed
///    `brilliant`, `great`, or `best` (never `inaccuracy`/`mistake`/`blunder`).
/// 3. Brilliant (`effectiveDrop < 2.0`, material sacrifice, `preMoveWinPct < 85.0`)
/// 4. Great (`uciMove == bestMoveUci` and MultiPV #1 vs #2 Win% gap `>= 15.0`)
/// 5. Miss (`opponentPrevWinPctDrop >= 15.0` and `12.0 <= effectiveDrop < 20.0`).
///    Gross blunders (`effectiveDrop >= 20.0`) are NEVER downgraded to `miss`;
///    they fall through to `blunder`.
/// 6. Standard Win% drop thresholds (`best`, `excellent`, `good`, `inaccuracy`,
///    `mistake`, `blunder`).
abstract final class MoveClassifier {
  /// Classifies a single ply from pre/post evaluations and board state.
  static MoveClassification classify({
    required int ply,
    required String fenBefore,
    required String uciMove,
    required bool isWhiteMove,
    required double winPctDrop,
    required double preMoveWinPct,
    EcoEntry? ecoEntry,
    String? bestMoveUci,
    double? multiPvWinPctGap,
    double? opponentPrevWinPctDrop,
  }) {
    // 1. Book move shortcut.
    if (ecoEntry != null && ply <= ClassificationThresholds.bookMaxPly) {
      return MoveClassification.book;
    }

    // Horizon-effect safeguard: playing the engine's exact best move never
    // suffers a Win% drop penalty due to depth horizon noise between plies.
    final isEngineBestMove = bestMoveUci != null &&
        bestMoveUci.isNotEmpty &&
        uciMove.toLowerCase() == bestMoveUci.toLowerCase();
    final effectiveDrop = isEngineBestMove ? 0.0 : winPctDrop;

    // 2. Brilliant (!!): sound sacrifice when not already completely winning.
    if (effectiveDrop < ClassificationThresholds.brilliantMaxWinPctDrop &&
        preMoveWinPct < ClassificationThresholds.brilliantMaxPreMoveWinPct &&
        isMaterialSacrifice(fenBefore: fenBefore, uciMove: uciMove)) {
      return MoveClassification.brilliant;
    }

    // 3. Great (!): only-move best choice with >= 15% MultiPV #1 vs #2 gap.
    if (isEngineBestMove &&
        multiPvWinPctGap != null &&
        multiPvWinPctGap >= ClassificationThresholds.greatMinMultiPvGap) {
      return MoveClassification.great;
    }

    // 4. Miss: opponent blundered (>= 15% drop) and player failed to punish
    //    (12% <= drop < 20%). If the player themselves committed a gross
    //    blunder (>= 20% drop), classify as Blunder rather than downgrading
    //    it to Miss.
    if (opponentPrevWinPctDrop != null &&
        opponentPrevWinPctDrop >=
            ClassificationThresholds.missMinOpponentPrevWinPctDrop &&
        effectiveDrop >= ClassificationThresholds.missMinCurrentWinPctDrop &&
        effectiveDrop < ClassificationThresholds.mistakeMaxWinPctDrop) {
      return MoveClassification.miss;
    }

    // 5. Standard Win% drop thresholds.
    return classifyByWinPctDrop(effectiveDrop);
  }

  /// Classifies solely by [winPctDrop] using standard thresholds.
  static MoveClassification classifyByWinPctDrop(double winPctDrop) {
    if (winPctDrop < ClassificationThresholds.bestMaxWinPctDrop) {
      return MoveClassification.best;
    }
    if (winPctDrop < ClassificationThresholds.excellentMaxWinPctDrop) {
      return MoveClassification.excellent;
    }
    if (winPctDrop < ClassificationThresholds.goodMaxWinPctDrop) {
      return MoveClassification.good;
    }
    if (winPctDrop < ClassificationThresholds.inaccuracyMaxWinPctDrop) {
      return MoveClassification.inaccuracy;
    }
    if (winPctDrop < ClassificationThresholds.mistakeMaxWinPctDrop) {
      return MoveClassification.mistake;
    }
    return MoveClassification.blunder;
  }

  /// Computes the MultiPV #1 vs #2 Win% gap from the mover's perspective.
  ///
  /// Returns `null` if no secondary line exists.
  static double? computeMultiPvGap({
    required bool isWhiteMove,
    required int? bestCpWhite,
    required int? bestMateWhite,
    required int? secondBestCpWhite,
    required int? secondBestMateWhite,
  }) {
    if (secondBestCpWhite == null && secondBestMateWhite == null) {
      return null;
    }
    final bestCp = evalToWhiteCp(cpWhite: bestCpWhite, mateWhite: bestMateWhite);
    final secondCp = evalToWhiteCp(
      cpWhite: secondBestCpWhite,
      mateWhite: secondBestMateWhite,
    );
    final bestWinPct = playerWinPct(bestCp, isWhite: isWhiteMove);
    final secondWinPct = playerWinPct(secondCp, isWhite: isWhiteMove);
    return math.max(0.0, bestWinPct - secondWinPct);
  }

  /// Determines whether playing [uciMove] from [fenBefore] leaves the moved
  /// piece or another friendly non-king piece en prise / losing static
  /// material via a Static Exchange Evaluation (SEE) check on the next ply.
  static bool isMaterialSacrifice({
    required String fenBefore,
    required String uciMove,
  }) {
    return isMaterialSacrificeRules(fenBefore: fenBefore, uciMove: uciMove);
  }
}
