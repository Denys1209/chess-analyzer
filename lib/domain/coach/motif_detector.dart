import '../../core/constants/piece_values.dart';
import '../models/motif_fact.dart';
import '../models/move_classification.dart';
import 'motif_board.dart';

class _TimelineStep {
  const _TimelineStep({
    required this.boardBefore,
    required this.move,
    required this.boardAfter,
  });

  final MotifBoard boardBefore;
  final AppliedMotifMove move;
  final MotifBoard boardAfter;
}

class _ForkMatch {
  const _ForkMatch({
    required this.forker,
    required this.forkerSq,
    required this.primaryTarget,
    required this.primaryTargetSq,
    required this.secondaryTarget,
    required this.secondaryTargetSq,
  });

  final MotifPiece forker;
  final int forkerSq;
  final MotifPiece primaryTarget;
  final int primaryTargetSq;
  final MotifPiece secondaryTarget;
  final int secondaryTargetSq;
}

class _PinMatch {
  const _PinMatch({
    required this.slider,
    required this.sliderSq,
    required this.pinnedPiece,
    required this.pinnedSq,
    required this.rearPiece,
    required this.rearSq,
  });

  final MotifPiece slider;
  final int sliderSq;
  final MotifPiece pinnedPiece;
  final int pinnedSq;
  final MotifPiece rearPiece;
  final int rearSq;
}

class _SkewerMatch {
  const _SkewerMatch({
    required this.slider,
    required this.sliderSq,
    required this.frontPiece,
    required this.frontSq,
    required this.rearPiece,
    required this.rearSq,
  });

  final MotifPiece slider;
  final int sliderSq;
  final MotifPiece frontPiece;
  final int frontSq;
  final MotifPiece rearPiece;
  final int rearSq;
}

class _DiscoveredMatch {
  const _DiscoveredMatch({
    required this.slider,
    required this.sliderSq,
    required this.target,
    required this.targetSq,
  });

  final MotifPiece slider;
  final int sliderSq;
  final MotifPiece target;
  final int targetSq;
}

/// Deterministic 3-timeline tactical and positional motif detector.
///
/// For each non-book move, simulates up to 4 plies across:
/// 1. **Played State** (`fenAfter`)
/// 2. **Refutation Timeline** (`refutationPvUci` from `fenAfter`)
/// 3. **Best-Move Timeline** (`bestPvUci` from `fenBefore`)
///
/// Detectors run in strict priority order, returning the single highest-priority
/// [MotifFact].
class MotifDetector {
  const MotifDetector({this.maxPvPlies = 4});

  /// Maximum number of PV plies simulated per timeline.
  final int maxPvPlies;

  /// Detects the primary [MotifFact] for an analyzed ply.
  MotifFact detect({
    required String fenBefore,
    required String fenAfter,
    required String uciMove,
    required String sanMove,
    required bool isWhiteMove,
    required MoveClassification classification,
    String? bestMoveUci,
    String? bestMoveSan,
    int? mateEvalBefore,
    int? mateEvalAfter,
    int? cpEvalBefore,
    int? cpEvalAfter,
    List<String> bestPvUci = const <String>[],
    List<String> refutationPvUci = const <String>[],
    String? openingName,
    String? ecoCode,
  }) {
    if (classification == MoveClassification.book) {
      return MotifFact(
        motif: MotifType.book,
        playedSan: sanMove,
        bestSan: bestMoveSan ?? sanMove,
        openingName: openingName,
        ecoCode: ecoCode,
      );
    }

    final boardBefore = MotifBoard.fromFen(fenBefore);
    final boardAfter = MotifBoard.fromFen(fenAfter);
    if (boardBefore == null || boardAfter == null) {
      return MotifFact(
        motif: MotifType.positionalFallback,
        playedSan: sanMove,
        bestSan: bestMoveSan,
        positionalTag: PositionalTags.generic,
      );
    }

    final playedMove = boardBefore.applyUci(uciMove);
    final refutationSteps = _simulateTimeline(boardAfter, refutationPvUci);
    final refutationSan =
        refutationSteps.isNotEmpty ? _formatMoveSan(refutationSteps.first) : null;
    final effectiveBestPv = bestPvUci.isNotEmpty
        ? bestPvUci
        : (bestMoveUci != null && bestMoveUci.isNotEmpty
            ? <String>[bestMoveUci]
            : const <String>[]);
    final bestSteps = _simulateTimeline(boardBefore, effectiveBestPv);

    final isBadMove = _isBadClassification(classification);

    MotifFact withRefutation(MotifFact fact) =>
        refutationSan == null ? fact : fact.copyWith(refutationSan: refutationSan);

    // 1. Priority 1: back_rank_mate / allows_mate / missed_mate
    final mateFact = _detectMate(
      isWhiteMove: isWhiteMove,
      isBadMove: isBadMove,
      boardAfter: boardAfter,
      playedMove: playedMove,
      uciMove: uciMove,
      bestMoveUci: bestMoveUci,
      mateEvalBefore: mateEvalBefore,
      mateEvalAfter: mateEvalAfter,
      refutationSteps: refutationSteps,
      bestSteps: bestSteps,
      sanMove: sanMove,
      bestMoveSan: bestMoveSan,
    );
    if (mateFact != null) return withRefutation(mateFact);

    // 2. Priority 2: hangs_piece
    if (isBadMove) {
      final hangsFact = _detectHangsPiece(
        boardBefore: boardBefore,
        boardAfter: boardAfter,
        playedMove: playedMove,
        refutationSteps: refutationSteps,
        isWhiteMove: isWhiteMove,
        sanMove: sanMove,
        bestMoveSan: bestMoveSan,
      );
      if (hangsFact != null) return withRefutation(hangsFact);
    }

    // 3. Priority 3: allows_fork / missed_fork / finds_fork
    final forkFact = _detectForks(
      boardAfter: boardAfter,
      playedMove: playedMove,
      refutationSteps: refutationSteps,
      bestSteps: bestSteps,
      isWhiteMove: isWhiteMove,
      isBadMove: isBadMove,
      uciMove: uciMove,
      bestMoveUci: bestMoveUci,
      sanMove: sanMove,
      bestMoveSan: bestMoveSan,
    );
    if (forkFact != null) return withRefutation(forkFact);

    // 4. Priority 4: allows_pin / creates_pin / missed_pin
    final pinFact = _detectPins(
      boardAfter: boardAfter,
      playedMove: playedMove,
      refutationSteps: refutationSteps,
      bestSteps: bestSteps,
      isWhiteMove: isWhiteMove,
      isBadMove: isBadMove,
      uciMove: uciMove,
      bestMoveUci: bestMoveUci,
      sanMove: sanMove,
      bestMoveSan: bestMoveSan,
    );
    if (pinFact != null) return withRefutation(pinFact);

    // 5. Priority 5: finds_skewer / allows_skewer / missed_skewer
    final skewerFact = _detectSkewers(
      boardAfter: boardAfter,
      playedMove: playedMove,
      refutationSteps: refutationSteps,
      bestSteps: bestSteps,
      isWhiteMove: isWhiteMove,
      isBadMove: isBadMove,
      uciMove: uciMove,
      bestMoveUci: bestMoveUci,
      sanMove: sanMove,
      bestMoveSan: bestMoveSan,
    );
    if (skewerFact != null) return withRefutation(skewerFact);

    // 6. Priority 6: finds_discovered_attack / allows_discovered_attack / missed_discovered_attack
    final discoveredFact = _detectDiscoveredAttacks(
      boardBefore: boardBefore,
      boardAfter: boardAfter,
      playedMove: playedMove,
      refutationSteps: refutationSteps,
      bestSteps: bestSteps,
      isWhiteMove: isWhiteMove,
      isBadMove: isBadMove,
      uciMove: uciMove,
      bestMoveUci: bestMoveUci,
      sanMove: sanMove,
      bestMoveSan: bestMoveSan,
    );
    if (discoveredFact != null) return withRefutation(discoveredFact);

    // 7. Priority 7: trapped_piece
    final trappedFact = _detectTrappedPieces(
      boardBefore: boardBefore,
      boardAfter: boardAfter,
      refutationSteps: refutationSteps,
      isWhiteMove: isWhiteMove,
      isBadMove: isBadMove,
      sanMove: sanMove,
      bestMoveSan: bestMoveSan,
    );
    if (trappedFact != null) return withRefutation(trappedFact);

    // 8. Priority 8: missed_free_piece
    final missedFreeFact = _detectMissedFreePiece(
      boardBefore: boardBefore,
      playedMove: playedMove,
      bestSteps: bestSteps,
      isWhiteMove: isWhiteMove,
      classification: classification,
      uciMove: uciMove,
      bestMoveUci: bestMoveUci,
      sanMove: sanMove,
      bestMoveSan: bestMoveSan,
    );
    if (missedFreeFact != null) return withRefutation(missedFreeFact);

    // 9. Priority 9: material_swing
    final swingFact = _detectMaterialSwing(
      boardBefore: boardBefore,
      boardAfter: boardAfter,
      refutationSteps: refutationSteps,
      bestSteps: bestSteps,
      isWhiteMove: isWhiteMove,
      isBadMove: isBadMove,
      uciMove: uciMove,
      bestMoveUci: bestMoveUci,
      sanMove: sanMove,
      bestMoveSan: bestMoveSan,
    );
    if (swingFact != null) return withRefutation(swingFact);

    // 10. Priority 10: positional_fallback
    return withRefutation(
      _detectPositionalFallback(
        boardBefore: boardBefore,
        boardAfter: boardAfter,
        playedMove: playedMove,
        isWhiteMove: isWhiteMove,
        sanMove: sanMove,
        bestMoveSan: bestMoveSan,
      ),
    );
  }

