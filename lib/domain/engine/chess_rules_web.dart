import 'dart:math' as math;

import '../../core/constants/piece_values.dart';
import '../models/engine_eval.dart';
import 'chess_rules.dart';

/// Pure-Dart 8x8 chess board and PGN/FEN engine for Flutter Web builds
/// (where `dartchess` 0.6.1 cannot compile under `dart2js` due to 64-bit
/// bitboard literals).
class _WebMove {
  const _WebMove(this.from, this.to, [this.promo]);

  final int from; // 0..63 (a1=0, h8=63)
  final int to;
  final String? promo; // 'q','r','b','n'

  String get uci => '${_sqName(from)}${_sqName(to)}${promo ?? ''}';
}

String _sqName(int sq) {
  final file = String.fromCharCode('a'.codeUnitAt(0) + (sq % 8));
  final rank = (sq ~/ 8) + 1;
  return '$file$rank';
}

int? _parseSq(String s) {
  if (s.length != 2) return null;
  final f = s.codeUnitAt(0) - 'a'.codeUnitAt(0);
  final r = s.codeUnitAt(1) - '1'.codeUnitAt(0);
  if (f < 0 || f > 7 || r < 0 || r > 7) return null;
  return r * 8 + f;
}

class _WebBoard {
  _WebBoard({
    required this.squares,
    required this.whiteToMove,
    required this.castling,
    required this.epSquare,
    required this.halfmove,
    required this.fullmove,
  });

  final List<String?> squares; // length 64, 'P','N','B','R','Q','K','p',...
  final bool whiteToMove;
  final String castling;
  final int? epSquare;
  final int halfmove;
  final int fullmove;

  static _WebBoard initial() => fromFen(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );

  static _WebBoard fromFen(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    final squares = List<String?>.filled(64, null);
    final ranks = parts[0].split('/');
    for (var r = 0; r < 8 && r < ranks.length; r++) {
      var f = 0;
      final boardRank = 7 - r;
      for (final ch in ranks[r].split('')) {
        final digit = int.tryParse(ch);
        if (digit != null) {
          f += digit;
        } else if (f < 8) {
          squares[boardRank * 8 + f] = ch;
          f++;
        }
      }
    }
    final whiteToMove = parts.length < 2 || parts[1] == 'w';
    final castling = parts.length >= 3 ? parts[2] : '-';
    final epSquare =
        (parts.length >= 4 && parts[3] != '-') ? _parseSq(parts[3]) : null;
    final halfmove = parts.length >= 5 ? (int.tryParse(parts[4]) ?? 0) : 0;
    final fullmove = parts.length >= 6 ? (int.tryParse(parts[5]) ?? 1) : 1;
    return _WebBoard(
      squares: squares,
      whiteToMove: whiteToMove,
      castling: castling,
      epSquare: epSquare,
      halfmove: halfmove,
      fullmove: fullmove,
    );
  }

  String toFen() {
    final sb = StringBuffer();
    for (var r = 7; r >= 0; r--) {
      var empty = 0;
      for (var f = 0; f < 8; f++) {
        final p = squares[r * 8 + f];
        if (p == null) {
          empty++;
        } else {
          if (empty > 0) {
            sb.write(empty);
            empty = 0;
          }
          sb.write(p);
        }
      }
      if (empty > 0) sb.write(empty);
      if (r > 0) sb.write('/');
    }
    final turn = whiteToMove ? 'w' : 'b';
    final c = castling.isEmpty ? '-' : castling;
    final ep = epSquare == null ? '-' : _sqName(epSquare!);
    return '$sb $turn $c $ep $halfmove $fullmove';
  }

  static bool _isWhite(String p) => p.codeUnitAt(0) < 97;

