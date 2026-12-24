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
  _NativeMotifBoard(this._pos);

  final Position _pos;

  @override
  bool get isWhiteTurn => _pos.turn == Side.white;

  @override
  bool get isCheckmate => _pos.isCheckmate;

  @override
  bool isInCheck({required bool isWhite}) {
    final kingSq = _pos.board.kingOf(isWhite ? Side.white : Side.black);
    if (kingSq == null) return false;
    final enemy = isWhite ? Side.black : Side.white;
    return _pos.board.attacksTo(kingSq, enemy).isNotEmpty;
  }

  @override
  MotifPiece? pieceAt(int sq) {
    if (sq < 0 || sq > 63) return null;
    final p = _pos.board.pieceAt(sq);
    if (p == null) return null;
    return MotifPiece(
      role: p.role.char.toLowerCase(),
      isWhite: p.color == Side.white,
    );
  }

  @override
  List<(int, MotifPiece)> get pieces {
    final result = <(int, MotifPiece)>[];
    for (final entry in _pos.board.pieces) {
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
    return _pos.board.kingOf(isWhite ? Side.white : Side.black);
  }

  @override
  AppliedMotifMove? applyUci(String uci) {
    final trimmed = uci.trim().toLowerCase();
    if (trimmed.length < 4) return null;

    NormalMove? legalMove = _resolveLegalMove(trimmed);
    if (legalMove == null) return null;

    final moving = _pos.board.pieceAt(legalMove.from);
    if (moving == null) return null;

    final targetPiece = _pos.board.pieceAt(legalMove.to);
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
      } else if (moving.role == Role.pawn && legalMove.to == _pos.epSquare) {
        captured = MotifPiece(
          role: 'p',
          isWhite: moving.color != Side.white,
        );
      }
    }

    final nextPos = _pos.playUnchecked(legalMove);

    // Normalize king destination square for Chess960-style castling moves.
    var destSq = legalMove.to;
    if (isCastling) {
      if (trimmed == 'e1g1') destSq = Squares.g1;
      if (trimmed == 'e1c1') destSq = Squares.c1;
      if (trimmed == 'e8g8') destSq = Squares.g8;
      if (trimmed == 'e8c8') destSq = Squares.c8;
    }

    return AppliedMotifMove(
      uci: normalizeMoveToStandardUci(_pos, legalMove),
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

  NormalMove? _resolveLegalMove(String uci) {
    final parsed = Move.fromUci(uci);
    if (parsed is NormalMove && _pos.isLegal(parsed)) {
      return parsed;
    }
    for (final entry in _pos.legalMoves.entries) {
      final from = entry.key;
      for (final to in entry.value.squares) {
        final candidate = NormalMove(from: from, to: to);
        if (normalizeMoveToStandardUci(_pos, candidate) == uci) {
          return candidate;
        }
      }
    }
    return null;
  }

  @override
  List<int> attackersOf(int targetSq, {required bool byWhite}) {
    if (targetSq < 0 || targetSq > 63) return const <int>[];
    final side = byWhite ? Side.white : Side.black;
    final set = _pos.board.attacksTo(targetSq, side);
    return set.squares.toList(growable: false);
  }

  @override
  List<int> attackedSquaresBy(int fromSq) {
    if (fromSq < 0 || fromSq > 63) return const <int>[];
    final p = _pos.board.pieceAt(fromSq);
    if (p == null) return const <int>[];
    final set = attacks(p, fromSq, _pos.board.occupied);
    return set.squares.toList(growable: false);
  }

  @override
  int staticExchangeLoss(int targetSq, {required bool defenderIsWhite}) {
    final targetPiece = _pos.board.pieceAt(targetSq);
    final defender = defenderIsWhite ? Side.white : Side.black;
    if (targetPiece == null || targetPiece.color != defender) return 0;

    final attacker = defender.opposite;
    final gains = <int>[];
    var occupied = _pos.board.occupied;
    var sideToCapture = attacker;
    var currentVal = targetPiece.role == Role.king
        ? 100
        : PieceValues.ofSymbol(targetPiece.role.char);

    while (true) {
      final attackers = _pos.board
          .attacksTo(targetSq, sideToCapture, occupied: occupied)
          .intersect(occupied);
      if (attackers.isEmpty) break;

      Square? leastSq;
      var leastVal = 999;
      for (final sq in attackers.squares) {
        final p = _pos.board.pieceAt(sq);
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
    final piece = _pos.board.pieceAt(fromSq);
    if (piece == null) return const <int>[];
    if ((piece.color == Side.white) == isWhiteTurn) {
      final dests = _pos.legalMoves[fromSq];
      if (dests == null) return const <int>[];
      return dests.squares.toList(growable: false);
    }
    // If querying the non-moving side, generate moves from a flipped-turn setup
    // so trapped-piece checks work regardless of whose turn it currently is.
    final flippedSetup = Setup(
      board: _pos.board,
      turn: piece.color,
      unmovedRooks: SquareSet.empty,
      epSquare: null,
      halfmoves: _pos.halfmoves,
      fullmoves: _pos.fullmoves,
    );
    try {
      final flippedPos = Chess.fromSetup(flippedSetup);
      final dests = flippedPos.legalMoves[fromSq];
      if (dests == null) return const <int>[];
      return dests.squares.toList(growable: false);
    } catch (_) {
      return const <int>[];
    }
  }

  @override
  int materialBalanceWhite() {
    var balance = 0;
    for (final entry in _pos.board.pieces) {
      final val = PieceValues.ofSymbol(entry.$2.role.char);
      balance += entry.$2.color == Side.white ? val : -val;
    }
    return balance;
  }

  @override
  bool isPassedPawn(int sq, {required bool isWhite}) {
    final p = _pos.board.pieceAt(sq);
    if (p == null || p.role != Role.pawn) return false;
    if ((p.color == Side.white) != isWhite) return false;

    final file = squareFile(sq);
    final rank = squareRank(sq);
    final enemySide = isWhite ? Side.black : Side.white;
    final enemyPawns = _pos.board.byPiece(Piece(color: enemySide, role: Role.pawn));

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
