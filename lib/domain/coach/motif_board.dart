import 'motif_board_native.dart'
    if (dart.library.html) 'motif_board_web.dart';

/// Immutable representation of a piece on a chess board.
class MotifPiece {
  const MotifPiece({
    required this.role,
    required this.isWhite,
  });

  /// Lowercase piece role letter: `'p'`, `'n'`, `'b'`, `'r'`, `'q'`, `'k'`.
  final String role;

  /// `true` for White pieces, `false` for Black pieces.
  final bool isWhite;

  /// Uppercase letter (`P`, `N`, `B`, `R`, `Q`, `K`).
  String get upperRole => role.toUpperCase();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MotifPiece && other.role == role && other.isWhite == isWhite;

  @override
  int get hashCode => Object.hash(role, isWhite);
}

/// Result of applying a single legal UCI move to a [MotifBoard].
class AppliedMotifMove {
  const AppliedMotifMove({
    required this.uci,
    required this.fromSq,
    required this.toSq,
    required this.movedPiece,
    required this.nextBoard,
    this.capturedPiece,
    this.promotionRole,
    this.isCastling = false,
  });

  final String uci;
  final int fromSq; // 0..63 (a1=0, h8=63)
  final int toSq;
  final MotifPiece movedPiece;
  final MotifBoard nextBoard;
  final MotifPiece? capturedPiece;
  final String? promotionRole;
  final bool isCastling;
}

/// Platform-dispatched board/attack query interface used by `MotifDetector`.
///
/// Backed by `dartchess` bitboards on native platforms and a pure-Dart 8x8
/// engine on Flutter Web so both targets behave identically.
abstract class MotifBoard {
  /// Parses a FEN string into a [MotifBoard], or returns `null` if invalid.
  static MotifBoard? fromFen(String fen) => motifBoardFromFenImpl(fen);

  /// Converts a 0..63 square index (`a1=0`, `h8=63`) into algebraic name.
  static String squareName(int sq) {
    final file = String.fromCharCode('a'.codeUnitAt(0) + (sq % 8));
    final rank = (sq ~/ 8) + 1;
    return '$file$rank';
  }

  /// Whether it is White's turn to move.
  bool get isWhiteTurn;

  /// Whether the side to move is in checkmate.
  bool get isCheckmate;

  /// Whether the given side's king is currently in check.
  bool isInCheck({required bool isWhite});

  /// Returns the piece at square `0..63`, or `null` if empty.
  MotifPiece? pieceAt(int sq);

  /// Returns all pieces currently on the board as `(sq, piece)` pairs.
  List<(int, MotifPiece)> get pieces;

  /// Returns the square of the given side's king, if present.
  int? kingSquare({required bool isWhite});

  /// Applies a standard UCI move (e.g. `e2e4`, `e1g1`, `e7e8q`), returning
  /// `null` if the move is illegal or malformed.
  AppliedMotifMove? applyUci(String uci);

  /// Returns all squares containing a piece of [byWhite] that attacks [targetSq].
  List<int> attackersOf(int targetSq, {required bool byWhite});

  /// Returns all squares currently attacked by the piece on [fromSq].
  List<int> attackedSquaresBy(int fromSq);

  /// Returns the static exchange evaluation (SEE) loss in pawn units for
  /// [defenderIsWhite] if the opponent initiates captures on [targetSq].
  int staticExchangeLoss(int targetSq, {required bool defenderIsWhite});

  /// Returns all legal destination squares for the piece on [fromSq].
  List<int> legalDestinationsFrom(int fromSq);

  /// Returns a board snapshot with the piece at [fromSq] moved to [toSq] for
  /// read-only attack/SEE simulation (e.g. X-ray checks when evaluating escape
  /// squares). Returns `null` if [fromSq] is empty.
  MotifBoard? movePieceForQuery(int fromSq, int toSq);

  /// Returns total material balance from White's perspective in pawn units.
  int materialBalanceWhite();

  /// Returns `true` if the pawn at [sq] is a passed pawn for [isWhite].
  bool isPassedPawn(int sq, {required bool isWhite});
}
