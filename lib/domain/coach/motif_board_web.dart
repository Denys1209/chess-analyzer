import 'dart:math' as math;

import '../../core/constants/piece_values.dart';
import 'motif_board.dart';

MotifBoard? motifBoardFromFenImpl(String fen) {
  try {
    return _WebMotifBoard.fromFen(fen);
  } catch (_) {
    return null;
  }
}

int? _parseSq(String s) {
  if (s.length != 2) return null;
  final f = s.codeUnitAt(0) - 'a'.codeUnitAt(0);
  final r = s.codeUnitAt(1) - '1'.codeUnitAt(0);
  if (f < 0 || f > 7 || r < 0 || r > 7) return null;
  return r * 8 + f;
}

class _WebMotifBoard implements MotifBoard {
  _WebMotifBoard({
    required this.squares,
    required this.isWhiteTurn,
    required this.castling,
    required this.epSquare,
  });

  final List<MotifPiece?> squares; // length 64, a1=0..h8=63
  @override
  final bool isWhiteTurn;
  final String castling;
  final int? epSquare;

  static _WebMotifBoard? fromFen(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return null;
    final ranks = parts[0].split('/');
    if (ranks.length != 8) return null;

    final squares = List<MotifPiece?>.filled(64, null);
    for (var r = 0; r < 8; r++) {
      var f = 0;
      final boardRank = 7 - r;
      for (final ch in ranks[r].split('')) {
        final digit = int.tryParse(ch);
        if (digit != null) {
          f += digit;
        } else if (f < 8) {
          final isWhite = ch.codeUnitAt(0) < 97;
          squares[boardRank * 8 + f] = MotifPiece(
            role: ch.toLowerCase(),
            isWhite: isWhite,
          );
          f++;
        }
      }
    }
    final isWhiteTurn = parts.length < 2 || parts[1] == 'w';
    final castling = parts.length >= 3 ? parts[2] : '-';
    final epSquare =
        (parts.length >= 4 && parts[3] != '-') ? _parseSq(parts[3]) : null;
    return _WebMotifBoard(
      squares: squares,
      isWhiteTurn: isWhiteTurn,
      castling: castling,
      epSquare: epSquare,
    );
  }

  @override
  bool get isCheckmate {
    if (!isInCheck(isWhite: isWhiteTurn)) return false;
    for (var sq = 0; sq < 64; sq++) {
      final p = squares[sq];
      if (p != null && p.isWhite == isWhiteTurn) {
        if (legalDestinationsFrom(sq).isNotEmpty) return false;
      }
    }
    return true;
  }

  @override
  bool isInCheck({required bool isWhite}) {
    final kSq = kingSquare(isWhite: isWhite);
    if (kSq == null) return false;
    return _rawAttackersOf(kSq, byWhite: !isWhite).isNotEmpty;
  }

  @override
  MotifPiece? pieceAt(int sq) {
    if (sq < 0 || sq > 63) return null;
    return squares[sq];
  }

  @override
  List<(int, MotifPiece)> get pieces {
    final result = <(int, MotifPiece)>[];
    for (var sq = 0; sq < 64; sq++) {
      final p = squares[sq];
      if (p != null) result.add((sq, p));
    }
    return result;
  }

  @override
  int? kingSquare({required bool isWhite}) {
    for (var sq = 0; sq < 64; sq++) {
      final p = squares[sq];
      if (p != null && p.role == 'k' && p.isWhite == isWhite) return sq;
    }
    return null;
  }

  _WebMotifBoard _applyRaw(int from, int to, String? promo) {
    final next = List<MotifPiece?>.from(squares);
    final moving = next[from];
    if (moving == null) return this;

    next[from] = null;
    if (moving.role == 'p' && to == epSquare) {
      final capSq = moving.isWhite ? to - 8 : to + 8;
      if (capSq >= 0 && capSq < 64) next[capSq] = null;
    }

    if (moving.role == 'k' && (to - from).abs() == 2) {
      if (to == 6) {
        next[5] = next[7];
        next[7] = null;
      } else if (to == 2) {
        next[3] = next[0];
        next[0] = null;
      } else if (to == 62) {
        next[61] = next[63];
        next[63] = null;
      } else if (to == 58) {
        next[59] = next[56];
        next[56] = null;
      }
    }

    next[to] = promo != null
        ? MotifPiece(role: promo, isWhite: moving.isWhite)
        : moving;

    var nextCastle = castling;
    if (from == 4 || to == 4) {
      nextCastle = nextCastle.replaceAll('K', '').replaceAll('Q', '');
    }
    if (from == 60 || to == 60) {
      nextCastle = nextCastle.replaceAll('k', '').replaceAll('q', '');
    }
    if (from == 7 || to == 7) nextCastle = nextCastle.replaceAll('K', '');
    if (from == 0 || to == 0) nextCastle = nextCastle.replaceAll('Q', '');
    if (from == 63 || to == 63) nextCastle = nextCastle.replaceAll('k', '');
    if (from == 56 || to == 56) nextCastle = nextCastle.replaceAll('q', '');
    if (nextCastle.isEmpty) nextCastle = '-';

    int? nextEp;
    if (moving.role == 'p' && (to - from).abs() == 16) {
      nextEp = (from + to) ~/ 2;
    }

    return _WebMotifBoard(
      squares: next,
      isWhiteTurn: !isWhiteTurn,
      castling: nextCastle,
      epSquare: nextEp,
    );
  }

