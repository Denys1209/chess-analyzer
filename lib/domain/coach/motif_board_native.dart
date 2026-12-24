import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../core/constants/piece_values.dart';
import '../engine/chess_rules_native.dart';
import 'motif_board.dart';

MotifBoard? motifBoardFromFenImpl(String fen) {
  try {
    final setup = Setup.parseFen(fen);
    final pos = Chess.fromSetup(setup);
    return _NativeMotifBoard(pos);
  } catch (_) {
    return null;
  }
}

class _NativeMotifBoard implements MotifBoard {
  _NativeMotifBoard(Position pos)
      : _pos = pos,
        _board = pos.board,
        _turn = pos.turn;

  _NativeMotifBoard._query({
    required Board board,
    required Side turn,
  })  : _pos = null,
        _board = board,
        _turn = turn;

  final Position? _pos;
  final Board _board;
  final Side _turn;

  @override
  bool get isWhiteTurn => _turn == Side.white;

  @override
  bool get isCheckmate => _pos?.isCheckmate ?? false;

  @override
  bool isInCheck({required bool isWhite}) {
    final kingSq = _board.kingOf(isWhite ? Side.white : Side.black);
    if (kingSq == null) return false;
    final enemy = isWhite ? Side.black : Side.white;
    return _board.attacksTo(kingSq, enemy).isNotEmpty;
  }

  @override
  MotifPiece? pieceAt(int sq) {
    if (sq < 0 || sq > 63) return null;
    final p = _board.pieceAt(sq);
    if (p == null) return null;
    return MotifPiece(
      role: p.role.char.toLowerCase(),
      isWhite: p.color == Side.white,
    );
  }

  @override
  List<(int, MotifPiece)> get pieces {
    final result = <(int, MotifPiece)>[];
    for (final entry in _board.pieces) {
      result.add((
        entry.$1,
        MotifPiece(
          role: entry.$2.role.char.toLowerCase(),
          isWhite: entry.$2.color == Side.white,
        ),
      ));
    }
    return result;
  }

  @override
  int? kingSquare({required bool isWhite}) {
    return _board.kingOf(isWhite ? Side.white : Side.black);
  }

  @override
  AppliedMotifMove? applyUci(String uci) {
    final pos = _pos;
    if (pos == null) return null;
    final trimmed = uci.trim().toLowerCase();
    if (trimmed.length < 4) return null;

    NormalMove? legalMove = _resolveLegalMove(pos, trimmed);
    if (legalMove == null) return null;

    final moving = pos.board.pieceAt(legalMove.from);
    if (moving == null) return null;

    final targetPiece = pos.board.pieceAt(legalMove.to);
    final isCastling = moving.role == Role.king &&
        ((targetPiece != null &&
                targetPiece.role == Role.rook &&
                targetPiece.color == moving.color) ||
            (squareFile(legalMove.to) - squareFile(legalMove.from)).abs() == 2);

    MotifPiece? captured;
    if (!isCastling) {
      if (targetPiece != null && targetPiece.color != moving.color) {
        captured = MotifPiece(
          role: targetPiece.role.char.toLowerCase(),
          isWhite: targetPiece.color == Side.white,
        );
      } else if (moving.role == Role.pawn && legalMove.to == pos.epSquare) {
        captured = MotifPiece(
          role: 'p',
          isWhite: moving.color != Side.white,
        );
      }
    }

    final nextPos = pos.playUnchecked(legalMove);

    // Normalize king destination square for Chess960-style castling moves.
    var destSq = legalMove.to;
    if (isCastling) {
      if (trimmed == 'e1g1') destSq = Squares.g1;
      if (trimmed == 'e1c1') destSq = Squares.c1;
      if (trimmed == 'e8g8') destSq = Squares.g8;
      if (trimmed == 'e8c8') destSq = Squares.c8;
    }

    return AppliedMotifMove(
      uci: normalizeMoveToStandardUci(pos, legalMove),
      fromSq: legalMove.from,
      toSq: destSq,
      movedPiece: MotifPiece(
        role: moving.role.char.toLowerCase(),
        isWhite: moving.color == Side.white,
      ),
      nextBoard: _NativeMotifBoard(nextPos),
      capturedPiece: captured,
      promotionRole: legalMove.promotion?.char.toLowerCase(),
      isCastling: isCastling,
    );
  }

