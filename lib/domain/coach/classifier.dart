import 'dart:math' as math;

import '../../core/constants/classification_thresholds.dart';
import '../../core/utils/win_probability.dart';
import '../engine/chess_rules.dart';
import '../models/move_classification.dart';
import 'eco_book.dart';

/// Deterministic move classifier following the exact priority order:
/// 1. Book (`ecoEntry != null && ply <= 16`)
/// 2. Brilliant (`winPctDrop < 2.0`, material sacrifice, `preMoveWinPct < 85.0`)
/// 3. Great (`uciMove == bestMoveUci` and MultiPV #1 vs #2 Win% gap `>= 15.0`)
/// 4. Miss (`opponentPrevWinPctDrop >= 15.0` and `winPctDrop >= 12.0`)
/// 5. Standard Win% drop thresholds (`best`, `excellent`, `good`, `inaccuracy`,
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

    // 2. Brilliant (!!): sound sacrifice when not already completely winning.
    if (winPctDrop < ClassificationThresholds.brilliantMaxWinPctDrop &&
        preMoveWinPct < ClassificationThresholds.brilliantMaxPreMoveWinPct &&
        isMaterialSacrifice(fenBefore: fenBefore, uciMove: uciMove)) {
      return MoveClassification.brilliant;
    }

    // 3. Great (!): only-move best choice with >= 15% MultiPV #1 vs #2 gap.
    if (bestMoveUci != null &&
        bestMoveUci.isNotEmpty &&
        uciMove.toLowerCase() == bestMoveUci.toLowerCase() &&
        multiPvWinPctGap != null &&
        multiPvWinPctGap >= ClassificationThresholds.greatMinMultiPvGap) {
      return MoveClassification.great;
    }

    // 4. Miss: opponent blundered (>= 15% drop) and player failed to punish (>= 12% drop).
    if (opponentPrevWinPctDrop != null &&
        opponentPrevWinPctDrop >=
            ClassificationThresholds.missMinOpponentPrevWinPctDrop &&
        winPctDrop >= ClassificationThresholds.missMinCurrentWinPctDrop) {
      return MoveClassification.miss;
    }

    // 5. Standard Win% drop thresholds.
    return classifyByWinPctDrop(winPctDrop);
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