  bool _isSquareAttacked(int sq, {required bool byWhite}) {
    final r = sq ~/ 8;
    final f = sq % 8;

    // Pawns
    final pawnRank = byWhite ? r - 1 : r + 1;
    if (pawnRank >= 0 && pawnRank <= 7) {
      final targetPawn = byWhite ? 'P' : 'p';
      if (f > 0 && squares[pawnRank * 8 + (f - 1)] == targetPawn) return true;
      if (f < 7 && squares[pawnRank * 8 + (f + 1)] == targetPawn) return true;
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
    final targetKnight = byWhite ? 'N' : 'n';
    for (final d in knightDeltas) {
      final nr = r + d[0];
      final nf = f + d[1];
      if (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
        if (squares[nr * 8 + nf] == targetKnight) return true;
      }
    }

    // King
    final targetKing = byWhite ? 'K' : 'k';
    for (var dr = -1; dr <= 1; dr++) {
      for (var df = -1; df <= 1; df++) {
        if (dr == 0 && df == 0) continue;
        final nr = r + dr;
        final nf = f + df;
        if (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
          if (squares[nr * 8 + nf] == targetKing) return true;
        }
      }
    }

    // Rook / Queen rays
    const ortho = [
      [1, 0],
      [-1, 0],
      [0, 1],
      [0, -1],
    ];
    final rPiece = byWhite ? 'R' : 'r';
    final qPiece = byWhite ? 'Q' : 'q';
    for (final d in ortho) {
      var nr = r + d[0];
      var nf = f + d[1];
      while (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
        final p = squares[nr * 8 + nf];
        if (p != null) {
          if (p == rPiece || p == qPiece) return true;
          break;
        }
        nr += d[0];
        nf += d[1];
      }
    }

    // Bishop / Queen rays
    const diag = [
      [1, 1],
      [1, -1],
      [-1, 1],
      [-1, -1],
    ];
    final bPiece = byWhite ? 'B' : 'b';
    for (final d in diag) {
      var nr = r + d[0];
      var nf = f + d[1];
      while (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
        final p = squares[nr * 8 + nf];
        if (p != null) {
          if (p == bPiece || p == qPiece) return true;
          break;
        }
        nr += d[0];
        nf += d[1];
      }
    }

    return false;
  }

  bool inCheck(bool whiteKing) {
    final target = whiteKing ? 'K' : 'k';
    final idx = squares.indexOf(target);
    if (idx == -1) return false;
    return _isSquareAttacked(idx, byWhite: !whiteKing);
  }

  _WebBoard applyMove(_WebMove m) {
    final next = List<String?>.from(squares);
    final piece = next[m.from];
    if (piece == null) return this;
    final lower = piece.toLowerCase();
    final isCapture = next[m.to] != null || (lower == 'p' && m.to == epSquare);

    next[m.from] = null;
    if (lower == 'p' && m.to == epSquare) {
      final capSq = whiteToMove ? m.to - 8 : m.to + 8;
      next[capSq] = null;
    }

    // Castling rook shift
    if (lower == 'k' && (m.to - m.from).abs() == 2) {
      if (m.to == 6) {
        next[5] = next[7];
        next[7] = null;
      } else if (m.to == 2) {
        next[3] = next[0];
        next[0] = null;
      } else if (m.to == 62) {
        next[61] = next[63];
        next[63] = null;
      } else if (m.to == 58) {
        next[59] = next[56];
        next[56] = null;
      }
    }

    if (m.promo != null) {
      next[m.to] = whiteToMove ? m.promo!.toUpperCase() : m.promo!.toLowerCase();
    } else {
      next[m.to] = piece;
    }

    var nextCastle = castling;
    if (m.from == 4 || m.to == 4) {
      nextCastle = nextCastle.replaceAll('K', '').replaceAll('Q', '');
    }
    if (m.from == 60 || m.to == 60) {
      nextCastle = nextCastle.replaceAll('k', '').replaceAll('q', '');
    }
    if (m.from == 7 || m.to == 7) nextCastle = nextCastle.replaceAll('K', '');
    if (m.from == 0 || m.to == 0) nextCastle = nextCastle.replaceAll('Q', '');
    if (m.from == 63 || m.to == 63) nextCastle = nextCastle.replaceAll('k', '');
    if (m.from == 56 || m.to == 56) nextCastle = nextCastle.replaceAll('q', '');
    if (nextCastle.isEmpty) nextCastle = '-';

    int? nextEp;
    if (lower == 'p' && (m.to - m.from).abs() == 16) {
      nextEp = (m.from + m.to) ~/ 2;
    }

    return _WebBoard(
      squares: next,
      whiteToMove: !whiteToMove,
      castling: nextCastle,
      epSquare: nextEp,
      halfmove: (isCapture || lower == 'p') ? 0 : halfmove + 1,
      fullmove: whiteToMove ? fullmove : fullmove + 1,
    );
  }

  List<_WebMove> legalMoves() {
    final pseudo = <_WebMove>[];
    for (var sq = 0; sq < 64; sq++) {
      final p = squares[sq];
      if (p == null || _isWhite(p) != whiteToMove) continue;
      final r = sq ~/ 8;
      final f = sq % 8;
      final lower = p.toLowerCase();

      if (lower == 'p') {
        final dir = whiteToMove ? 1 : -1;
        final startRank = whiteToMove ? 1 : 6;
        final promoRank = whiteToMove ? 7 : 0;
        final oneStep = (r + dir) * 8 + f;
        if (r + dir >= 0 && r + dir <= 7 && squares[oneStep] == null) {
          if (r + dir == promoRank) {
            for (final pr in const ['q', 'r', 'b', 'n']) {
              pseudo.add(_WebMove(sq, oneStep, pr));
            }
          } else {
            pseudo.add(_WebMove(sq, oneStep));
            if (r == startRank) {
              final twoStep = (r + 2 * dir) * 8 + f;
              if (squares[twoStep] == null) {
                pseudo.add(_WebMove(sq, twoStep));
              }
            }
          }
        }
        for (final df in const [-1, 1]) {
          final nf = f + df;
          final nr = r + dir;
          if (nf < 0 || nf > 7 || nr < 0 || nr > 7) continue;
          final to = nr * 8 + nf;
          final target = squares[to];
          final canCap = (target != null && _isWhite(target) != whiteToMove) ||
              to == epSquare;
          if (canCap) {
            if (nr == promoRank) {
              for (final pr in const ['q', 'r', 'b', 'n']) {
                pseudo.add(_WebMove(sq, to, pr));
              }
            } else {
              pseudo.add(_WebMove(sq, to));
            }
          }
        }
      } else if (lower == 'n') {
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
          if (nr < 0 || nr > 7 || nf < 0 || nf > 7) continue;
          final to = nr * 8 + nf;
          final t = squares[to];
          if (t == null || _isWhite(t) != whiteToMove) {
            pseudo.add(_WebMove(sq, to));
          }
        }
      } else if (lower == 'k') {
        for (var dr = -1; dr <= 1; dr++) {
          for (var df = -1; df <= 1; df++) {
            if (dr == 0 && df == 0) continue;
            final nr = r + dr;
            final nf = f + df;
            if (nr < 0 || nr > 7 || nf < 0 || nf > 7) continue;
            final to = nr * 8 + nf;
            final t = squares[to];
            if (t == null || _isWhite(t) != whiteToMove) {
              pseudo.add(_WebMove(sq, to));
            }
          }
        }
        if (!inCheck(whiteToMove)) {
          if (whiteToMove && sq == 4) {
            if (castling.contains('K') &&
                squares[5] == null &&
                squares[6] == null &&
                !_isSquareAttacked(5, byWhite: false) &&
                !_isSquareAttacked(6, byWhite: false)) {
              pseudo.add(const _WebMove(4, 6));
            }
            if (castling.contains('Q') &&
                squares[3] == null &&
                squares[2] == null &&
                squares[1] == null &&
                !_isSquareAttacked(3, byWhite: false) &&
                !_isSquareAttacked(2, byWhite: false)) {
              pseudo.add(const _WebMove(4, 2));
            }
          } else if (!whiteToMove && sq == 60) {
            if (castling.contains('k') &&
                squares[61] == null &&
                squares[62] == null &&
                !_isSquareAttacked(61, byWhite: true) &&
                !_isSquareAttacked(62, byWhite: true)) {
              pseudo.add(const _WebMove(60, 62));
            }
            if (castling.contains('q') &&
                squares[59] == null &&
                squares[58] == null &&
                squares[57] == null &&
                !_isSquareAttacked(59, byWhite: true) &&
                !_isSquareAttacked(58, byWhite: true)) {
              pseudo.add(const _WebMove(60, 58));
            }
          }
        }
      } else {
        final dirs = <List<int>>[
          if (lower == 'r' || lower == 'q') ...[
            [1, 0],
            [-1, 0],
            [0, 1],
            [0, -1],
          ],
          if (lower == 'b' || lower == 'q') ...[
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
            final to = nr * 8 + nf;
            final t = squares[to];
            if (t == null) {
              pseudo.add(_WebMove(sq, to));
            } else {
              if (_isWhite(t) != whiteToMove) {
                pseudo.add(_WebMove(sq, to));
              }
              break;
            }
            nr += d[0];
            nf += d[1];
          }
        }
      }
    }

    final legal = <_WebMove>[];
    for (final m in pseudo) {
      final after = applyMove(m);
      if (!after.inCheck(whiteToMove)) {
        legal.add(m);
      }
    }
    return legal;
  }

