/// Sanitizes chess coach commentary into crisp, natural English suitable for
/// offline Piper TTS synthesis.
class SpeechSanitizer {
  const SpeechSanitizer._();

  // Chess classification & UI symbols that should not be read aloud.
  static final RegExp _symbolPattern = RegExp(
    r'(\?\?|\?!|!\?|!!|[✕✖✗★☆✓✔▼▲►◄→←↔•·—–])',
  );

  // Move number prefixes like "12." or "12..."
  static final RegExp _moveNumberPattern = RegExp(r'\b\d+\.{1,3}\s*');

  // Standalone castling notation.
  static final RegExp _longCastlePattern = RegExp(r'\bO-O-O\b');
  static final RegExp _shortCastlePattern = RegExp(r'\bO-O\b');

  // Standalone SAN piece moves (e.g. Nf3, Qxd5+, Rae1#, Bb5) that might appear
  // in fallback explanations.
  static final RegExp _sanMovePattern = RegExp(
    r'\b([KQRBN])([a-h]?[1-8]?)(x?)([a-h][1-8])(?:=([QRBN]))?([+#]?)(?=$|[\s,.;:!?)\]])',
  );

  // Standalone pawn captures like "exd5" or "dxe4+".
  static final RegExp _pawnCapturePattern = RegExp(
    r'\b([a-h])x([a-h][1-8])(?:=([QRBN]))?([+#]?)(?=$|[\s,.;:!?)\]])',
  );

  // Parenthetical ECO codes like "(B00)" or "(C50)".
  static final RegExp _ecoCodeParenPattern = RegExp(r'\s*\([A-E]\d{2}\)');

  // Empty or whitespace-only parentheses left after stripping symbols.
  static final RegExp _emptyParensPattern = RegExp(r'\(\s*\)');

  // Repeated punctuation or whitespace.
  static final RegExp _multiSpacePattern = RegExp(r'\s+');
  static final RegExp _spaceBeforePunctPattern = RegExp(r'\s+([,.;:!?])');
  static final RegExp _sentenceBoundaryPattern = RegExp(r'(?<=[.!?])\s+');
  static const int _minSentenceChunkLength = 12;

  static const Map<String, String> _pieceNames = <String, String>{
    'K': 'king',
    'Q': 'queen',
    'R': 'rook',
    'B': 'bishop',
    'N': 'knight',
  };

  /// Cleans [text] for natural TTS delivery.
  ///
  /// Returns an empty string if no speakable content remains.
  static String sanitizeForSpeech(String text) {
    if (text.trim().isEmpty) return '';

    var result = text;

    // 1. Expand castling before stripping punctuation/symbols.
    result = result.replaceAll(_longCastlePattern, 'castles queenside');
    result = result.replaceAll(_shortCastlePattern, 'castles kingside');

    // 2. Strip move number prefixes ("14... " or "14. ").
    result = result.replaceAll(_moveNumberPattern, '');

    // 3. Expand standalone SAN piece moves gently if present.
    result = result.replaceAllMapped(_sanMovePattern, (match) {
      final piece = _pieceNames[match.group(1)!] ?? match.group(1)!;
      final isCapture = match.group(3) == 'x';
      final dest = match.group(4)!;
      final promo = match.group(5);
      final check = match.group(6);

      final buf = StringBuffer(piece);
      if (isCapture) {
        buf.write(' takes on $dest');
      } else {
        buf.write(' to $dest');
      }
      if (promo != null && _pieceNames.containsKey(promo)) {
        buf.write(' promoting to ${_pieceNames[promo]}');
      }
      if (check == '#') {
        buf.write(', checkmate');
      } else if (check == '+') {
        buf.write(', check');
      }
      return buf.toString();
    });

    // 4. Expand standalone pawn captures like "exd5".
    result = result.replaceAllMapped(_pawnCapturePattern, (match) {
      final dest = match.group(2)!;
      final promo = match.group(3);
      final check = match.group(4);
      final buf = StringBuffer('pawn takes on $dest');
      if (promo != null && _pieceNames.containsKey(promo)) {
        buf.write(' promoting to ${_pieceNames[promo]}');
      }
      if (check == '#') {
        buf.write(', checkmate');
      } else if (check == '+') {
        buf.write(', check');
      }
      return buf.toString();
    });

    // 5. Strip chess classification & UI symbols and parenthetical ECO codes.
    result = result.replaceAll(_ecoCodeParenPattern, '');
    result = result.replaceAll(_symbolPattern, ' ');

    // 6. Remove empty parentheses and normalize parenthetical spacing.
    result = result.replaceAll(_emptyParensPattern, ' ');
    result = result.replaceAll('(', ', ');
    result = result.replaceAll(')', ', ');

    // 7. Collapse whitespace and fix spacing before punctuation.
    result = result.replaceAll(_multiSpacePattern, ' ').trim();
    result = result.replaceAll(_spaceBeforePunctPattern, r'$1');
    result = result.replaceAll(RegExp(r',\s*,+'), ',');
    result = result.replaceAll(RegExp(r',\s*([.!?])'), r'$1');
    result = result.replaceAll(RegExp(r'^[,;:\s]+'), '');
    result = result.replaceAll(RegExp(r'[,;:\s]+$'), '');

    // 8. If nothing alphanumeric remains, treat as non-speakable.
    if (!RegExp(r'[A-Za-z0-9]').hasMatch(result)) {
      return '';
    }

    return result;
  }

  /// Splits [sanitizedText] into natural sentence chunks for pipelined TTS
  /// streaming.
  ///
  /// Preserves sentence-ending punctuation, trims whitespace, and merges tiny
  /// fragments (< 12 characters) with an adjacent sentence so playback never
  /// produces choppy micro-clips. Single-sentence input returns a 1-element
  /// list; blank input returns an empty list.
  static List<String> splitIntoSentences(String sanitizedText) {
    final trimmed = sanitizedText.trim();
    if (trimmed.isEmpty) return const <String>[];

    final rawParts = trimmed
        .split(_sentenceBoundaryPattern)
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();

    if (rawParts.length <= 1) {
      return rawParts;
    }

    final merged = <String>[];
    String? pendingShortPrefix;

    for (final part in rawParts) {
      final combined =
          pendingShortPrefix == null ? part : '$pendingShortPrefix $part';
      if (combined.length < _minSentenceChunkLength) {
        pendingShortPrefix = combined;
      } else {
        merged.add(combined);
        pendingShortPrefix = null;
      }
    }

    if (pendingShortPrefix != null) {
      if (merged.isNotEmpty) {
        merged[merged.length - 1] = '${merged.last} $pendingShortPrefix';
      } else {
        merged.add(pendingShortPrefix);
      }
    }

    return merged;
  }
}
