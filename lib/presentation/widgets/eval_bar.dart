import 'package:flutter/material.dart';

import '../../core/utils/win_probability.dart';
import '../theme/app_palette.dart';

/// Smoothly animated vertical White/Black evaluation advantage bar.
class EvalBar extends StatelessWidget {
  const EvalBar({
    super.key,
    this.cpWhite,
    this.mateWhite,
    this.isWhiteToMove,
    this.whiteAtBottom = true,
    this.width = 26,
    this.duration = const Duration(milliseconds: 260),
    this.isMasked = false,
  });

  /// White-perspective centipawn evaluation (nullable when mate is present).
  final int? cpWhite;

  /// White-perspective forced mate-in-N (`>0` White mates, `<0` Black mates,
  /// `0` checkmate already delivered on the board).
  final int? mateWhite;

  /// Optional side-to-move flag for the evaluated position (`true` = White to
  /// move, `false` = Black to move). Used to determine the winning side when
  /// [mateWhite] is `0` (checkmate on board) and [cpWhite] is absent/zero.
  final bool? isWhiteToMove;

  /// When `true`, White's bar grows from the bottom; when `false` (board
  /// flipped), White's bar grows from the top.
  final bool whiteAtBottom;

  /// Width of the vertical bar in logical pixels.
  final double width;

  /// Animation duration for smooth transitions between plies.
  final Duration duration;

  /// When `true` (e.g. Quiz Mode), hides the evaluation bar split and score,
  /// rendering a flat neutral bar with a centered `?` to prevent spoilers.
  final bool isMasked;

  static bool? _whiteWonCheckmate({int? cpWhite, bool? isWhiteToMove}) {
    if (cpWhite != null && cpWhite != 0) {
      return cpWhite > 0;
    }
    if (isWhiteToMove != null) {
      return !isWhiteToMove;
    }
    return null;
  }

  /// Computes White's vertical fill fraction in `[0.0, 1.0]` using `cpToWinPct`
  /// and mate clamping (`±10000`).
  static double whiteFillFraction({
    int? cpWhite,
    int? mateWhite,
    bool? isWhiteToMove,
  }) {
    if (mateWhite != null) {
      if (mateWhite > 0) return 1.0;
      if (mateWhite < 0) return 0.0;
      final whiteWon = _whiteWonCheckmate(
        cpWhite: cpWhite,
        isWhiteToMove: isWhiteToMove,
      );
      if (whiteWon != null) return whiteWon ? 1.0 : 0.0;
      return 0.5;
    }
    final clampedCp = evalToWhiteCp(cpWhite: cpWhite, mateWhite: mateWhite);
    final winPct = cpToWinPct(clampedCp);
    return (winPct / 100.0).clamp(0.03, 0.97).toDouble();
  }

  /// Formats a human-readable evaluation label such as `+1.4`, `-0.8`, `M3`,
  /// `-M2`, `#`, or `0.0`.
  static String formatEvalLabel({
    int? cpWhite,
    int? mateWhite,
    bool? isWhiteToMove,
  }) {
    if (mateWhite != null) {
      if (mateWhite > 0) return 'M$mateWhite';
      if (mateWhite < 0) return '-M${mateWhite.abs()}';
      return '#';
    }
    final pawns = (cpWhite ?? 0) / 100.0;
    if (pawns.abs() < 0.05) return '0.0';
    if (pawns > 0) return '+${pawns.toStringAsFixed(1)}';
    return pawns.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    if (isMasked) {
      return Semantics(
        label: 'Evaluation hidden',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Container(
            key: const Key('eval_bar_container'),
            width: width,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(6),
            ),
            foregroundDecoration: BoxDecoration(
              border: Border.all(color: palette.border),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  '?',
                  key: const Key('eval_bar_label'),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: palette.textMuted,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final targetFraction = whiteFillFraction(
      cpWhite: cpWhite,
      mateWhite: mateWhite,
      isWhiteToMove: isWhiteToMove,
    );
    final label = formatEvalLabel(
      cpWhite: cpWhite,
      mateWhite: mateWhite,
      isWhiteToMove: isWhiteToMove,
    );
    final whiteHasAdvantage = targetFraction >= 0.5;
    final labelAtBottom =
        whiteAtBottom ? whiteHasAdvantage : !whiteHasAdvantage;

    return Semantics(
      label: 'Evaluation $label',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Container(
          key: const Key('eval_bar_container'),
          width: width,
          decoration: BoxDecoration(
            color: palette.surfaceDeep,
            borderRadius: BorderRadius.circular(6),
          ),
          foregroundDecoration: BoxDecoration(
            border: Border.all(color: palette.border),
            borderRadius: BorderRadius.circular(6),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalHeight = constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : 320.0;

              return TweenAnimationBuilder<double>(
                tween: Tween<double>(end: targetFraction),
                duration: duration,
                curve: Curves.easeOutCubic,
                builder: (context, whiteFraction, _) {
                  final whiteHeight = (totalHeight * whiteFraction)
                      .clamp(0.0, totalHeight)
                      .toDouble();
                  final blackHeight = (totalHeight - whiteHeight)
                      .clamp(0.0, totalHeight)
                      .toDouble();

                  final whiteBox = Container(
                    key: const Key('eval_bar_white_fill'),
                    height: whiteHeight,
                    width: double.infinity,
                    color: const Color(0xFFF1F5F9),
                  );
                  final blackBox = Container(
                    key: const Key('eval_bar_black_fill'),
                    height: blackHeight,
                    width: double.infinity,
                    color: palette.surfaceDeep,
                  );

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Column(
                        children: whiteAtBottom
                            ? [blackBox, whiteBox]
                            : [whiteBox, blackBox],
                      ),
                      // Center equality tick mark
                      Positioned(
                        left: 0,
                        right: 0,
                        top: totalHeight / 2 - 0.5,
                        child: Container(
                          height: 1,
                          color: palette.emerald.withValues(alpha: 0.55),
                        ),
                      ),
                      Align(
                        alignment: labelAtBottom
                            ? Alignment.bottomCenter
                            : Alignment.topCenter,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: 2,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              key: const Key('eval_bar_label'),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: whiteHasAdvantage
                                    ? palette.background
                                    : palette.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
