import 'package:flutter/material.dart';

import '../theme/app_palette.dart';
import 'review_board_native.dart'
    if (dart.library.html) 'review_board_web.dart';

/// Platform-dispatched interactive chessboard for Game Review.
///
/// Uses `chessground` on native platforms (Android/iOS/Windows/tests) and a
/// crisp custom 8x8 Flutter board on Web (avoiding `dartchess` 64-bit literal
/// incompatibilities under `dart2js`).
class ReviewBoard extends StatelessWidget {
  const ReviewBoard({
    super.key,
    required this.size,
    required this.fen,
    required this.whiteAtBottom,
    this.lastMoveUci,
    this.bestMoveUci,
    this.threatArrowUci,
    this.hintSquare,
    this.highlightSquares,
    this.highlightSquaresColor,
    this.annotationSymbol,
    this.annotationColor,
    this.annotationSquare,
    this.interactive = false,
    this.validMoves,
    this.onMovePlayed,
    this.semanticsLabel,
  });

  final double size;
  final String fen;
  final bool whiteAtBottom;
  final String? lastMoveUci;
  final String? bestMoveUci;
  final String? threatArrowUci;
  final String? hintSquare;
  final Set<String>? highlightSquares;
  final Color? highlightSquaresColor;
  final String? annotationSymbol;
  final Color? annotationColor;
  final String? annotationSquare;
  final bool interactive;
  final Map<String, Set<String>>? validMoves;
  final ValueChanged<String>? onMovePlayed;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final orientationLabel =
        whiteAtBottom ? 'White at bottom' : 'Black at bottom';
    final interactiveLabel = interactive ? ', interactive' : '';
    final innerBoardSize = (size - 2).clamp(0.0, double.infinity);
    return Semantics(
      label: semanticsLabel ?? 'Chessboard, $orientationLabel$interactiveLabel',
      container: true,
      child: Container(
        key: const Key('review_board_bezel'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: palette.border, width: 1),
          boxShadow: const [
            BoxShadow(
              color: Color(0x4D020617),
              blurRadius: 14,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: buildPlatformReviewBoard(
          size: innerBoardSize,
          fen: fen,
          whiteAtBottom: whiteAtBottom,
          lastMoveUci: lastMoveUci,
          bestMoveUci: bestMoveUci,
          threatArrowUci: threatArrowUci,
          hintSquare: hintSquare,
          highlightSquares: highlightSquares,
          highlightSquaresColor: highlightSquaresColor,
          annotationSymbol: annotationSymbol,
          annotationColor: annotationColor,
          annotationSquare: annotationSquare,
          interactive: interactive,
          validMoves: validMoves,
          onMovePlayed: onMovePlayed,
        ),
      ),
    );
  }
}
