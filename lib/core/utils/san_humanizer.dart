/// Converts chess piece symbols, SAN notation, and mate distances into
/// natural plain-English phrases for coach explanations.
abstract final class SanHumanizer {
  static const Map<String, String> _pieceNames = {
    'k': 'king',
    'q': 'queen',
    'r': 'rook',
    'b': 'bishop',
    'n': 'knight',
    'p': 'pawn',
    'king': 'king',
    'queen': 'queen',
    'rook': 'rook',
    'bishop': 'bishop',
    'knight': 'knight',
    'pawn': 'pawn',
  };

  /// Maps a piece letter (`K`, `Q`, `R`, `B`, `N`, `P`) or role name
  /// (case-insensitive) to its plain-English piece name.
  static String pieceName(String roleOrLetter) {
    final normalized = roleOrLetter.trim().toLowerCase();
    if (normalized.isEmpty) return 'piece';
    return _pieceNames[normalized] ?? normalized;
  }

  /// Converts a Standard Algebraic Notation string (e.g. `Nf3`, `Bxf7+`,
  /// `O-O`, `e8=Q#`) into a readable English phrase.
  static String humanizeSan(String san) {
    var raw = san.trim();
    if (raw.isEmpty) return '';

    // Strip trailing NAG / annotation symbols like ! or ?
    raw = raw.replaceAll(RegExp(r'[!?]+$'), '');

    var suffix = '';
    if (raw.endsWith('#')) {
      suffix = ' with checkmate';
      raw = raw.substring(0, raw.length - 1);
    } else if (raw.endsWith('+')) {
      suffix = ' with check';
      raw = raw.substring(0, raw.length - 1);
    }

    if (raw == 'O-O' || raw == '0-0') {
      return 'castles kingside$suffix';
    }
    if (raw == 'O-O-O' || raw == '0-0-0') {
      return 'castles queenside$suffix';
    }

    // Parse optional pawn promotion (e.g. `e8=Q`, `exd8=N`).
    String? promoPiece;
    final eqIdx = raw.indexOf('=');
    if (eqIdx != -1 && eqIdx + 1 < raw.length) {
      promoPiece = pieceName(raw[eqIdx + 1]);
      raw = raw.substring(0, eqIdx);
    }

    final isCapture = raw.contains('x');
    final body = raw.replaceAll('x', '');
    if (body.length < 2) {
      return '$san$suffix'.trim();
    }

    final dest = body.substring(body.length - 2);
    final prefix = body.substring(0, body.length - 2);

    String piece = 'pawn';
    if (prefix.isNotEmpty && 'KQRBN'.contains(prefix[0])) {
      piece = pieceName(prefix[0]);
    }

    if (promoPiece != null) {
      if (isCapture) {
        return '$piece takes on $dest and promotes to $promoPiece$suffix';
      }
      return '$piece promotes to $promoPiece on $dest$suffix';
    }

    if (isCapture) {
      return '$piece takes on $dest$suffix';
    }

    return '$piece to $dest$suffix';
  }

  /// Converts a forced mate distance (e.g. `2` or `-2`) into `"checkmate in 2"`.
  static String humanizeMate(int mateIn) {
    final moves = mateIn.abs();
    if (moves <= 1) {
      return 'checkmate in 1';
    }
    return 'checkmate in $moves';
  }
}
