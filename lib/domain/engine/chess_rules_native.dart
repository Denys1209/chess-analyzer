import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../core/constants/piece_values.dart';
import '../../core/utils/win_probability.dart';
import '../models/engine_eval.dart';
import 'chess_rules.dart';

/// Converts a `dartchess` [Move] into standard UCI (converting Chess960
/// king-onto-rook castling notation into `e1g1` / `e1c1` / `e8g8` / `e8c8`).
String normalizeMoveToStandardUci(Position position, Move move) {
  if (move is NormalMove) {
    final movingPiece = position.board.pieceAt(move.from);
    final targetPiece = position.board.pieceAt(move.to);
    if (movingPiece != null &&
        movingPiece.role == Role.king &&
        targetPiece != null &&
        targetPiece.role == Role.rook &&
        targetPiece.color == movingPiece.color) {
      if (move.from == Squares.e1 && move.to == Squares.h1) return 'e1g1';
      if (move.from == Squares.e1 && move.to == Squares.a1) return 'e1c1';
      if (move.from == Squares.e8 && move.to == Squares.h8) return 'e8g8';
      if (move.from == Squares.e8 && move.to == Squares.a8) return 'e8c8';
    }
  }
  return move.uci;
}

List<ParsedPly> parsePgnMainlineImpl(String pgn) {
  final trimmed = pgn.trim();
  if (trimmed.isEmpty) return const <ParsedPly>[];

  final parsed = PgnGame.parsePgn(trimmed);
  Position pos = PgnGame.startingPosition(parsed.headers);
  final result = <ParsedPly>[];
  var plyIndex = 1;

  for (final node in parsed.moves.mainline()) {
    final move = pos.parseSan(node.san);
    if (move == null) break;

    final fenBefore = pos.fen;
    final isWhiteMove = pos.turn == Side.white;
    final uci = normalizeMoveToStandardUci(pos, move);
    final (nextPos, canonicalSan) = pos.makeSan(move);

    result.add(
      ParsedPly(
        ply: plyIndex,
        fenBefore: fenBefore,
        fenAfter: nextPos.fen,
        uciMove: uci,
        sanMove: canonicalSan,
        isWhiteMove: isWhiteMove,
      ),
    );

    pos = nextPos;
    plyIndex++;
  }

  return result;
}

String? uciToSanImpl(String fenBefore, String uciMove) {
  try {
    final pos = Chess.fromSetup(Setup.parseFen(fenBefore));
    final direct = Move.fromUci(uciMove);
    if (direct != null && pos.isLegal(direct)) {
      return pos.makeSan(direct).$2;
    }
    for (final entry in pos.legalMoves.entries) {
      final from = entry.key;
      for (final to in entry.value.squares) {
        final candidate = NormalMove(from: from, to: to);
        if (normalizeMoveToStandardUci(pos, candidate) == uciMove) {
          return pos.makeSan(candidate).$2;
        }
      }
    }
    return null;
  } catch (_) {
    return null;
  }
}

bool isMaterialSacrificeImpl({
  required String fenBefore,
  required String uciMove,
}) {
  try {
    final setup = Setup.parseFen(fenBefore);
    final posBefore = Chess.fromSetup(setup);
    final move = _parseLegalUciMove(posBefore, uciMove);
    if (move == null) return false;

    final mover = posBefore.turn;
    final opponent = mover.opposite;

    var immediateGain = 0;
    final capturedPiece = posBefore.board.pieceAt(move.to);
    if (capturedPiece != null && capturedPiece.color == opponent) {
      immediateGain += PieceValues.ofSymbol(capturedPiece.role.char);
    } else if (posBefore.board.pieceAt(move.from)?.role == Role.pawn &&
        move.to == posBefore.epSquare) {
      immediateGain += PieceValues.pawn;
    }

    final posAfter = posBefore.playUnchecked(move);
    if (posAfter.isCheckmate) return false;

    final movedPiece = posAfter.board.pieceAt(move.to);
    if (movedPiece != null &&
        movedPiece.color == mover &&
        movedPiece.role != Role.king) {
      final seeLoss = _staticExchangeLoss(posAfter, move.to, mover);
      if (seeLoss - immediateGain >= 2) {
        return true;
      }
    }

    for (final entry in posAfter.board.pieces) {
      final sq = entry.$1;
      final piece = entry.$2;
      if (piece.color != mover || sq == move.to) continue;
      if (PieceValues.ofSymbol(piece.role.char) < PieceValues.knight) continue;

      final seeLossAfter = _staticExchangeLoss(posAfter, sq, mover);
      if (seeLossAfter - immediateGain >= PieceValues.knight) {
        if (_hasLegalCaptureOn(posAfter, sq)) {
          return true;
        }
      }
    }

    return false;
  } catch (_) {
    return false;
  }
}