  NormalMove? _resolveLegalMove(Position pos, String uci) {
    final parsed = Move.fromUci(uci);
    if (parsed is NormalMove && pos.isLegal(parsed)) {
      return parsed;
    }
    for (final entry in pos.legalMoves.entries) {
      final from = entry.key;
      for (final to in entry.value.squares) {
        final candidate = NormalMove(from: from, to: to);
        if (normalizeMoveToStandardUci(pos, candidate) == uci) {
          return candidate;
        }
      }
    }
    return null;
  }

  /// Returns `true` if the piece on [fromSq] of [moverSide] can legally move
  /// to [targetSq] under [occupied] without exposing [moverSide]'s king to
  /// check (pin-aware and king-safety-aware).
  bool _isLegalCaptureOnBoard(
    int fromSq,
    int targetSq,
    Side moverSide,
    SquareSet occupied,
  ) {
    final kingSq = _board.kingOf(moverSide);
    if (kingSq == null) return true;
    final movingPiece = _board.pieceAt(fromSq);
    if (movingPiece == null) return false;

    final nextOcc = occupied.withoutSquare(fromSq).withSquare(targetSq);
    final checkTargetSq = movingPiece.role == Role.king ? targetSq : kingSq;
    final enemyAttackers = _board
        .attacksTo(checkTargetSq, moverSide.opposite, occupied: nextOcc)
        .intersect(nextOcc.withoutSquare(targetSq));
    return enemyAttackers.isEmpty;
  }

  @override
  List<int> attackersOf(int targetSq, {required bool byWhite}) {
    if (targetSq < 0 || targetSq > 63) return const <int>[];
    final side = byWhite ? Side.white : Side.black;
    final set = _board.attacksTo(targetSq, side);
    final targetPiece = _board.pieceAt(targetSq);
    // A pinned piece still gives check to the opponent's king.
    if (targetPiece != null &&
        targetPiece.role == Role.king &&
        targetPiece.color != side) {
      return set.squares.toList(growable: false);
    }
    return set.squares
        .where((sq) => _isLegalCaptureOnBoard(sq, targetSq, side, _board.occupied))
        .toList(growable: false);
  }

  @override
  List<int> attackedSquaresBy(int fromSq) {
    if (fromSq < 0 || fromSq > 63) return const <int>[];
    final p = _board.pieceAt(fromSq);
    if (p == null) return const <int>[];
    final set = attacks(p, fromSq, _board.occupied);
    return set.squares.toList(growable: false);
  }

  @override
  int staticExchangeLoss(int targetSq, {required bool defenderIsWhite}) {
    final targetPiece = _board.pieceAt(targetSq);
    final defender = defenderIsWhite ? Side.white : Side.black;
    if (targetPiece == null || targetPiece.color != defender) return 0;

    final attacker = defender.opposite;
    final gains = <int>[];
    var occupied = _board.occupied;
    var sideToCapture = attacker;
    var currentVal = targetPiece.role == Role.king
        ? 100
        : PieceValues.ofSymbol(targetPiece.role.char);

    while (true) {
      final attackers = _board
          .attacksTo(targetSq, sideToCapture, occupied: occupied)
          .intersect(occupied);
      if (attackers.isEmpty) break;

      Square? leastSq;
      var leastVal = 999;
      for (final sq in attackers.squares) {
        if (!_isLegalCaptureOnBoard(sq, targetSq, sideToCapture, occupied)) {
          continue;
        }
        final p = _board.pieceAt(sq);
        if (p == null) continue;
        final val = p.role == Role.king ? 100 : PieceValues.ofSymbol(p.role.char);
        if (val < leastVal) {
          leastVal = val;
          leastSq = sq;
        }
      }
      if (leastSq == null) break;

      gains.add(currentVal);
      occupied = occupied.withoutSquare(leastSq);
      currentVal = leastVal;
      sideToCapture = sideToCapture.opposite;
    }

    if (gains.isEmpty) return 0;
    for (var i = gains.length - 1; i > 0; i--) {
      gains[i - 1] = gains[i - 1] - math.max(0, gains[i]);
    }
    return math.max(0, gains.first);
  }

