import 'package:flutter/material.dart';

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
    this.hintSquare,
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
  final String? hintSquare;
  final String? annotationSymbol;
  final Color? annotationColor;
  final String? annotationSquare;
  final bool interactive;
  final Map<String, Set<String>>? validMoves;
  final ValueChanged<String>? onMovePlayed;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final orientationLabel =
        whiteAtBottom ? 'White at bottom' : 'Black at bottom';
    final interactiveLabel = interactive ? ', interactive' : '';
    return Semantics(
      label: semanticsLabel ?? 'Chessboard, $orientationLabel$interactiveLabel',
      container: true,
      child: buildPlatformReviewBoard(
        size: size,
        fen: fen,
        whiteAtBottom: whiteAtBottom,
        lastMoveUci: lastMoveUci,
        bestMoveUci: bestMoveUci,
        hintSquare: hintSquare,
        annotationSymbol: annotationSymbol,
        annotationColor: annotationColor,
        annotationSquare: annotationSquare,
        interactive: interactive,
        validMoves: validMoves,
        onMovePlayed: onMovePlayed,
      ),
    );
  }
}
