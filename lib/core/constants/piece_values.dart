/// Standard static piece values in pawn units.
abstract final class PieceValues {
  static const int pawn = 1;
  static const int knight = 3;
  static const int bishop = 3;
  static const int rook = 5;
  static const int queen = 9;
  static const int king = 0;

  /// Map of piece name / single-letter FEN symbol to static material value.
  static const Map<String, int> bySymbol = {
    'p': pawn,
    'n': knight,
    'b': bishop,
    'r': rook,
    'q': queen,
    'k': king,
    'pawn': pawn,
    'knight': knight,
    'bishop': bishop,
    'rook': rook,
    'queen': queen,
    'king': king,
  };

  /// Returns the static material value for a piece symbol (`p`, `n`, `b`, `r`,
  /// `q`, `k`) or role name (case-insensitive).
  static int ofSymbol(String symbol) =>
      bySymbol[symbol.trim().toLowerCase()] ?? 0;
}