  _WebMove? parseSan(String rawSan) {
    final san = rawSan.replaceAll(RegExp(r'[+#!?]+$'), '').trim();
    if (san.isEmpty) return null;
    final moves = legalMoves();

    if (san == 'O-O' || san == '0-0') {
      final target = whiteToMove ? 'e1g1' : 'e8g8';
      for (final m in moves) {
        if (m.uci == target) return m;
      }
      return null;
    }
    if (san == 'O-O-O' || san == '0-0-0') {
      final target = whiteToMove ? 'e1c1' : 'e8c8';
      for (final m in moves) {
        if (m.uci == target) return m;
      }
      return null;
    }

    var body = san;
    String? promo;
    final eqIdx = body.indexOf('=');
    if (eqIdx != -1 && eqIdx + 1 < body.length) {
      promo = body[eqIdx + 1].toLowerCase();
      body = body.substring(0, eqIdx);
    }

    body = body.replaceAll('x', '');
    if (body.length < 2) return null;

    final destStr = body.substring(body.length - 2);
    final dest = _parseSq(destStr);
    if (dest == null) return null;

    final prefix = body.substring(0, body.length - 2);
    var pieceChar = 'p';
    var disambig = prefix;
    if (prefix.isNotEmpty && 'NBRQK'.contains(prefix[0])) {
      pieceChar = prefix[0].toLowerCase();
      disambig = prefix.substring(1);
    }

    int? filterFile;
    int? filterRank;
    for (final ch in disambig.split('')) {
      final code = ch.codeUnitAt(0);
      if (code >= 97 && code <= 104) {
        filterFile = code - 97;
      } else if (code >= 49 && code <= 56) {
        filterRank = code - 49;
      }
    }

    for (final m in moves) {
      if (m.to != dest) continue;
      if (m.promo != promo) continue;
      final p = squares[m.from];
      if (p == null || p.toLowerCase() != pieceChar) continue;
      if (filterFile != null && (m.from % 8) != filterFile) continue;
      if (filterRank != null && (m.from ~/ 8) != filterRank) continue;
      return m;
    }
    return null;
  }

