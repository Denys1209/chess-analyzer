import 'package:flutter/material.dart';

import '../../domain/models/move_classification.dart';

/// Visual styling metadata for a [MoveClassification].
class ClassificationStyle {
  const ClassificationStyle({
    required this.color,
    required this.foregroundColor,
    required this.symbol,
    required this.label,
  });

  final Color color;
  final Color foregroundColor;
  final String symbol;
  final String label;

  /// Returns the canonical badge color and contrast text color for [classification].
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
          color: Color(0xFF64748B),
          foregroundColor: Colors.white,
          symbol: '○',
          label: 'Good',
        ),
      MoveClassification.book => const ClassificationStyle(
          color: Color(0xFFA88B5E),
          foregroundColor: Colors.white,
          symbol: '📖',
          label: 'Book',
        ),
      MoveClassification.inaccuracy => const ClassificationStyle(
          color: Color(0xFFF59E0B),
          foregroundColor: Color(0xFF451A03),
          symbol: '?!',
          label: 'Inaccuracy',
        ),
      MoveClassification.mistake => const ClassificationStyle(
          color: Color(0xFFF97316),
          foregroundColor: Colors.white,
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
          color: Color(0xFFE11D48),
          foregroundColor: Colors.white,
          symbol: '✕',
          label: 'Miss',
        ),
    };
  }
}