EngineEval evaluatePositionSyncImpl(String fen) {
  final setup = Setup.parseFen(fen);
  final position = Chess.fromSetup(setup);
  final isWhite = position.turn == Side.white;

  final legalMoves = _collectLegalMoves(position);
  if (legalMoves.isEmpty) {
    if (position.isCheckmate) {
      final mateWhite = isWhite ? -1 : 1;
      return EngineEval(
        bestMoveUci: '',
        primary: EngineLine(rank: 1, mateWhite: mateWhite),
      );
    }
    return const EngineEval(
      bestMoveUci: '',
      primary: EngineLine(rank: 1, cpWhite: 0),
    );
  }

  final scored = <_ScoredCandidate>[];
  for (final move in legalMoves) {
    final after = position.playUnchecked(move);
    final uci = normalizeMoveToStandardUci(position, move);
    final eval = _evaluateAfterMove(after, moverIsWhite: isWhite);
    scored.add(
      _ScoredCandidate(
        uci: uci,
        replyUci: eval.bestReplyUci,
        cpWhite: eval.cpWhite,
        mateWhite: eval.mateWhite,
        sortScoreForMover: _moverSortScore(
          cpWhite: eval.cpWhite,
          mateWhite: eval.mateWhite,
          isWhite: isWhite,
        ),
      ),
    );
  }

  scored.sort((a, b) => b.sortScoreForMover.compareTo(a.sortScoreForMover));

  final best = scored.first;
  final primaryPv = best.replyUci != null && best.replyUci!.isNotEmpty
      ? <String>[best.uci, best.replyUci!]
      : <String>[best.uci];
  final primary = EngineLine(
    rank: 1,
    cpWhite: best.cpWhite,
    mateWhite: best.mateWhite,
    pvUci: primaryPv,
  );

  EngineLine? secondary;
  if (scored.length >= 2) {
    final second = scored[1];
    final secondaryPv = second.replyUci != null && second.replyUci!.isNotEmpty
        ? <String>[second.uci, second.replyUci!]
        : <String>[second.uci];
    secondary = EngineLine(
      rank: 2,
      cpWhite: second.cpWhite,
      mateWhite: second.mateWhite,
      pvUci: secondaryPv,
    );
  }

  return EngineEval(
    bestMoveUci: best.uci,
    primary: primary,
    secondary: secondary,
  );
}

String? applyUciMoveImpl(String fen, String uciMove) {
  try {
    final pos = Chess.fromSetup(Setup.parseFen(fen));
    final move = _parseLegalUciMove(pos, uciMove);
    if (move == null) return null;
    return pos.playUnchecked(move).fen;
  } catch (_) {
    return null;
  }
}

Map<String, Set<String>> legalMovesBySquareImpl(String fen) {
  try {
    final pos = Chess.fromSetup(Setup.parseFen(fen));
    final map = <String, Set<String>>{};
    for (final entry in pos.legalMoves.entries) {
      String? fromName;
      final dests = <String>{};
      for (final to in entry.value.squares) {
        final candidate = NormalMove(from: entry.key, to: to);
        final uci = normalizeMoveToStandardUci(pos, candidate);
        fromName ??= uci.substring(0, 2);
        dests.add(uci.substring(2, 4));
      }
      if (fromName != null && dests.isNotEmpty) {
        map[fromName] = dests;
      }
    }
    return map;
  } catch (_) {
    return const <String, Set<String>>{};
  }
}