  int staticEvalWhiteCp() {
    var score = 0;
    for (var sq = 0; sq < 64; sq++) {
      final p = squares[sq];
      if (p == null) continue;
      final isW = _isWhite(p);
      final lower = p.toLowerCase();
      final base = PieceValues.ofSymbol(lower) * 100;
      final f = sq % 8;
      final r = sq ~/ 8;
      final center = ((7.0 - ((f - 3.5).abs() + (r - 3.5).abs())) * 4).round();
      var pst = 0;
      if (lower == 'p') {
        pst = (isW ? r : 7 - r) * 6 + (f >= 2 && f <= 5 ? 8 : 0);
      } else if (lower == 'n' || lower == 'b') {
        pst = center;
      } else if (lower == 'q') {
        pst = center ~/ 2;
      }
      score += isW ? (base + pst) : -(base + pst);
    }
    return score;
  }
}

List<ParsedPly> parsePgnMainlineImpl(String pgn) {
  final trimmed = pgn.trim();
  if (trimmed.isEmpty) return const <ParsedPly>[];

  // Strip PGN headers, comments `{...}`, variations `(...)`, and NAGs `$1`.
  var body = trimmed.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
  body = body.replaceAll(RegExp(r'\{[^}]*\}'), ' ');
  body = body.replaceAll(RegExp(r'\([^)]*\)'), ' ');
  body = body.replaceAll(RegExp(r'\$\d+'), ' ');

  final tokens = body.split(RegExp(r'\s+'));
  var board = _WebBoard.initial();
  final result = <ParsedPly>[];
  var ply = 1;

  for (final token in tokens) {
    if (token.isEmpty) continue;
    if (token == '1-0' || token == '0-1' || token == '1/2-1/2' || token == '*') {
      break;
    }
    // Strip move number prefixes like `1.` or `12...`
    final cleaned = token.replaceFirst(RegExp(r'^\d+\.+'), '');
    if (cleaned.isEmpty) continue;

    final move = board.parseSan(cleaned);
    if (move == null) break;

    final fenBefore = board.toFen();
    final isWhiteMove = board.whiteToMove;
    final nextBoard = board.applyMove(move);

    result.add(
      ParsedPly(
        ply: ply,
        fenBefore: fenBefore,
        fenAfter: nextBoard.toFen(),
        uciMove: move.uci,
        sanMove: cleaned,
        isWhiteMove: isWhiteMove,
      ),
    );
    board = nextBoard;
    ply++;
  }

  return result;
}

