import 'package:flutter/material.dart';

import '../../domain/models/move_classification.dart';

/// Visual styling metadata for a [MoveClassification].
class ClassificationStyle {
  const ClassificationStyle({
    required this.color,
    required this.foregroundColor,
    required this.symbol,
    required this.label,
    this.icon,
    this.showOnBoard = true,
  });

  final Color color;
  final Color foregroundColor;
  final String symbol;
  final String label;
  final IconData? icon;

  /// Whether this classification should render a badge overlay on the board.
  ///
  /// Routine `good` moves are suppressed to avoid visual clutter.
  final bool showOnBoard;

  /// Returns the canonical badge color and WCAG-contrast foreground color
  /// for [classification].
  static ClassificationStyle of(MoveClassification classification) {
    return switch (classification) {
      MoveClassification.brilliant => const ClassificationStyle(
          color: Color(0xFF06B6D4),
          foregroundColor: Color(0xFF082F49),
          symbol: '!!',
          label: 'Brilliant',
        ),
      MoveClassification.great => const ClassificationStyle(
          color: Color(0xFF3B82F6),
          foregroundColor: Colors.white,
          symbol: '!',
          label: 'Great',
        ),
      MoveClassification.best => const ClassificationStyle(
          color: Color(0xFF10B981),
          foregroundColor: Color(0xFF022C22),
          symbol: '★',
          label: 'Best',
        ),
      MoveClassification.excellent => const ClassificationStyle(
          color: Color(0xFF34D399),
          foregroundColor: Color(0xFF022C22),
          symbol: '✓',
          label: 'Excellent',
        ),
      MoveClassification.good => const ClassificationStyle(
          color: Color(0xFF475569),
          foregroundColor: Colors.white,
          symbol: '○',
          label: 'Good',
          showOnBoard: false,
        ),
      MoveClassification.book => const ClassificationStyle(
          color: Color(0xFFA88B5E),
          foregroundColor: Color(0xFF0F172A),
          symbol: 'B',
          label: 'Book',
          icon: Icons.menu_book_rounded,
        ),
      MoveClassification.inaccuracy => const ClassificationStyle(
          color: Color(0xFFEAB308),
          foregroundColor: Color(0xFF422006),
          symbol: '?!',
          label: 'Inaccuracy',
        ),
      MoveClassification.mistake => const ClassificationStyle(
          color: Color(0xFFF59E0B),
          foregroundColor: Color(0xFF451A03),
          symbol: '?',
          label: 'Mistake',
        ),
      MoveClassification.blunder => const ClassificationStyle(
          color: Color(0xFFEF4444),
          foregroundColor: Colors.white,
          symbol: '??',
          label: 'Blunder',
        ),
      MoveClassification.miss => const ClassificationStyle(
          color: Color(0xFFF97316),
          foregroundColor: Color(0xFF0F172A),
          symbol: '✕',
          label: 'Miss',
        ),
    };
  }
}