NormalMove? _parseLegalUciMove(Position pos, String uciMove) {
  final parsed = Move.fromUci(uciMove);
  if (parsed is NormalMove && pos.isLegal(parsed)) {
    return parsed;
  }
  for (final entry in pos.legalMoves.entries) {
    final from = entry.key;
    for (final to in entry.value.squares) {
      final candidate = NormalMove(from: from, to: to);
      if (normalizeMoveToStandardUci(pos, candidate) == uciMove) {
        return candidate;
      }
    }
  }
  return null;
}

bool _hasLegalCaptureOn(Position posAfter, Square targetSq) {
  for (final entry in posAfter.legalMoves.entries) {
    if (entry.value.has(targetSq)) {
      return true;
    }
  }
  return false;
}

bool _isPinnedAwayFromTarget(
  Board board,
  SquareSet occupied,
  Square fromSq,
  Square targetSq,
  Side side,
) {
  final kingSq = board.kingOf(side);
  if (kingSq == null || fromSq == kingSq) return false;
  final nextOccupied = occupied.withoutSquare(fromSq);
  final attackersToKing = board
      .attacksTo(kingSq, side.opposite, occupied: nextOccupied)
      .intersect(nextOccupied)
      .withoutSquare(targetSq);
  for (final attSq in attackersToKing.squares) {
    final attPiece = board.pieceAt(attSq);
    if (attPiece != null &&
        (attPiece.role == Role.rook ||
            attPiece.role == Role.bishop ||
            attPiece.role == Role.queen)) {
      return true;
    }
  }
  return false;
}

int _staticExchangeLoss(
  Position posAfter,
  Square targetSq,
  Side defender,
) {
  final targetPiece = posAfter.board.pieceAt(targetSq);
  if (targetPiece == null || targetPiece.color != defender) return 0;
  if (!_hasLegalCaptureOn(posAfter, targetSq)) return 0;

  final attacker = defender.opposite;
  final gains = <int>[];
  var occupied = posAfter.board.occupied;
  var sideToCapture = attacker;
  var currentPieceValue = PieceValues.ofSymbol(targetPiece.role.char);

  while (true) {
    final attackers = posAfter.board
        .attacksTo(
          targetSq,
          sideToCapture,
          occupied: occupied,
        )
        .intersect(occupied);
    if (attackers.isEmpty) break;

    Square? leastSq;
    int leastVal = 999;
    for (final sq in attackers.squares) {
      final p = posAfter.board.pieceAt(sq);
      if (p == null) continue;

      if (gains.isEmpty) {
        // First capture must be fully legal (respects pins, checks, king safety).
        final legalDests = posAfter.legalMoves[sq];
        if (legalDests == null || !legalDests.has(targetSq)) continue;
      } else if (p.role == Role.king) {
        final afterKingOcc = occupied.withoutSquare(sq);
        final oppAttacks = posAfter.board
            .attacksTo(
              targetSq,
              sideToCapture.opposite,
              occupied: afterKingOcc,
            )
            .intersect(afterKingOcc)
            .withoutSquare(targetSq);
        if (oppAttacks.isNotEmpty) continue;
      } else if (_isPinnedAwayFromTarget(
        posAfter.board,
        occupied,
        sq,
        targetSq,
        sideToCapture,
      )) {
        continue;
      }

      final val =
          p.role == Role.king ? 100 : PieceValues.ofSymbol(p.role.char);
      if (val < leastVal) {
        leastVal = val;
        leastSq = sq;
      }
    }
    if (leastSq == null) break;

    gains.add(currentPieceValue);
    occupied = occupied.withoutSquare(leastSq);
    currentPieceValue = leastVal;
    sideToCapture = sideToCapture.opposite;
  }

  if (gains.isEmpty) return 0;

  for (var i = gains.length - 1; i > 0; i--) {
    gains[i - 1] = gains[i - 1] - math.max(0, gains[i]);
  }
  return math.max(0, gains.first);
}

List<NormalMove> _collectLegalMoves(Position position) {
  final result = <NormalMove>[];
  for (final entry in position.legalMoves.entries) {
    final from = entry.key;
    final piece = position.board.pieceAt(from);
    final isPawn = piece?.role == Role.pawn;
    for (final to in entry.value.squares) {
      if (isPawn && SquareSet.backranks.has(to)) {
        result.add(NormalMove(from: from, to: to, promotion: Role.queen));
        result.add(NormalMove(from: from, to: to, promotion: Role.knight));
      } else {
        result.add(NormalMove(from: from, to: to));
      }
    }
  }
  return result;
}