String? uciToSanImpl(String fenBefore, String uciMove) {
  if (uciMove.length < 4) return null;
  final board = _WebBoard.fromFen(fenBefore);
  for (final m in board.legalMoves()) {
    if (m.uci == uciMove) {
      final p = board.squares[m.from];
      if (p == null) return uciMove;
      final lower = p.toLowerCase();
      if (lower == 'k' && (m.to - m.from).abs() == 2) {
        return m.to > m.from ? 'O-O' : 'O-O-O';
      }
      final isCap = board.squares[m.to] != null;
      final dest = _sqName(m.to);
      if (lower == 'p') {
        final filePrefix = isCap ? '${_sqName(m.from)[0]}x' : '';
        final promoSuffix = m.promo != null ? '=${m.promo!.toUpperCase()}' : '';
        return '$filePrefix$dest$promoSuffix';
      }
      return '${lower.toUpperCase()}${isCap ? 'x' : ''}$dest';
    }
  }
  return null;
}

List<int> _webAttackersTo(
  List<String?> boardSquares,
  int sq, {
  required bool byWhite,
}) {
  final result = <int>[];
  final r = sq ~/ 8;
  final f = sq % 8;

  // Pawns
  final pawnRank = byWhite ? r - 1 : r + 1;
  if (pawnRank >= 0 && pawnRank <= 7) {
    final targetPawn = byWhite ? 'P' : 'p';
    if (f > 0 && boardSquares[pawnRank * 8 + (f - 1)] == targetPawn) {
      result.add(pawnRank * 8 + (f - 1));
    }
    if (f < 7 && boardSquares[pawnRank * 8 + (f + 1)] == targetPawn) {
      result.add(pawnRank * 8 + (f + 1));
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
  final targetKnight = byWhite ? 'N' : 'n';
  for (final d in knightDeltas) {
    final nr = r + d[0];
    final nf = f + d[1];
    if (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
      final idx = nr * 8 + nf;
      if (boardSquares[idx] == targetKnight) result.add(idx);
    }
  }

  // King
  final targetKing = byWhite ? 'K' : 'k';
  for (var dr = -1; dr <= 1; dr++) {
    for (var df = -1; df <= 1; df++) {
      if (dr == 0 && df == 0) continue;
      final nr = r + dr;
      final nf = f + df;
      if (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
        final idx = nr * 8 + nf;
        if (boardSquares[idx] == targetKing) result.add(idx);
      }
    }
  }

  // Rook / Queen rays
  const ortho = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1],
  ];
  final rPiece = byWhite ? 'R' : 'r';
  final qPiece = byWhite ? 'Q' : 'q';
  for (final d in ortho) {
    var nr = r + d[0];
    var nf = f + d[1];
    while (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
      final idx = nr * 8 + nf;
      final p = boardSquares[idx];
      if (p != null) {
        if (p == rPiece || p == qPiece) result.add(idx);
        break;
      }
      nr += d[0];
      nf += d[1];
    }
  }

  // Bishop / Queen rays
  const diag = [
    [1, 1],
    [1, -1],
    [-1, 1],
    [-1, -1],
  ];
  final bPiece = byWhite ? 'B' : 'b';
  for (final d in diag) {
    var nr = r + d[0];
    var nf = f + d[1];
    while (nr >= 0 && nr <= 7 && nf >= 0 && nf <= 7) {
      final idx = nr * 8 + nf;
      final p = boardSquares[idx];
      if (p != null) {
        if (p == bPiece || p == qPiece) result.add(idx);
        break;
      }
      nr += d[0];
      nf += d[1];
    }
  }

  return result;
}

