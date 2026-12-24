import '../models/engine_eval.dart';
import 'chess_rules_native.dart'
    if (dart.library.html) 'chess_rules_web.dart';

/// A single mainline ply parsed from a PGN string.
class ParsedPly {
  const ParsedPly({
    required this.ply,
    required this.fenBefore,
    required this.fenAfter,
    required this.uciMove,
    required this.sanMove,
    required this.isWhiteMove,
  });

  final int ply;
  final String fenBefore;
  final String fenAfter;
  final String uciMove;
  final String sanMove;
  final bool isWhiteMove;
}

/// Platform-dispatched chess rules operations (`dartchess` on native,
/// pure-Dart 8x8 engine on Flutter Web because `dartchess` 0.6.1 uses 64-bit
/// bitboard literals unsupported by `dart2js`).
List<ParsedPly> parsePgnMainlineRules(String pgn) => parsePgnMainlineImpl(pgn);

String? uciToSanRules(String fenBefore, String uciMove) =>
    uciToSanImpl(fenBefore, uciMove);

bool isMaterialSacrificeRules({
  required String fenBefore,
  required String uciMove,
}) =>
    isMaterialSacrificeImpl(fenBefore: fenBefore, uciMove: uciMove);

EngineEval evaluatePositionSyncRules(String fen) =>
    evaluatePositionSyncImpl(fen);

/// Applies [uciMove] to [fen] if legal, returning the resulting FEN or `null`.
String? applyUciMoveRules(String fen, String uciMove) =>
    applyUciMoveImpl(fen, uciMove);

/// Returns legal destination squares grouped by origin square for [fen].
Map<String, Set<String>> legalMovesBySquareRules(String fen) =>
    legalMovesBySquareImpl(fen);