  @override
  AppliedMotifMove? applyUci(String uci) {
    final trimmed = uci.trim().toLowerCase();
    if (trimmed.length < 4) return null;
    final from = _parseSq(trimmed.substring(0, 2));
    final to = _parseSq(trimmed.substring(2, 4));
    if (from == null || to == null) return null;
    final promo = trimmed.length >= 5 ? trimmed[4] : null;

    final moving = squares[from];
    if (moving == null || moving.isWhite != isWhiteTurn) return null;

    final legalDests = legalDestinationsFrom(from);
    if (!legalDests.contains(to)) return null;

    final isCastling = moving.role == 'k' && (to - from).abs() == 2;
    MotifPiece? captured = squares[to];
    if (captured == null && moving.role == 'p' && to == epSquare) {
      captured = MotifPiece(role: 'p', isWhite: !moving.isWhite);
    }

    final nextBoard = _applyRaw(from, to, promo);
    return AppliedMotifMove(
      uci: trimmed,
      fromSq: from,
      toSq: to,
      movedPiece: moving,
      nextBoard: nextBoard,
      capturedPiece: captured,
      promotionRole: promo,
      isCastling: isCastling,
    );
  }

  bool _isLegalCapture(
    int fromSq,
    int targetSq,
    bool moverIsWhite, {
    Set<int>? removedSquares,
  }) {
    final kSq = kingSquare(isWhite: moverIsWhite);
    if (kSq == null) return true;
    final moving = squares[fromSq];
    if (moving == null) return false;

    final nextRemoved = <int>{
      if (removedSquares != null) ...removedSquares,
      fromSq,
    };
    final checkTargetSq = moving.role == 'k' ? targetSq : kSq;
    final enemyAttackers = _rawAttackersOf(
      checkTargetSq,
      byWhite: !moverIsWhite,
      removedSquares: nextRemoved,
      occupiedOverride: targetSq,
    );
    return enemyAttackers.where((sq) => sq != targetSq).isEmpty;
  }

  @override
  List<int> attackersOf(int targetSq, {required bool byWhite}) {
    if (targetSq < 0 || targetSq > 63) return const <int>[];
    final raw = _rawAttackersOf(targetSq, byWhite: byWhite);
    final targetPiece = squares[targetSq];
    if (targetPiece != null &&
        targetPiece.role == 'k' &&
        targetPiece.isWhite != byWhite) {
      return raw;
    }
    return raw
        .where((sq) => _isLegalCapture(sq, targetSq, byWhite))
        .toList(growable: false);
  }

  List<int> _rawAttackersOf(
    int targetSq, {
    required bool byWhite,
    Set<int>? removedSquares,
    int? occupiedOverride,
  }) {
    if (targetSq < 0 || targetSq > 63) return const <int>[];
    final result = <int>[];
    final r = targetSq ~/ 8;
    final f = targetSq % 8;

    MotifPiece? at(int sq) {
      if (occupiedOverride != null && sq == occupiedOverride) {
        return const MotifPiece(role: 'p', isWhite: true);
      }
      if (removedSquares != null && removedSquares.contains(sq)) return null;
      return squares[sq];
    }

    // Pawns
    final pawnRank = byWhite ? r - 1 : r + 1;
    if (pawnRank >= 0 && pawnRank <= 7) {
      for (final df in const [-1, 1]) {
        final nf = f + df;
        if (nf >= 0 && nf <= 7) {
          final sq = pawnRank * 8 + nf;
          final p = at(sq);
          if (p != null && p.isWhite == byWhite && p.role == 'p') {
            result.add(sq);
          }
        }
      }
    }

    // Knights
    const knightDeltas = [
      [-2, -1],
      [-2, 1],
      [-1, -2],
      [-1, 2],
      [1, -2],
      [1, 2],
      [2, -1],
      [2, 1],
    ];
    for (final d in knightDeltas) {
      final nr = r + d[0];
      final nf = f + d[1];
      if (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
        final sq = nr * 8 + nf;
        final p = at(sq);
        if (p != null && p.isWhite == byWhite && p.role == 'n') {
          result.add(sq);
        }
      }
    }

    // King
    for (var dr = -1; dr <= 1; dr++) {
      for (var df = -1; df <= 1; df++) {
        if (dr == 0 && df == 0) continue;
        final nr = r + dr;
        final nf = f + df;
        if (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
          final sq = nr * 8 + nf;
          final p = at(sq);
          if (p != null && p.isWhite == byWhite && p.role == 'k') {
            result.add(sq);
          }
        }
      }
    }

    // Orthogonal sliders (R, Q)
    const ortho = [
      [1, 0],
      [-1, 0],
      [0, 1],
      [0, -1],
    ];
    for (final d in ortho) {
      var nr = r + d[0];
      var nf = f + d[1];
      while (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
        final sq = nr * 8 + nf;
        final p = at(sq);
        if (p != null) {
          if (p.isWhite == byWhite && (p.role == 'r' || p.role == 'q')) {
            result.add(sq);
          }
          break;
        }
        nr += d[0];
        nf += d[1];
      }
    }

    // Diagonal sliders (B, Q)
    const diag = [
      [1, 1],
      [1, -1],
      [-1, 1],
      [-1, -1],
    ];
    for (final d in diag) {
      var nr = r + d[0];
      var nf = f + d[1];
      while (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
        final sq = nr * 8 + nf;
        final p = at(sq);
        if (p != null) {
          if (p.isWhite == byWhite && (p.role == 'b' || p.role == 'q')) {
            result.add(sq);
          }
          break;
        }
        nr += d[0];
        nf += d[1];
      }
    }

    return result;
  }