bool _isWebPinnedAwayFromTarget(
  List<String?> boardSquares,
  int fromSq,
  int targetSq, {
  required bool isWhite,
}) {
  final kingChar = isWhite ? 'K' : 'k';
  final kingSq = boardSquares.indexOf(kingChar);
  if (kingSq == -1 || fromSq == kingSq) return false;

  final saved = boardSquares[fromSq];
  boardSquares[fromSq] = null;
  final attackersToKing = _webAttackersTo(
    boardSquares,
    kingSq,
    byWhite: !isWhite,
  );
  boardSquares[fromSq] = saved;

  for (final attSq in attackersToKing) {
    if (attSq == targetSq) continue;
    final p = boardSquares[attSq]?.toLowerCase();
    if (p == 'r' || p == 'b' || p == 'q') {
      return true;
    }
  }
  return false;
}

int _staticExchangeLossWeb(
  _WebBoard after,
  int targetSq, {
  required bool defenderIsWhite,
  required List<_WebMove> legalReplies,
}) {
  final targetPiece = after.squares[targetSq];
  if (targetPiece == null || _WebBoard._isWhite(targetPiece) != defenderIsWhite) {
    return 0;
  }

  final legalCapturers = <int>{
    for (final m in legalReplies)
      if (m.to == targetSq) m.from,
  };
  if (legalCapturers.isEmpty) return 0;

  final boardCopy = List<String?>.from(after.squares);
  final gains = <int>[];
  var sideIsWhite = !defenderIsWhite;
  var currentPieceValue = PieceValues.ofSymbol(targetPiece);

  while (true) {
    final attackers = _webAttackersTo(
      boardCopy,
      targetSq,
      byWhite: sideIsWhite,
    );
    if (attackers.isEmpty) break;

    int? leastSq;
    int leastVal = 999;
    for (final sq in attackers) {
      final p = boardCopy[sq];
      if (p == null) continue;
      final lower = p.toLowerCase();

      if (gains.isEmpty) {
        if (!legalCapturers.contains(sq)) continue;
      } else if (lower == 'k') {
        final saved = boardCopy[sq];
        boardCopy[sq] = null;
        final oppAttacks = _webAttackersTo(
          boardCopy,
          targetSq,
          byWhite: !sideIsWhite,
        ).where((s) => s != targetSq);
        boardCopy[sq] = saved;
        if (oppAttacks.isNotEmpty) continue;
      } else if (_isWebPinnedAwayFromTarget(
        boardCopy,
        sq,
        targetSq,
        isWhite: sideIsWhite,
      )) {
        continue;
      }

      final val = lower == 'k' ? 100 : PieceValues.ofSymbol(lower);
      if (val < leastVal) {
        leastVal = val;
        leastSq = sq;
      }
    }
    if (leastSq == null) break;

    gains.add(currentPieceValue);
    boardCopy[leastSq] = null;
    currentPieceValue = leastVal;
    sideIsWhite = !sideIsWhite;
  }

  if (gains.isEmpty) return 0;

  for (var i = gains.length - 1; i > 0; i--) {
    gains[i - 1] = gains[i - 1] - math.max(0, gains[i]);
  }
  return math.max(0, gains.first);
}

