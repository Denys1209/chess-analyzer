/// Deterministic classification assigned to each analyzed ply.
enum MoveClassification {
  book(dbValue: 'book', symbol: '📖', label: 'Book'),
  great(dbValue: 'great', symbol: '!', label: 'Great'),
  best(dbValue: 'best', symbol: '★', label: 'Best'),
  excellent(dbValue: 'excellent', symbol: '✓', label: 'Excellent'),
  good(dbValue: 'good', symbol: '○', label: 'Good'),
  inaccuracy(dbValue: 'inaccuracy', symbol: '?!', label: 'Inaccuracy'),
  mistake(dbValue: 'mistake', symbol: '?', label: 'Mistake'),
  blunder(dbValue: 'blunder', symbol: '??', label: 'Blunder'),
  miss(dbValue: 'miss', symbol: '✕', label: 'Miss');

  const MoveClassification({
    required this.dbValue,
    required this.symbol,
    required this.label,
  });

  /// Stable string value persisted in SQLite `moves.classification`.
  final String dbValue;

  /// Short glyph or standard chess annotation symbol.
  final String symbol;

  /// Human-readable display label.
  final String label;

  /// Parses a persisted [dbValue] back into a [MoveClassification].
  ///
  /// Defaults to [MoveClassification.good] if [value] is unrecognized.
  static MoveClassification fromDbValue(String value) {
    final normalized = value.trim().toLowerCase();
    // Backward compatibility for any legacy rows persisted before `brilliant`
    // was removed.
    if (normalized == 'brilliant') {
      return MoveClassification.best;
    }
    for (final item in MoveClassification.values) {
      if (item.dbValue == normalized) {
        return item;
      }
    }
    return MoveClassification.good;
  }
}