  @override
  List<int> attackedSquaresBy(int fromSq) {
    if (fromSq < 0 || fromSq > 63) return const <int>[];
    final p = squares[fromSq];
    if (p == null) return const <int>[];

    final r = fromSq ~/ 8;
    final f = fromSq % 8;
    final result = <int>[];

    if (p.role == 'p') {
      final nr = r + (p.isWhite ? 1 : -1);
      if (nr >= 0 && nr <= 7) {
        if (f > 0) result.add(nr * 8 + (f - 1));
        if (f < 7) result.add(nr * 8 + (f + 1));
      }
      return result;
    }

    if (p.role == 'n') {
      const deltas = [
        [-2, -1],
        [-2, 1],
        [-1, -2],
        [-1, 2],
        [1, -2],
        [1, 2],
        [2, -1],
        [2, 1],
      ];
      for (final d in deltas) {
        final nr = r + d[0];
        final nf = f + d[1];
        if (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
          result.add(nr * 8 + nf);
        }
      }
      return result;
    }

    if (p.role == 'k') {
      for (var dr = -1; dr <= 1; dr++) {
        for (var df = -1; df <= 1; df++) {
          if (dr == 0 && df == 0) continue;
          final nr = r + dr;
          final nf = f + df;
          if (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
            result.add(nr * 8 + nf);
          }
        }
      }
      return result;
    }

    final dirs = <List<int>>[
      if (p.role == 'r' || p.role == 'q') ...[
        [1, 0],
        [-1, 0],
        [0, 1],
        [0, -1],
      ],
      if (p.role == 'b' || p.role == 'q') ...[
        [1, 1],
        [1, -1],
        [-1, 1],
        [-1, -1],
      ],
    ];

    for (final d in dirs) {
      var nr = r + d[0];
      var nf = f + d[1];
      while (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
        final sq = nr * 8 + nf;
        result.add(sq);
        if (squares[sq] != null) break;
        nr += d[0];
        nf += d[1];
      }
    }
    return result;
  }

  @override
  int staticExchangeLoss(int targetSq, {required bool defenderIsWhite}) {
    final target = squares[targetSq];
    if (target == null || target.isWhite != defenderIsWhite) return 0;

    final gains = <int>[];
    final removed = <int>{};
    var sideToCapture = !defenderIsWhite;
    var currentVal = target.role == 'k' ? 100 : PieceValues.ofSymbol(target.role);

    while (true) {
      final attackers = _rawAttackersOf(
        targetSq,
        byWhite: sideToCapture,
        removedSquares: removed,
      );
      if (attackers.isEmpty) break;

      int? leastSq;
      var leastVal = 999;
      for (final sq in attackers) {
        if (!_isLegalCapture(
          sq,
          targetSq,
          sideToCapture,
          removedSquares: removed,
        )) {
          continue;
        }
        final p = squares[sq];
        if (p == null) continue;
        final val = p.role == 'k' ? 100 : PieceValues.ofSymbol(p.role);
        if (val < leastVal) {
          leastVal = val;
          leastSq = sq;
        }
      }
      if (leastSq == null) break;

      gains.add(currentVal);
      removed.add(leastSq);
      currentVal = leastVal;
      sideToCapture = !sideToCapture;
    }

    if (gains.isEmpty) return 0;
    for (var i = gains.length - 1; i > 0; i--) {
      gains[i - 1] = gains[i - 1] - math.max(0, gains[i]);
    }
    return math.max(0, gains.first);
  }

