import 'package:flutter/material.dart';

import '../../domain/models/move_classification.dart';
import '../theme/app_palette.dart';

/// Visual styling metadata for a [MoveClassification].
class ClassificationStyle {
  const ClassificationStyle({
    required this.color,
    required this.foregroundColor,
    required this.textColor,
    required this.symbol,
    required this.label,
    this.icon,
    this.showOnBoard = true,
  });

  /// Canonical badge fill color.
  final Color color;

  /// Foreground color for glyphs/icons drawn on top of [color].
  final Color foregroundColor;

  /// High-contrast foreground color for glyphs/symbols rendered inside circular
  /// classification badges.
  Color get badgeTextColor => foregroundColor;

  /// High-contrast text color (>= 4.5:1 WCAG AA) for labels rendered on dark
  /// app surfaces (`AppPalette.background` / `AppPalette.surface`).
  final Color textColor;

  final String symbol;
  final String label;
  final IconData? icon;

  /// Whether this classification should render a badge overlay on the board.
  ///
  /// Routine `good` moves are suppressed to avoid visual clutter.
  final bool showOnBoard;

  /// Returns the canonical badge color, foreground color, and WCAG AA
  /// dark-surface [textColor] for [classification].
  static ClassificationStyle of(MoveClassification classification) {
    const palette = AppPalette.dark;
    return switch (classification) {
      MoveClassification.great => const ClassificationStyle(
          color: Color(0xFF1E40AF),
          foregroundColor: Colors.white,
          textColor: Color(0xFF60A5FA),
          symbol: '!',
          label: 'Great',
        ),
      MoveClassification.best => ClassificationStyle(
          color: palette.emerald,
          foregroundColor: const Color(0xFF0F172A),
          textColor: palette.emeraldLight,
          symbol: '★',
          label: 'Best',
        ),
      MoveClassification.excellent => ClassificationStyle(
          color: palette.emeraldLight,
          foregroundColor: const Color(0xFF022C22),
          textColor: palette.emeraldLight,
          symbol: '✓',
          label: 'Excellent',
        ),
      MoveClassification.good => ClassificationStyle(
          color: const Color(0xFF475569),
          foregroundColor: Colors.white,
          textColor: palette.textSubtle,
          symbol: '○',
          label: 'Good',
          showOnBoard: false,
        ),
      MoveClassification.book => const ClassificationStyle(
          color: Color(0xFF5C472C),
          foregroundColor: Colors.white,
          textColor: Color(0xFFD6BE96),
          symbol: 'B',
          label: 'Book',
          icon: Icons.menu_book_rounded,
        ),
      MoveClassification.inaccuracy => const ClassificationStyle(
          color: Color(0xFFEAB308),
          foregroundColor: Color(0xFF0F172A),
          textColor: Color(0xFFFACC15),
          symbol: '?!',
          label: 'Inaccuracy',
        ),
      MoveClassification.mistake => ClassificationStyle(
          color: palette.mistakeAmber,
          foregroundColor: const Color(0xFF0F172A),
          textColor: palette.amberLight,
          symbol: '?',
          label: 'Mistake',
        ),
      MoveClassification.blunder => ClassificationStyle(
          color: palette.blunderRed,
          foregroundColor: Colors.white,
          textColor: const Color(0xFFF87171),
          symbol: '??',
          label: 'Blunder',
        ),
      MoveClassification.miss => ClassificationStyle(
          color: palette.missOrange,
          foregroundColor: const Color(0xFF0F172A),
          textColor: const Color(0xFFFB923C),
          symbol: '✕',
          label: 'Miss',
        ),
    };
  }
}