  @override
  List<int> legalDestinationsFrom(int fromSq) {
    final piece = _board.pieceAt(fromSq);
    if (piece == null) return const <int>[];
    final pos = _pos;
    if (pos != null && (piece.color == Side.white) == isWhiteTurn) {
      final dests = pos.legalMoves[fromSq];
      if (dests == null) return const <int>[];
      return dests.squares.toList(growable: false);
    }

    // If querying the non-moving side when the current side-to-move is NOT in
    // check, use a flipped-turn Chess position; otherwise compute own-king-safe
    // destinations directly so we never trigger an illegal oppositeCheck setup.
    final canFlipTurn = pos != null &&
        !isInCheck(isWhite: isWhiteTurn) &&
        _board.kingOf(Side.white) != null &&
        _board.kingOf(Side.black) != null;
    if (canFlipTurn) {
      final flippedSetup = Setup(
        board: _board,
        turn: piece.color,
        unmovedRooks: SquareSet.empty,
        epSquare: null,
        halfmoves: pos.halfmoves,
        fullmoves: pos.fullmoves,
      );
      final flippedPos = Chess.fromSetup(flippedSetup);
      final dests = flippedPos.legalMoves[fromSq];
      if (dests == null) return const <int>[];
      return dests.squares.toList(growable: false);
    }

    return _ownKingSafeDestinations(fromSq, piece);
  }

  List<int> _ownKingSafeDestinations(int fromSq, Piece piece) {
    final candidates = <int>[];
    if (piece.role == Role.pawn) {
      final r = squareRank(fromSq);
      final f = squareFile(fromSq);
      final dir = piece.color == Side.white ? 1 : -1;
      final startRank = piece.color == Side.white ? 1 : 6;
      final nr = r + dir;
      if (nr >= 0 && nr <= 7) {
        final oneStep = nr * 8 + f;
        if (_board.pieceAt(oneStep) == null) {
          candidates.add(oneStep);
          if (r == startRank) {
            final twoStep = (r + 2 * dir) * 8 + f;
            if (_board.pieceAt(twoStep) == null) {
              candidates.add(twoStep);
            }
          }
        }
        for (final df in const [-1, 1]) {
          final nf = f + df;
          if (nf >= 0 && nf <= 7) {
            final diagSq = nr * 8 + nf;
            final target = _board.pieceAt(diagSq);
            if (target != null && target.color != piece.color) {
              candidates.add(diagSq);
            }
          }
        }
      }
    } else {
      final friendly = _board.bySide(piece.color);
      final pseudo = attacks(piece, fromSq, _board.occupied).diff(friendly);
      candidates.addAll(pseudo.squares);
    }

    final legal = <int>[];
    for (final to in candidates) {
      if (_isLegalCaptureOnBoard(fromSq, to, piece.color, _board.occupied)) {
        legal.add(to);
      }
    }
    return legal;
  }

  @override
  MotifBoard? movePieceForQuery(int fromSq, int toSq) {
    if (fromSq < 0 || fromSq > 63 || toSq < 0 || toSq > 63) return null;
    final piece = _board.pieceAt(fromSq);
    if (piece == null) return null;
    final nextBoard = _board.removePieceAt(fromSq).setPieceAt(toSq, piece);
    return _NativeMotifBoard._query(
      board: nextBoard,
      turn: piece.color.opposite,
    );
  }

  @override
  int materialBalanceWhite() {
    var balance = 0;
    for (final entry in _board.pieces) {
      final val = PieceValues.ofSymbol(entry.$2.role.char);
      balance += entry.$2.color == Side.white ? val : -val;
    }
    return balance;
  }

  @override
  bool isPassedPawn(int sq, {required bool isWhite}) {
    final p = _board.pieceAt(sq);
    if (p == null || p.role != Role.pawn) return false;
    if ((p.color == Side.white) != isWhite) return false;

    final file = squareFile(sq);
    final rank = squareRank(sq);
    final enemySide = isWhite ? Side.black : Side.white;
    final enemyPawns = _board.byPiece(Piece(color: enemySide, role: Role.pawn));

    for (final enemySq in enemyPawns.squares) {
      final ef = squareFile(enemySq);
      final er = squareRank(enemySq);
      if ((ef - file).abs() <= 1) {
        if (isWhite && er > rank) return false;
        if (!isWhite && er < rank) return false;
      }
    }
    return true;
  }
}