  List<_TimelineStep> _simulateTimeline(
    MotifBoard startBoard,
    List<String> pvUci,
  ) {
    final steps = <_TimelineStep>[];
    var current = startBoard;
    for (var i = 0; i < pvUci.length && i < maxPvPlies; i++) {
      final applied = current.applyUci(pvUci[i]);
      if (applied == null) break;
      steps.add(
        _TimelineStep(
          boardBefore: current,
          move: applied,
          boardAfter: applied.nextBoard,
        ),
      );
      current = applied.nextBoard;
    }
    return steps;
  }

  bool _isBadClassification(MoveClassification c) {
    return c == MoveClassification.inaccuracy ||
        c == MoveClassification.mistake ||
        c == MoveClassification.blunder ||
        c == MoveClassification.miss;
  }

  int _moverMaterial(MotifBoard board, bool isWhiteMove) {
    final whiteBal = board.materialBalanceWhite();
    return isWhiteMove ? whiteBal : -whiteBal;
  }

  // ---------------------------------------------------------------------------
  // 1. back_rank_mate / allows_mate / missed_mate
  // ---------------------------------------------------------------------------
  MotifFact? _detectMate({
    required bool isWhiteMove,
    required bool isBadMove,
    required MotifBoard boardAfter,
    required AppliedMotifMove? playedMove,
    required String uciMove,
    required String? bestMoveUci,
    required int? mateEvalBefore,
    required int? mateEvalAfter,
    required List<_TimelineStep> refutationSteps,
    required List<_TimelineStep> bestSteps,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    // If the played move itself delivered checkmate, check for back-rank mate;
    // otherwise it never allows or misses mate.
    if (boardAfter.isCheckmate) {
      if (_isBackRankMate(boardAfter, matedKingIsWhite: !isWhiteMove)) {
        return MotifFact(
          motif: MotifType.backRankMate,
          piece: playedMove?.movedPiece.upperRole,
          square: playedMove != null
              ? MotifBoard.squareName(playedMove.toSq)
              : null,
          mateIn: 1,
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
      return null;
    }

    final playedBestMove = bestMoveUci != null &&
        bestMoveUci.isNotEmpty &&
        uciMove == bestMoveUci;

    // A non-bad move or the engine's best move never triggers allows_mate or
    // missed_mate (prevents false positives when already getting mated or when
    // search horizon noise drops a mate score on the best move).
    if (!isBadMove || playedBestMove) {
      return null;
    }

    final moverMateBefore =
        mateEvalBefore == null ? null : (isWhiteMove ? mateEvalBefore : -mateEvalBefore);
    final moverMateAfter =
        mateEvalAfter == null ? null : (isWhiteMove ? mateEvalAfter : -mateEvalAfter);

    // Check if refutation timeline delivers a back-rank checkmate first so
    // back_rank_mate takes precedence over generic allows_mate.
    for (var i = 0; i < refutationSteps.length; i += 2) {
      final step = refutationSteps[i];
      if (step.boardAfter.isCheckmate &&
          _isBackRankMate(step.boardAfter, matedKingIsWhite: isWhiteMove)) {
        final mateIn = (i ~/ 2) + 1;
        final createdOrWorsened = moverMateBefore == null ||
            moverMateBefore >= 0 ||
            (moverMateBefore.abs() - mateIn) >= 2;
        if (createdOrWorsened) {
          return MotifFact(
            motif: MotifType.backRankMate,
            piece: step.move.movedPiece.upperRole,
            square: MotifBoard.squareName(step.move.toSq),
            mateIn: mateIn,
            playedSan: sanMove,
            bestSan: bestMoveSan,
          );
        }
        break;
      }
    }

    // Opponent now has forced mate after the played move. Only emit allows_mate
    // if the move created a forced mate or made an existing mate substantially
    // faster (>= 2 moves faster).
    if (moverMateAfter != null && moverMateAfter < 0) {
      final mateIn = moverMateAfter.abs();
      final createdOrWorsened = moverMateBefore == null ||
          moverMateBefore >= 0 ||
          (moverMateBefore.abs() - mateIn) >= 2;
      if (createdOrWorsened) {
        return MotifFact(
          motif: MotifType.allowsMate,
          mateIn: mateIn,
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    // Check if refutation timeline delivers checkmate directly.
    for (var i = 0; i < refutationSteps.length; i += 2) {
      if (refutationSteps[i].boardAfter.isCheckmate) {
        final mateIn = (i ~/ 2) + 1;
        final createdOrWorsened = moverMateBefore == null ||
            moverMateBefore >= 0 ||
            (moverMateBefore.abs() - mateIn) >= 2;
        if (createdOrWorsened) {
          return MotifFact(
            motif: MotifType.allowsMate,
            mateIn: mateIn,
            playedSan: sanMove,
            bestSan: bestMoveSan,
          );
        }
        break;
      }
    }

    // Player had forced mate before the move and lost it.
    if (moverMateBefore != null &&
        moverMateBefore > 0 &&
        !boardAfter.isCheckmate &&
        (moverMateAfter == null || moverMateAfter <= 0)) {
      return MotifFact(
        motif: MotifType.missedMate,
        mateIn: moverMateBefore.abs(),
        playedSan: sanMove,
        bestSan: bestMoveSan,
      );
    }

    // Best-move timeline delivers checkmate while played move did not.
    if (!boardAfter.isCheckmate) {
      for (var i = 0; i < bestSteps.length; i += 2) {
        if (bestSteps[i].boardAfter.isCheckmate) {
          return MotifFact(
            motif: MotifType.missedMate,
            mateIn: (i ~/ 2) + 1,
            playedSan: sanMove,
            bestSan: bestMoveSan,
          );
        }
      }
    }

    return null;
  }

  /// Returns `true` when [board] is checkmate with the mated king on rank 1
  /// (White) or rank 8 (Black) and boxed in by its own pawns on rank 2/7.
  bool _isBackRankMate(MotifBoard board, {required bool matedKingIsWhite}) {
    if (!board.isCheckmate) return false;
    final kingSq = board.kingSquare(isWhite: matedKingIsWhite);
    if (kingSq == null) return false;

    final kingRank = kingSq ~/ 8;
    final backRank = matedKingIsWhite ? 0 : 7;
    if (kingRank != backRank) return false;

    final shieldRank = matedKingIsWhite ? 1 : 6;
    final kingFile = kingSq % 8;

    for (var df = -1; df <= 1; df++) {
      final f = kingFile + df;
      if (f < 0 || f > 7) continue;
      final shieldPiece = board.pieceAt(shieldRank * 8 + f);
      if (shieldPiece == null ||
          shieldPiece.isWhite != matedKingIsWhite ||
          shieldPiece.role != 'p') {
        return false;
      }
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // 2. hangs_piece
  // ---------------------------------------------------------------------------
  MotifFact? _detectHangsPiece({
    required MotifBoard boardBefore,
    required MotifBoard boardAfter,
    required AppliedMotifMove? playedMove,
    required List<_TimelineStep> refutationSteps,
    required bool isWhiteMove,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    if (refutationSteps.isNotEmpty) {
      final firstReply = refutationSteps.first;
      final captured = firstReply.move.capturedPiece;
      if (captured != null && captured.isWhite == isWhiteMove) {
        final replyToSq = firstReply.move.toSq;
        final isEnPassant = firstReply.move.movedPiece.role == 'p' &&
            captured.role == 'p' &&
            boardAfter.pieceAt(replyToSq) == null;
        final capturedSq = isEnPassant
            ? (firstReply.move.movedPiece.isWhite
                ? replyToSq - 8
                : replyToSq + 8)
            : replyToSq;

        final materialBefore = _moverMaterial(boardBefore, isWhiteMove);
        final materialEndRef =
            _moverMaterial(refutationSteps.last.boardAfter, isWhiteMove);
        final netLoss = materialBefore - materialEndRef;

        if (netLoss >= 1) {
          if (isEnPassant) {
            final replySeeLoss = firstReply.boardAfter.staticExchangeLoss(
              replyToSq,
              defenderIsWhite: !isWhiteMove,
            );
            final epNetLoss =
                refutationSteps.length >= 2 ? netLoss : netLoss - replySeeLoss;
            if (epNetLoss >= 1) {
              return MotifFact(
                motif: MotifType.hangsPiece,
                piece: captured.upperRole,
                square: MotifBoard.squareName(capturedSq),
                materialDelta: -epNetLoss,
                playedSan: sanMove,
                bestSan: bestMoveSan,
              );
            }
          } else {
            final isUndefended =
                boardAfter.attackersOf(capturedSq, byWhite: isWhiteMove).isEmpty;
            final seeLoss = boardAfter.staticExchangeLoss(
              capturedSq,
              defenderIsWhite: isWhiteMove,
            );

            if (isUndefended || seeLoss >= 1) {
              return MotifFact(
                motif: MotifType.hangsPiece,
                piece: captured.upperRole,
                square: MotifBoard.squareName(capturedSq),
                materialDelta: -netLoss,
                playedSan: sanMove,
                bestSan: bestMoveSan,
              );
            }
          }
        }
      }
    } else if (playedMove != null) {
      // Fallback when no refutation PV was supplied: check if the moved piece
      // landed en prise with a clear static exchange loss.
      final destSq = playedMove.toSq;
      final seeLoss = boardAfter.staticExchangeLoss(
        destSq,
        defenderIsWhite: isWhiteMove,
      );
      final immediateGain = playedMove.capturedPiece != null
          ? PieceValues.ofSymbol(playedMove.capturedPiece!.role)
          : 0;
      if (seeLoss - immediateGain >= 3) {
        return MotifFact(
          motif: MotifType.hangsPiece,
          piece: playedMove.movedPiece.upperRole,
          square: MotifBoard.squareName(destSq),
          materialDelta: -(seeLoss - immediateGain),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // 3. allows_fork / missed_fork / finds_fork
  // ---------------------------------------------------------------------------
  MotifFact? _detectForks({
    required MotifBoard boardAfter,
    required AppliedMotifMove? playedMove,
    required List<_TimelineStep> refutationSteps,
    required List<_TimelineStep> bestSteps,
    required bool isWhiteMove,
    required bool isBadMove,
    required String uciMove,
    required String? bestMoveUci,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    // Played move finds a fork.
    if (!isBadMove && playedMove != null) {
      final found = _findForkAt(
        boardAfter,
        forkerSq: playedMove.toSq,
        forkerIsWhite: isWhiteMove,
      );
      if (found != null) {
        return MotifFact(
          motif: MotifType.findsFork,
          piece: found.forker.upperRole,
          square: MotifBoard.squareName(found.forkerSq),
          targetPiece: found.primaryTarget.upperRole,
          targetSquare: MotifBoard.squareName(found.primaryTargetSq),
          secondaryTargetPiece: found.secondaryTarget.upperRole,
          secondaryTargetSquare: MotifBoard.squareName(found.secondaryTargetSq),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    // Refutation PV contains an opponent fork (indices 0, 2).
    if (isBadMove) {
      for (var i = 0; i < refutationSteps.length; i += 2) {
        final step = refutationSteps[i];
        final oppFork = _findForkAt(
          step.boardAfter,
          forkerSq: step.move.toSq,
          forkerIsWhite: !isWhiteMove,
        );
        if (oppFork != null) {
          return MotifFact(
            motif: MotifType.allowsFork,
            piece: oppFork.forker.upperRole,
            square: MotifBoard.squareName(oppFork.forkerSq),
            targetPiece: oppFork.primaryTarget.upperRole,
            targetSquare: MotifBoard.squareName(oppFork.primaryTargetSq),
            secondaryTargetPiece: oppFork.secondaryTarget.upperRole,
            secondaryTargetSquare:
                MotifBoard.squareName(oppFork.secondaryTargetSq),
            playedSan: sanMove,
            bestSan: bestMoveSan,
          );
        }
      }

      // Best-move PV contained a fork the player missed (indices 0, 2).
      if (bestMoveUci == null || bestMoveUci != uciMove) {
        for (var i = 0; i < bestSteps.length; i += 2) {
          final step = bestSteps[i];
          final missed = _findForkAt(
            step.boardAfter,
            forkerSq: step.move.toSq,
            forkerIsWhite: isWhiteMove,
          );
          if (missed != null) {
            return MotifFact(
              motif: MotifType.missedFork,
              piece: missed.forker.upperRole,
              square: MotifBoard.squareName(missed.forkerSq),
              targetPiece: missed.primaryTarget.upperRole,
              targetSquare: MotifBoard.squareName(missed.primaryTargetSq),
              secondaryTargetPiece: missed.secondaryTarget.upperRole,
              secondaryTargetSquare:
                  MotifBoard.squareName(missed.secondaryTargetSq),
              playedSan: sanMove,
              bestSan: bestMoveSan,
            );
          }
        }
      }
    }

    return null;
  }

  _ForkMatch? _findForkAt(
    MotifBoard board, {
    required int forkerSq,
    required bool forkerIsWhite,
  }) {
    final forker = board.pieceAt(forkerSq);
    if (forker == null || forker.isWhite != forkerIsWhite) return null;
    if (forker.role == 'k') return null;

    final forkerVal = PieceValues.ofSymbol(forker.role);
    // Verify the forking piece isn't immediately lost for a net material loss
    // (e.g., a suicidal "fork" onto a defended square).
    if (board.staticExchangeLoss(forkerSq, defenderIsWhite: forkerIsWhite) >= 1) {
      return null;
    }

    final attacked = board.attackedSquaresBy(forkerSq);
    final targets = <(int, MotifPiece, int)>[];

    for (final sq in attacked) {
      final target = board.pieceAt(sq);
      if (target == null || target.isWhite == forkerIsWhite) continue;

      final targetVal =
          target.role == 'k' ? 100 : PieceValues.ofSymbol(target.role);
      final isKing = target.role == 'k';
      final isHigherValue = targetVal > forkerVal;
      final isUndefended =
          board.attackersOf(sq, byWhite: !forkerIsWhite).isEmpty &&
              targetVal >= PieceValues.knight;

      if (isKing || isHigherValue || isUndefended) {
        targets.add((sq, target, targetVal));
      }
    }

    if (targets.length < 2) return null;
    targets.sort((a, b) => b.$3.compareTo(a.$3));

    return _ForkMatch(
      forker: forker,
      forkerSq: forkerSq,
      primaryTarget: targets[0].$2,
      primaryTargetSq: targets[0].$1,
      secondaryTarget: targets[1].$2,
      secondaryTargetSq: targets[1].$1,
    );
  }

  // ---------------------------------------------------------------------------
  // 4. allows_pin / creates_pin / missed_pin
  // ---------------------------------------------------------------------------
  MotifFact? _detectPins({
    required MotifBoard boardAfter,
    required AppliedMotifMove? playedMove,
    required List<_TimelineStep> refutationSteps,
    required List<_TimelineStep> bestSteps,
    required bool isWhiteMove,
    required bool isBadMove,
    required String uciMove,
    required String? bestMoveUci,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    if (!isBadMove && playedMove != null) {
      final created = _findPinBySlider(
        boardAfter,
        sliderSq: playedMove.toSq,
        sliderIsWhite: isWhiteMove,
      );
      if (created != null) {
        return MotifFact(
          motif: MotifType.createsPin,
          piece: created.slider.upperRole,
          square: MotifBoard.squareName(created.sliderSq),
          targetPiece: created.pinnedPiece.upperRole,
          targetSquare: MotifBoard.squareName(created.pinnedSq),
          secondaryTargetPiece: created.rearPiece.upperRole,
          secondaryTargetSquare: MotifBoard.squareName(created.rearSq),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    if (isBadMove) {
      for (var i = 0; i < refutationSteps.length; i += 2) {
        final step = refutationSteps[i];
        final oppPin = _findPinBySlider(
          step.boardAfter,
          sliderSq: step.move.toSq,
          sliderIsWhite: !isWhiteMove,
        );
        if (oppPin != null) {
          return MotifFact(
            motif: MotifType.allowsPin,
            piece: oppPin.slider.upperRole,
            square: MotifBoard.squareName(oppPin.sliderSq),
            targetPiece: oppPin.pinnedPiece.upperRole,
            targetSquare: MotifBoard.squareName(oppPin.pinnedSq),
            secondaryTargetPiece: oppPin.rearPiece.upperRole,
            secondaryTargetSquare: MotifBoard.squareName(oppPin.rearSq),
            playedSan: sanMove,
            bestSan: bestMoveSan,
          );
        }
      }

      if (bestMoveUci == null || bestMoveUci != uciMove) {
        for (var i = 0; i < bestSteps.length; i += 2) {
          final step = bestSteps[i];
          final missed = _findPinBySlider(
            step.boardAfter,
            sliderSq: step.move.toSq,
            sliderIsWhite: isWhiteMove,
          );
          if (missed != null) {
            return MotifFact(
              motif: MotifType.missedPin,
              piece: missed.slider.upperRole,
              square: MotifBoard.squareName(missed.sliderSq),
              targetPiece: missed.pinnedPiece.upperRole,
              targetSquare: MotifBoard.squareName(missed.pinnedSq),
              secondaryTargetPiece: missed.rearPiece.upperRole,
              secondaryTargetSquare: MotifBoard.squareName(missed.rearSq),
              playedSan: sanMove,
              bestSan: bestMoveSan,
            );
          }
        }
      }
    }

    return null;
  }

  _PinMatch? _findPinBySlider(
    MotifBoard board, {
    required int sliderSq,
    required bool sliderIsWhite,
  }) {
    final slider = board.pieceAt(sliderSq);
    if (slider == null || slider.isWhite != sliderIsWhite) return null;
    final dirs = _sliderDirections(slider.role);
    if (dirs.isEmpty) return null;

    final startR = sliderSq ~/ 8;
    final startF = sliderSq % 8;

    for (final d in dirs) {
      int? firstSq;
      MotifPiece? firstPiece;
      var r = startR + d[0];
      var f = startF + d[1];

      while (r >= 0 && r <= 7 && f >= 0 && f <= 7) {
        final sq = r * 8 + f;
        final p = board.pieceAt(sq);
        if (p != null) {
          if (firstPiece == null) {
            if (p.isWhite == sliderIsWhite || p.role == 'k' || p.role == 'p') {
              break;
            }
            firstSq = sq;
            firstPiece = p;
          } else {
            if (p.isWhite != sliderIsWhite) {
              final firstVal = PieceValues.ofSymbol(firstPiece.role);
              final rearVal = p.role == 'k' ? 100 : PieceValues.ofSymbol(p.role);
              if (p.role == 'k' || rearVal > firstVal) {
                return _PinMatch(
                  slider: slider,
                  sliderSq: sliderSq,
                  pinnedPiece: firstPiece,
                  pinnedSq: firstSq!,
                  rearPiece: p,
                  rearSq: sq,
                );
              }
            }
            break;
          }
        }
        r += d[0];
        f += d[1];
      }
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // 5. finds_skewer / allows_skewer / missed_skewer
  // ---------------------------------------------------------------------------
  MotifFact? _detectSkewers({
    required MotifBoard boardAfter,
    required AppliedMotifMove? playedMove,
    required List<_TimelineStep> refutationSteps,
    required List<_TimelineStep> bestSteps,
    required bool isWhiteMove,
    required bool isBadMove,
    required String uciMove,
    required String? bestMoveUci,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    if (!isBadMove && playedMove != null) {
      final found = _findSkewerBySlider(
        boardAfter,
        sliderSq: playedMove.toSq,
        sliderIsWhite: isWhiteMove,
      );
      if (found != null) {
        return MotifFact(
          motif: MotifType.findsSkewer,
          piece: found.slider.upperRole,
          square: MotifBoard.squareName(found.sliderSq),
          targetPiece: found.frontPiece.upperRole,
          targetSquare: MotifBoard.squareName(found.frontSq),
          secondaryTargetPiece: found.rearPiece.upperRole,
          secondaryTargetSquare: MotifBoard.squareName(found.rearSq),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    if (isBadMove) {
      for (var i = 0; i < refutationSteps.length; i += 2) {
        final step = refutationSteps[i];
        final oppSkewer = _findSkewerBySlider(
          step.boardAfter,
          sliderSq: step.move.toSq,
          sliderIsWhite: !isWhiteMove,
        );
        if (oppSkewer != null) {
          return MotifFact(
            motif: MotifType.allowsSkewer,
            piece: oppSkewer.slider.upperRole,
            square: MotifBoard.squareName(oppSkewer.sliderSq),
            targetPiece: oppSkewer.frontPiece.upperRole,
            targetSquare: MotifBoard.squareName(oppSkewer.frontSq),
            secondaryTargetPiece: oppSkewer.rearPiece.upperRole,
            secondaryTargetSquare: MotifBoard.squareName(oppSkewer.rearSq),
            playedSan: sanMove,
            bestSan: bestMoveSan,
          );
        }
      }

      if (bestMoveUci == null || bestMoveUci != uciMove) {
        for (var i = 0; i < bestSteps.length; i += 2) {
          final step = bestSteps[i];
          final missed = _findSkewerBySlider(
            step.boardAfter,
            sliderSq: step.move.toSq,
            sliderIsWhite: isWhiteMove,
          );
          if (missed != null) {
            return MotifFact(
              motif: MotifType.missedSkewer,
              piece: missed.slider.upperRole,
              square: MotifBoard.squareName(missed.sliderSq),
              targetPiece: missed.frontPiece.upperRole,
              targetSquare: MotifBoard.squareName(missed.frontSq),
              secondaryTargetPiece: missed.rearPiece.upperRole,
              secondaryTargetSquare: MotifBoard.squareName(missed.rearSq),
              playedSan: sanMove,
              bestSan: bestMoveSan,
            );
          }
        }
      }
    }

    return null;
  }

  _SkewerMatch? _findSkewerBySlider(
    MotifBoard board, {
    required int sliderSq,
    required bool sliderIsWhite,
  }) {
    final slider = board.pieceAt(sliderSq);
    if (slider == null || slider.isWhite != sliderIsWhite) return null;
    final dirs = _sliderDirections(slider.role);
    if (dirs.isEmpty) return null;

    final startR = sliderSq ~/ 8;
    final startF = sliderSq % 8;

    for (final d in dirs) {
      int? firstSq;
      MotifPiece? firstPiece;
      var r = startR + d[0];
      var f = startF + d[1];

      while (r >= 0 && r <= 7 && f >= 0 && f <= 7) {
        final sq = r * 8 + f;
        final p = board.pieceAt(sq);
        if (p != null) {
          if (firstPiece == null) {
            if (p.isWhite == sliderIsWhite) {
              break;
            }
            firstSq = sq;
            firstPiece = p;
          } else {
            if (p.isWhite != sliderIsWhite && p.role != 'k') {
              final firstVal = firstPiece.role == 'k'
                  ? 100
                  : PieceValues.ofSymbol(firstPiece.role);
              final rearVal = PieceValues.ofSymbol(p.role);
              if ((firstPiece.role == 'k' || firstVal > rearVal) &&
                  rearVal >= PieceValues.knight) {
                return _SkewerMatch(
                  slider: slider,
                  sliderSq: sliderSq,
                  frontPiece: firstPiece,
                  frontSq: firstSq!,
                  rearPiece: p,
                  rearSq: sq,
                );
              }
            }
            break;
          }
        }
        r += d[0];
        f += d[1];
      }
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // 6. finds_discovered_attack / allows_discovered_attack / missed_discovered_attack
  // ---------------------------------------------------------------------------
  MotifFact? _detectDiscoveredAttacks({
    required MotifBoard boardBefore,
    required MotifBoard boardAfter,
    required AppliedMotifMove? playedMove,
    required List<_TimelineStep> refutationSteps,
    required List<_TimelineStep> bestSteps,
    required bool isWhiteMove,
    required bool isBadMove,
    required String uciMove,
    required String? bestMoveUci,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    if (!isBadMove && playedMove != null) {
      final match = _findDiscoveredAttack(
        boardBefore: boardBefore,
        move: playedMove,
        boardAfter: boardAfter,
        moverIsWhite: isWhiteMove,
      );
      if (match != null) {
        return MotifFact(
          motif: MotifType.findsDiscoveredAttack,
          piece: match.slider.upperRole,
          square: MotifBoard.squareName(match.sliderSq),
          targetPiece: match.target.upperRole,
          targetSquare: MotifBoard.squareName(match.targetSq),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    if (isBadMove && refutationSteps.isNotEmpty) {
      final first = refutationSteps.first;
      final oppMatch = _findDiscoveredAttack(
        boardBefore: first.boardBefore,
        move: first.move,
        boardAfter: first.boardAfter,
        moverIsWhite: !isWhiteMove,
      );
      if (oppMatch != null) {
        return MotifFact(
          motif: MotifType.allowsDiscoveredAttack,
          piece: oppMatch.slider.upperRole,
          square: MotifBoard.squareName(oppMatch.sliderSq),
          targetPiece: oppMatch.target.upperRole,
          targetSquare: MotifBoard.squareName(oppMatch.targetSq),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    if (isBadMove &&
        bestSteps.isNotEmpty &&
        (bestMoveUci == null || bestMoveUci != uciMove)) {
      final first = bestSteps.first;
      final bestMatch = _findDiscoveredAttack(
        boardBefore: first.boardBefore,
        move: first.move,
        boardAfter: first.boardAfter,
        moverIsWhite: isWhiteMove,
      );
      if (bestMatch != null) {
        return MotifFact(
          motif: MotifType.missedDiscoveredAttack,
          piece: bestMatch.slider.upperRole,
          square: MotifBoard.squareName(bestMatch.sliderSq),
          targetPiece: bestMatch.target.upperRole,
          targetSquare: MotifBoard.squareName(bestMatch.targetSq),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    return null;
  }

  _DiscoveredMatch? _findDiscoveredAttack({
    required MotifBoard boardBefore,
    required AppliedMotifMove move,
    required MotifBoard boardAfter,
    required bool moverIsWhite,
  }) {
    final vacatedSq = move.fromSq;
    final vacatedR = vacatedSq ~/ 8;
    final vacatedF = vacatedSq % 8;

    for (final entry in boardAfter.pieces) {
      final sliderSq = entry.$1;
      final slider = entry.$2;
      if (slider.isWhite != moverIsWhite || sliderSq == move.toSq) continue;
      final dirs = _sliderDirections(slider.role);
      if (dirs.isEmpty) continue;

      final sr = sliderSq ~/ 8;
      final sf = sliderSq % 8;
      final dr = vacatedR - sr;
      final df = vacatedF - sf;
      if (dr == 0 && df == 0) continue;

      // Check alignment along one of the slider's valid directions.
      int stepR = 0;
      int stepF = 0;
      if (dr == 0) {
        stepF = df > 0 ? 1 : -1;
      } else if (df == 0) {
        stepR = dr > 0 ? 1 : -1;
      } else if (dr.abs() == df.abs()) {
        stepR = dr > 0 ? 1 : -1;
        stepF = df > 0 ? 1 : -1;
      } else {
        continue;
      }

      final matchesSliderDir =
          dirs.any((d) => d[0] == stepR && d[1] == stepF);
      if (!matchesSliderDir) continue;

      // Verify the vacated square was the FIRST blocker on this ray in boardBefore.
      var r = sr + stepR;
      var f = sf + stepF;
      var blockedByVacated = false;
      while (r >= 0 && r <= 7 && f >= 0 && f <= 7) {
        final sq = r * 8 + f;
        if (sq == vacatedSq) {
          blockedByVacated = true;
          break;
        }
        if (boardBefore.pieceAt(sq) != null) break;
        r += stepR;
        f += stepF;
      }
      if (!blockedByVacated) continue;

      // Scan the full ray from the slider in boardAfter to ensure the moving
      // piece did not simply retreat/advance along the same ray and keep
      // blocking the slider.
      r = sr + stepR;
      f = sf + stepF;
      while (r >= 0 && r <= 7 && f >= 0 && f <= 7) {
        final sq = r * 8 + f;
        final target = boardAfter.pieceAt(sq);
        if (target != null) {
          if (target.isWhite != moverIsWhite &&
              boardAfter.attackedSquaresBy(sliderSq).contains(sq) &&
              !boardBefore.attackedSquaresBy(sliderSq).contains(sq)) {
            final sliderVal = PieceValues.ofSymbol(slider.role);
            final targetVal = target.role == 'k'
                ? 100
                : PieceValues.ofSymbol(target.role);
            final isUndefended =
                boardAfter.attackersOf(sq, byWhite: !moverIsWhite).isEmpty &&
                    targetVal >= PieceValues.knight;
            if (target.role == 'k' || targetVal > sliderVal || isUndefended) {
              return _DiscoveredMatch(
                slider: slider,
                sliderSq: sliderSq,
                target: target,
                targetSq: sq,
              );
            }
          }
          break;
        }
        r += stepR;
        f += stepF;
      }
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // 6. trapped_piece
  // ---------------------------------------------------------------------------
  MotifFact? _detectTrappedPieces({
    required MotifBoard boardBefore,
    required MotifBoard boardAfter,
    required List<_TimelineStep> refutationSteps,
    required bool isWhiteMove,
    required bool isBadMove,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    if (isBadMove) {
      // Check if mover's piece is now trapped after the move or opponent's reply.
      final trappedNow = _findTrappedPiece(
        boardAfter,
        victimIsWhite: isWhiteMove,
        previousBoard: boardBefore,
      );
      if (trappedNow != null) {
        return MotifFact(
          motif: MotifType.trappedPiece,
          piece: trappedNow.$2.upperRole,
          square: MotifBoard.squareName(trappedNow.$1),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
      if (refutationSteps.isNotEmpty) {
        final afterReply = refutationSteps.first.boardAfter;
        final trappedAfterReply = _findTrappedPiece(
          afterReply,
          victimIsWhite: isWhiteMove,
          previousBoard: boardAfter,
        );
        if (trappedAfterReply != null) {
          return MotifFact(
            motif: MotifType.trappedPiece,
            piece: trappedAfterReply.$2.upperRole,
            square: MotifBoard.squareName(trappedAfterReply.$1),
            playedSan: sanMove,
            bestSan: bestMoveSan,
          );
        }
      }
    } else {
      // Good move traps an opponent piece.
      final trappedOpp = _findTrappedPiece(
        boardAfter,
        victimIsWhite: !isWhiteMove,
        previousBoard: boardBefore,
      );
      if (trappedOpp != null) {
        return MotifFact(
          motif: MotifType.trappedPiece,
          piece: trappedOpp.$2.upperRole,
          square: MotifBoard.squareName(trappedOpp.$1),
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
    }

    return null;
  }

  (int, MotifPiece)? _findTrappedPiece(
    MotifBoard board, {
    required bool victimIsWhite,
    MotifBoard? previousBoard,
  }) {
    for (final entry in board.pieces) {
      final sq = entry.$1;
      final piece = entry.$2;
      if (piece.isWhite != victimIsWhite) continue;
      final pieceVal = PieceValues.ofSymbol(piece.role);
      if (pieceVal < PieceValues.knight) continue;

      if (_isPieceTrappedAt(board, sq, piece)) {
        if (previousBoard != null) {
          final prevPiece = previousBoard.pieceAt(sq);
          if (prevPiece == piece && _isPieceTrappedAt(previousBoard, sq, piece)) {
            continue;
          }
        }
        return (sq, piece);
      }
    }
    return null;
  }

  bool _isPieceTrappedAt(MotifBoard board, int sq, MotifPiece piece) {
    final victimIsWhite = piece.isWhite;

    // A piece cannot be judged trapped while its own king is in check because
    // check-evasion restrictions artificially empty its legal destination list.
    if (board.isInCheck(isWhite: victimIsWhite)) {
      return false;
    }

    final attackers = board.attackersOf(sq, byWhite: !victimIsWhite);
    if (attackers.isEmpty) return false;
    if (board.staticExchangeLoss(sq, defenderIsWhite: victimIsWhite) < 1) {
      return false;
    }

    final dests = board.legalDestinationsFrom(sq);
    for (final dest in dests) {
      final destTarget = board.pieceAt(dest);
      final capVal =
          destTarget != null ? PieceValues.ofSymbol(destTarget.role) : 0;

      // Evaluate the escape square on the post-escape board so X-ray enemy
      // attackers and X-ray friendly defenders through `sq` are both accurate.
      final afterEscape = board.movePieceForQuery(sq, dest);
      if (afterEscape == null) continue;

      final enemyAttackersAtDest =
          afterEscape.attackersOf(dest, byWhite: !victimIsWhite);
      if (enemyAttackersAtDest.isEmpty) {
        return false; // Found a completely safe escape square.
      }

      final seeLossAtDest = afterEscape.staticExchangeLoss(
        dest,
        defenderIsWhite: victimIsWhite,
      );
      if (seeLossAtDest - capVal <= 0) {
        return false; // Escape square is non-losing (capture or defended).
      }
    }

    return true;
  }

  // ---------------------------------------------------------------------------
  // 8. missed_free_piece
  // ---------------------------------------------------------------------------
  MotifFact? _detectMissedFreePiece({
    required MotifBoard boardBefore,
    required AppliedMotifMove? playedMove,
    required List<_TimelineStep> bestSteps,
    required bool isWhiteMove,
    required MoveClassification classification,
    required String uciMove,
    required String? bestMoveUci,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    final isMissableClassification =
        classification == MoveClassification.blunder ||
            classification == MoveClassification.mistake ||
            classification == MoveClassification.miss;
    if (!isMissableClassification || bestSteps.isEmpty) return null;
    if (bestMoveUci != null && bestMoveUci == uciMove) return null;

    final bestFirst = bestSteps.first;
    final captured = bestFirst.move.capturedPiece;
    if (captured == null || captured.isWhite == isWhiteMove) return null;

    final targetSq = bestFirst.move.toSq;
    // If the player still captured on the same square with another piece,
    // they did not ignore the free piece.
    if (playedMove != null && playedMove.toSq == targetSq) return null;

    final isEnPassant = bestFirst.move.movedPiece.role == 'p' &&
        captured.role == 'p' &&
        boardBefore.pieceAt(targetSq) == null;
    final capturedSq = isEnPassant
        ? (isWhiteMove ? targetSq - 8 : targetSq + 8)
        : targetSq;

    if (isEnPassant) {
      final epSeeLoss = bestFirst.boardAfter.staticExchangeLoss(
        targetSq,
        defenderIsWhite: isWhiteMove,
      );
      final epGain = 1 - epSeeLoss;
      if (epGain >= 1) {
        return MotifFact(
          motif: MotifType.missedFreePiece,
          piece: captured.upperRole,
          square: MotifBoard.squareName(capturedSq),
          targetPiece: captured.upperRole,
          targetSquare: MotifBoard.squareName(capturedSq),
          materialDelta: epGain,
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
      return null;
    }

    final isUndefended =
        boardBefore.attackersOf(capturedSq, byWhite: !isWhiteMove).isEmpty;
    final seeGain = boardBefore.staticExchangeLoss(
      capturedSq,
      defenderIsWhite: !isWhiteMove,
    );

    if (isUndefended || seeGain >= 1) {
      final gain =
          seeGain >= 1 ? seeGain : PieceValues.ofSymbol(captured.role);
      return MotifFact(
        motif: MotifType.missedFreePiece,
        piece: captured.upperRole,
        square: MotifBoard.squareName(capturedSq),
        targetPiece: captured.upperRole,
        targetSquare: MotifBoard.squareName(capturedSq),
        materialDelta: gain,
        playedSan: sanMove,
        bestSan: bestMoveSan,
      );
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // 9. material_swing
  // ---------------------------------------------------------------------------
  MotifFact? _detectMaterialSwing({
    required MotifBoard boardBefore,
    required MotifBoard boardAfter,
    required List<_TimelineStep> refutationSteps,
    required List<_TimelineStep> bestSteps,
    required bool isWhiteMove,
    required bool isBadMove,
    required String uciMove,
    required String? bestMoveUci,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    final materialBefore = _moverMaterial(boardBefore, isWhiteMove);
    final refEndBoard =
        refutationSteps.isNotEmpty ? refutationSteps.last.boardAfter : boardAfter;
    final rawRefDelta =
        _moverMaterial(refEndBoard, isWhiteMove) - materialBefore;
    final refDelta = _adjustedRefutationDelta(
      rawDelta: rawRefDelta,
      refutationSteps: refutationSteps,
      isWhiteMove: isWhiteMove,
    );

    if (isBadMove) {
      if (refDelta <= -1) {
        return MotifFact(
          motif: MotifType.materialSwing,
          materialDelta: refDelta,
          playedSan: sanMove,
          bestSan: bestMoveSan,
        );
      }
      if (bestSteps.isNotEmpty &&
          (bestMoveUci == null || bestMoveUci != uciMove)) {
        final bestDelta =
            _moverMaterial(bestSteps.last.boardAfter, isWhiteMove) -
                materialBefore;
        if (bestDelta >= 1) {
          return MotifFact(
            motif: MotifType.materialSwing,
            materialDelta: bestDelta,
            playedSan: sanMove,
            bestSan: bestMoveSan,
          );
        }
      }
    } else if (refDelta.abs() >= 1) {
      return MotifFact(
        motif: MotifType.materialSwing,
        materialDelta: refDelta,
        playedSan: sanMove,
        bestSan: bestMoveSan,
      );
    }

    return null;
  }

  /// Guards odd-length refutation PVs that end on an opponent capture before
  /// the mover's immediate recapture, preventing inflated material-loss swings.
  int _adjustedRefutationDelta({
    required int rawDelta,
    required List<_TimelineStep> refutationSteps,
    required bool isWhiteMove,
  }) {
    if (refutationSteps.isEmpty || refutationSteps.length.isEven) {
      return rawDelta;
    }
    final lastStep = refutationSteps.last;
    if (lastStep.move.capturedPiece == null) {
      return rawDelta;
    }
    final recaptureGain = lastStep.boardAfter.staticExchangeLoss(
      lastStep.move.toSq,
      defenderIsWhite: !isWhiteMove,
    );
    return rawDelta + recaptureGain;
  }

  // ---------------------------------------------------------------------------
  // 8. positional_fallback
  // ---------------------------------------------------------------------------
  MotifFact _detectPositionalFallback({
    required MotifBoard boardBefore,
    required MotifBoard boardAfter,
    required AppliedMotifMove? playedMove,
    required bool isWhiteMove,
    required String sanMove,
    required String? bestMoveSan,
  }) {
    String tag = PositionalTags.generic;
    String? piece;
    String? square;

    if (playedMove != null) {
      piece = playedMove.movedPiece.upperRole;
      square = MotifBoard.squareName(playedMove.toSq);

      final fromRank = playedMove.fromSq ~/ 8;
      final toRank = playedMove.toSq ~/ 8;
      final backRank = isWhiteMove ? 0 : 7;

      if (playedMove.isCastling ||
          sanMove.startsWith('O-O') ||
          sanMove.startsWith('0-0')) {
        tag = PositionalTags.castled;
      } else if ((playedMove.movedPiece.role == 'n' ||
              playedMove.movedPiece.role == 'b') &&
          fromRank == backRank &&
          toRank != backRank) {
        tag = PositionalTags.developedMinor;
      } else if (playedMove.movedPiece.role == 'p' &&
          boardAfter.isPassedPawn(playedMove.toSq, isWhite: isWhiteMove)) {
        tag = PositionalTags.passedPawn;
      } else if (_isKingSafetyMove(boardBefore, boardAfter, playedMove, isWhiteMove)) {
        tag = PositionalTags.kingSafety;
      }
    }

    return MotifFact(
      motif: MotifType.positionalFallback,
      piece: piece,
      square: square,
      positionalTag: tag,
      playedSan: sanMove,
      bestSan: bestMoveSan,
    );
  }

  bool _isKingSafetyMove(
    MotifBoard boardBefore,
    MotifBoard boardAfter,
    AppliedMotifMove move,
    bool isWhiteMove,
  ) {
    if (move.movedPiece.role == 'k') return true;
    if (boardAfter.isInCheck(isWhite: !isWhiteMove)) return true;
    final kingSq = boardAfter.kingSquare(isWhite: isWhiteMove);
    if (kingSq != null && move.movedPiece.role == 'p') {
      final kf = kingSq % 8;
      final kr = kingSq ~/ 8;
      final pf = move.fromSq % 8;
      final pr = move.fromSq ~/ 8;
      if ((pf - kf).abs() <= 1 && (pr - kr).abs() <= 2) {
        return true;
      }
    }
    return false;
  }

  /// Converts an applied [_TimelineStep] into Standard Algebraic Notation (SAN).
  String _formatMoveSan(_TimelineStep step) {
    final move = step.move;
    final boardBefore = step.boardBefore;
    final boardAfter = step.boardAfter;

    final suffix = boardAfter.isCheckmate
        ? '#'
        : (boardAfter.isInCheck(isWhite: !move.movedPiece.isWhite) ? '+' : '');

    if (move.isCastling) {
      final fromFile = move.fromSq % 8;
      final toFile = move.toSq % 8;
      final castle = toFile > fromFile ? 'O-O' : 'O-O-O';
      return '$castle$suffix';
    }

    final dest = MotifBoard.squareName(move.toSq);
    final isCapture = move.capturedPiece != null;
    final fromFileChar = String.fromCharCode('a'.codeUnitAt(0) + (move.fromSq % 8));
    final fromRankChar = '${(move.fromSq ~/ 8) + 1}';

    final buffer = StringBuffer();
    if (move.movedPiece.role == 'p') {
      if (isCapture) {
        buffer.write(fromFileChar);
      }
    } else {
      buffer.write(move.movedPiece.upperRole);
      final ambiguous = <int>[];
      for (final entry in boardBefore.pieces) {
        final sq = entry.$1;
        final piece = entry.$2;
        if (sq == move.fromSq) continue;
        if (piece.isWhite == move.movedPiece.isWhite &&
            piece.role == move.movedPiece.role &&
            boardBefore.legalDestinationsFrom(sq).contains(move.toSq)) {
          ambiguous.add(sq);
        }
      }
      if (ambiguous.isNotEmpty) {
        final sameFile = ambiguous.any((sq) => (sq % 8) == (move.fromSq % 8));
        final sameRank = ambiguous.any((sq) => (sq ~/ 8) == (move.fromSq ~/ 8));
        if (!sameFile) {
          buffer.write(fromFileChar);
        } else if (!sameRank) {
          buffer.write(fromRankChar);
        } else {
          buffer.write('$fromFileChar$fromRankChar');
        }
      }
    }

    if (isCapture) {
      buffer.write('x');
    }
    buffer.write(dest);
    if (move.promotionRole != null && move.promotionRole!.isNotEmpty) {
      buffer.write('=${move.promotionRole!.toUpperCase()}');
    }
    buffer.write(suffix);
    return buffer.toString();
  }

  static List<List<int>> _sliderDirections(String role) {
    switch (role) {
      case 'r':
        return const [
          [1, 0],
          [-1, 0],
          [0, 1],
          [0, -1],
        ];
      case 'b':
        return const [
          [1, 1],
          [1, -1],
          [-1, 1],
          [-1, -1],
        ];
      case 'q':
        return const [
          [1, 0],
          [-1, 0],
          [0, 1],
          [0, -1],
          [1, 1],
          [1, -1],
          [-1, 1],
          [-1, -1],
        ];
      default:
        return const <List<int>>[];
    }
  }
}
