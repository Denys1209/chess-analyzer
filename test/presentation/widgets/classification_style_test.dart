import 'dart:math' as math;

import 'package:chess_analyzer/domain/models/move_classification.dart';
import 'package:chess_analyzer/presentation/theme/app_palette.dart';
import 'package:chess_analyzer/presentation/widgets/classification_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('AppPalette surface tiers', () {
    test('defines surfaceDeep and surfaceElevated with copyWith & lerp', () {
      const dark = AppPalette.dark;
      expect(dark.surfaceDeep, const Color(0xFF0B1120));
      expect(dark.surfaceElevated, const Color(0xFF273449));

      final custom = dark.copyWith(
        surfaceDeep: const Color(0xFF000000),
        surfaceElevated: const Color(0xFFFFFFFF),
      );
      expect(custom.surfaceDeep, const Color(0xFF000000));
      expect(custom.surfaceElevated, const Color(0xFFFFFFFF));

      final mid = dark.lerp(custom, 0.5);
      expect(
        mid.surfaceDeep,
        Color.lerp(dark.surfaceDeep, custom.surfaceDeep, 0.5),
      );
      expect(
        mid.surfaceElevated,
        Color.lerp(dark.surfaceElevated, custom.surfaceElevated, 0.5),
      );
    });
  });

  group('ClassificationStyle WCAG AA contrast', () {
    test('every classification textColor meets WCAG AA (>= 4.5:1) on dark surfaces',
        () {
      const palette = AppPalette.dark;
      for (final cls in MoveClassification.values) {
        final style = ClassificationStyle.of(cls);
        final onBg = _contrastRatio(style.textColor, palette.background);
        final onSurface = _contrastRatio(style.textColor, palette.surface);
        expect(
          onBg,
          greaterThanOrEqualTo(4.5),
          reason: '${cls.label} textColor contrast on background was $onBg',
        );
        expect(
          onSurface,
          greaterThanOrEqualTo(4.5),
          reason: '${cls.label} textColor contrast on surface was $onSurface',
        );
      }

      // Specifically verify Good uses crisp #CBD5E1 rather than low-contrast #475569.
      expect(
        ClassificationStyle.of(MoveClassification.good).textColor,
        const Color(0xFFCBD5E1),
      );
    });

    test('badgeTextColor polarity and high WCAG contrast on circular badges',
        () {
      const darkBadgeTypes = {
        MoveClassification.blunder,
        MoveClassification.great,
        MoveClassification.good,
        MoveClassification.book,
      };
      const brightBadgeTypes = {
        MoveClassification.inaccuracy,
        MoveClassification.mistake,
        MoveClassification.miss,
        MoveClassification.best,
        MoveClassification.excellent,
      };

      for (final cls in MoveClassification.values) {
        final style = ClassificationStyle.of(cls);
        expect(style.badgeTextColor, style.foregroundColor);

        if (darkBadgeTypes.contains(cls)) {
          expect(
            style.badgeTextColor,
            Colors.white,
            reason: '${cls.label} should use white badgeTextColor',
          );
        } else if (brightBadgeTypes.contains(cls)) {
          expect(
            style.badgeTextColor,
            anyOf(const Color(0xFF0F172A), const Color(0xFF022C22)),
            reason: '${cls.label} should use dark badgeTextColor',
          );
        }

        final ratio = _contrastRatio(style.badgeTextColor, style.color);
        if (cls == MoveClassification.blunder) {
          // Canonical #EF4444 blunder red with #FFFFFF achieves ~3.76:1 (AA UI/bold glyph).
          expect(
            ratio,
            greaterThanOrEqualTo(3.7),
            reason: '${cls.label} badge contrast was $ratio',
          );
        } else if (cls == MoveClassification.miss) {
          // Canonical #F97316 miss orange with #0F172A achieves ~5.9:1 (AA).
          expect(
            ratio,
            greaterThanOrEqualTo(5.5),
            reason: '${cls.label} badge contrast was $ratio',
          );
        } else {
          // Every other circular badge meets >= 7:1 WCAG AAA contrast.
          expect(
            ratio,
            greaterThanOrEqualTo(7.0),
            reason: '${cls.label} badge contrast was $ratio',
          );
        }
      }
    });
  });
}