bool isMaterialSacrificeImpl({
  required String fenBefore,
  required String uciMove,
}) {
  try {
    final board = _WebBoard.fromFen(fenBefore);
    _WebMove? targetMove;
    for (final m in board.legalMoves()) {
      if (m.uci == uciMove) {
        targetMove = m;
        break;
      }
    }
    if (targetMove == null) return false;
    final moving = board.squares[targetMove.from];
    if (moving == null) return false;

    final moverIsWhite = board.whiteToMove;
    var immediateGain = 0;
    final captured = board.squares[targetMove.to];
    if (captured != null && _WebBoard._isWhite(captured) != moverIsWhite) {
      immediateGain += PieceValues.ofSymbol(captured);
    } else if (moving.toLowerCase() == 'p' && targetMove.to == board.epSquare) {
      immediateGain += PieceValues.pawn;
    }

    final after = board.applyMove(targetMove);
    final legalReplies = after.legalMoves();
    if (legalReplies.isEmpty && after.inCheck(after.whiteToMove)) {
      return false;
    }

    final movedPiece = after.squares[targetMove.to];
    if (movedPiece != null &&
        _WebBoard._isWhite(movedPiece) == moverIsWhite &&
        movedPiece.toLowerCase() != 'k') {
      final seeLoss = _staticExchangeLossWeb(
        after,
        targetMove.to,
        defenderIsWhite: moverIsWhite,
        legalReplies: legalReplies,
      );
      if (seeLoss - immediateGain >= 2) {
        return true;
      }
    }

    for (var sq = 0; sq < 64; sq++) {
      if (sq == targetMove.to) continue;
      final piece = after.squares[sq];
      if (piece == null || _WebBoard._isWhite(piece) != moverIsWhite) continue;
      if (PieceValues.ofSymbol(piece) < PieceValues.knight) continue;

      final seeLossAfter = _staticExchangeLossWeb(
        after,
        sq,
        defenderIsWhite: moverIsWhite,
        legalReplies: legalReplies,
      );
      if (seeLossAfter - immediateGain >= PieceValues.knight) {
        return true;
      }
    }

    return false;
  } catch (_) {
    return false;
  }
}

EngineEval evaluatePositionSyncImpl(String fen) {
  final board = _WebBoard.fromFen(fen);
  final moves = board.legalMoves();
  if (moves.isEmpty) {
    if (board.inCheck(board.whiteToMove)) {
      return EngineEval(
        bestMoveUci: '',
        primary: EngineLine(rank: 1, mateWhite: board.whiteToMove ? -1 : 1),
      );
    }
    return const EngineEval(
      bestMoveUci: '',
      primary: EngineLine(rank: 1, cpWhite: 0),
    );
  }

  final isWhite = board.whiteToMove;
  final scored = <({String uci, int cpWhite, int sortScore})>[];
  for (final m in moves) {
    final after = board.applyMove(m);
    final cp = after.staticEvalWhiteCp();
    scored.add((uci: m.uci, cpWhite: cp, sortScore: isWhite ? cp : -cp));
  }
  scored.sort((a, b) => b.sortScore.compareTo(a.sortScore));

  final best = scored.first;
  final second = scored.length >= 2 ? scored[1] : null;
  return EngineEval(
    bestMoveUci: best.uci,
    primary: EngineLine(rank: 1, cpWhite: best.cpWhite, pvUci: [best.uci]),
    secondary: second == null
        ? null
        : EngineLine(rank: 2, cpWhite: second.cpWhite, pvUci: [second.uci]),
  );
}

String? applyUciMoveImpl(String fen, String uciMove) {
  final normalized = uciMove.trim().toLowerCase();
  if (normalized.length < 4) return null;
  try {
    final board = _WebBoard.fromFen(fen);
    for (final m in board.legalMoves()) {
      if (m.uci == normalized ||
          (normalized.length == 4 &&
              m.uci.startsWith(normalized) &&
              m.promo == 'q')) {
        return board.applyMove(m).toFen();
      }
    }
    return null;
  } catch (_) {
    return null;
  }
}

Map<String, Set<String>> legalMovesBySquareImpl(String fen) {
  try {
    final board = _WebBoard.fromFen(fen);
    final map = <String, Set<String>>{};
    for (final m in board.legalMoves()) {
      final from = _sqName(m.from);
      final to = _sqName(m.to);
      map.putIfAbsent(from, () => <String>{}).add(to);
    }
    return map;
  } catch (_) {
    return const <String, Set<String>>{};
  }
}