({int? cpWhite, int? mateWhite, String? bestReplyUci}) _evaluateAfterMove(
  Position after, {
  required bool moverIsWhite,
}) {
  if (after.isCheckmate) {
    return (
      cpWhite: null,
      mateWhite: moverIsWhite ? 1 : -1,
      bestReplyUci: null,
    );
  }
  if (after.isStalemate || after.isInsufficientMaterial) {
    return (cpWhite: 0, mateWhite: null, bestReplyUci: null);
  }

  final replies = _collectLegalMoves(after);
  if (replies.isEmpty) {
    return (cpWhite: 0, mateWhite: null, bestReplyUci: null);
  }

  final oppIsWhite = after.turn == Side.white;
  int bestWhiteCp = oppIsWhite ? -999999 : 999999;
  int? bestMateWhite;
  String? bestReplyUci;

  for (final reply in replies) {
    final afterReply = after.playUnchecked(reply);
    if (afterReply.isCheckmate) {
      final mate = oppIsWhite ? 1 : -1;
      return (
        cpWhite: null,
        mateWhite: mate,
        bestReplyUci: normalizeMoveToStandardUci(after, reply),
      );
    }

    final score = _staticEvalWhiteCp(afterReply);
    final isBetter = oppIsWhite ? score > bestWhiteCp : score < bestWhiteCp;
    if (isBetter) {
      bestWhiteCp = score;
      bestMateWhite = null;
      bestReplyUci = normalizeMoveToStandardUci(after, reply);
    }
  }

  return (
    cpWhite: bestWhiteCp,
    mateWhite: bestMateWhite,
    bestReplyUci: bestReplyUci,
  );
}

int _staticEvalWhiteCp(Position pos) {
  if (pos.isCheckmate) {
    return pos.turn == Side.white ? -mateCpClamp : mateCpClamp;
  }
  if (pos.isStalemate || pos.isInsufficientMaterial) {
    return 0;
  }

  var score = 0;
  for (final entry in pos.board.pieces) {
    final sq = entry.$1;
    final piece = entry.$2;
    final base = PieceValues.ofSymbol(piece.role.char) * 100;
    final pst = _positionalBonus(sq, piece);
    final total = base + pst;
    score += piece.color == Side.white ? total : -total;
  }
  return score;
}

int _positionalBonus(Square sq, Piece piece) {
  final file = squareFile(sq);
  final rank = squareRank(sq);
  final centerDist = (file - 3.5).abs() + (rank - 3.5).abs();
  final centerBonus = ((7.0 - centerDist) * 4).round();

  switch (piece.role) {
    case Role.pawn:
      final advance = piece.color == Side.white ? rank : (7 - rank);
      return advance * 6 + (file >= 2 && file <= 5 ? 8 : 0);
    case Role.knight:
    case Role.bishop:
      return centerBonus;
    case Role.rook:
      return (file == 3 || file == 4) ? 10 : 0;
    case Role.queen:
      return centerBonus ~/ 2;
    case Role.king:
      final backRank = piece.color == Side.white ? 0 : 7;
      return rank == backRank && (file <= 2 || file >= 6) ? 18 : 0;
  }
}

int _moverSortScore({
  required int? cpWhite,
  required int? mateWhite,
  required bool isWhite,
}) {
  if (mateWhite != null) {
    final signed = isWhite ? mateWhite : -mateWhite;
    return signed > 0 ? 100000 - signed.abs() : -100000 + signed.abs();
  }
  final cp = cpWhite ?? 0;
  return isWhite ? cp : -cp;
}

class _ScoredCandidate {
  const _ScoredCandidate({
    required this.uci,
    required this.replyUci,
    required this.cpWhite,
    required this.mateWhite,
    required this.sortScoreForMover,
  });

  final String uci;
  final String? replyUci;
  final int? cpWhite;
  final int? mateWhite;
  final int sortScoreForMover;
}