  @override
  List<int> legalDestinationsFrom(int fromSq) {
    final p = squares[fromSq];
    if (p == null) return const <int>[];

    final r = fromSq ~/ 8;
    final f = fromSq % 8;
    final pseudo = <int>[];

    if (p.role == 'p') {
      final dir = p.isWhite ? 1 : -1;
      final startRank = p.isWhite ? 1 : 6;
      final oneStep = (r + dir) * 8 + f;
      if (r + dir >= 0 && r + dir <= 7 && squares[oneStep] == null) {
        pseudo.add(oneStep);
        if (r == startRank) {
          final twoStep = (r + 2 * dir) * 8 + f;
          if (squares[twoStep] == null) pseudo.add(twoStep);
        }
      }
      for (final df in const [-1, 1]) {
        final nf = f + df;
        final nr = r + dir;
        if (nf < 0 || nf > 7 || nr < 0 || nr > 7) continue;
        final to = nr * 8 + nf;
        final t = squares[to];
        if ((t != null && t.isWhite != p.isWhite) || to == epSquare) {
          pseudo.add(to);
        }
      }
    } else if (p.role == 'k') {
      for (final to in attackedSquaresBy(fromSq)) {
        final t = squares[to];
        if (t == null || t.isWhite != p.isWhite) pseudo.add(to);
      }
      if (!isInCheck(isWhite: p.isWhite)) {
        if (p.isWhite && fromSq == 4) {
          if (castling.contains('K') &&
              squares[5] == null &&
              squares[6] == null &&
              _rawAttackersOf(5, byWhite: false).isEmpty &&
              _rawAttackersOf(6, byWhite: false).isEmpty) {
            pseudo.add(6);
          }
          if (castling.contains('Q') &&
              squares[3] == null &&
              squares[2] == null &&
              squares[1] == null &&
              _rawAttackersOf(3, byWhite: false).isEmpty &&
              _rawAttackersOf(2, byWhite: false).isEmpty) {
            pseudo.add(2);
          }
        } else if (!p.isWhite && fromSq == 60) {
          if (castling.contains('k') &&
              squares[61] == null &&
              squares[62] == null &&
              _rawAttackersOf(61, byWhite: true).isEmpty &&
              _rawAttackersOf(62, byWhite: true).isEmpty) {
            pseudo.add(62);
          }
          if (castling.contains('q') &&
              squares[59] == null &&
              squares[58] == null &&
              squares[57] == null &&
              _rawAttackersOf(59, byWhite: true).isEmpty &&
              _rawAttackersOf(58, byWhite: true).isEmpty) {
            pseudo.add(58);
          }
        }
      }
    } else {
      for (final to in attackedSquaresBy(fromSq)) {
        final t = squares[to];
        if (t == null || t.isWhite != p.isWhite) pseudo.add(to);
      }
    }

    final legal = <int>[];
    for (final to in pseudo) {
      final after = _applyRaw(fromSq, to, null);
      if (!after.isInCheck(isWhite: p.isWhite)) {
        legal.add(to);
      }
    }
    return legal;
  }

  @override
  MotifBoard? movePieceForQuery(int fromSq, int toSq) {
    if (fromSq < 0 || fromSq > 63 || toSq < 0 || toSq > 63) return null;
    final moving = squares[fromSq];
    if (moving == null) return null;
    final next = List<MotifPiece?>.from(squares);
    next[fromSq] = null;
    next[toSq] = moving;
    return _WebMotifBoard(
      squares: next,
      isWhiteTurn: !moving.isWhite,
      castling: '-',
      epSquare: null,
    );
  }

  @override
  int materialBalanceWhite() {
    var balance = 0;
    for (var sq = 0; sq < 64; sq++) {
      final p = squares[sq];
      if (p == null) continue;
      final val = PieceValues.ofSymbol(p.role);
      balance += p.isWhite ? val : -val;
    }
    return balance;
  }

  @override
  bool isPassedPawn(int sq, {required bool isWhite}) {
    final p = squares[sq];
    if (p == null || p.role != 'p' || p.isWhite != isWhite) return false;
    final file = sq % 8;
    final rank = sq ~/ 8;
    for (var i = 0; i < 64; i++) {
      final other = squares[i];
      if (other == null || other.role != 'p' || other.isWhite == isWhite) {
        continue;
      }
      final ef = i % 8;
      final er = i ~/ 8;
      if ((ef - file).abs() <= 1) {
        if (isWhite && er > rank) return false;
        if (!isWhite && er < rank) return false;
      }
    }
    return true;
  }
}
