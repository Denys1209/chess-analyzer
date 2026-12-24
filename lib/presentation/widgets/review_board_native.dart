import 'package:chessground/chessground.dart' as cg;
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter/material.dart';

/// Builds the native `chessground` board widget.
Widget buildPlatformReviewBoard({
  required double size,
  required String fen,
  required bool whiteAtBottom,
  String? lastMoveUci,
  String? bestMoveUci,
  String? annotationSymbol,
  Color? annotationColor,
  String? annotationSquare,
  bool interactive = false,
  Map<String, Set<String>>? validMoves,
  ValueChanged<String>? onMovePlayed,
}) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  final sideToMove =
      (parts.length >= 2 && parts[1] == 'b') ? cg.Side.black : cg.Side.white;
  final orientation = whiteAtBottom ? cg.Side.white : cg.Side.black;

  cg.Move? lastMove;
  if (lastMoveUci != null && lastMoveUci.trim().length >= 4) {
    lastMove = cg.Move.fromUci(lastMoveUci.trim());
  }

  ISet<cg.Shape>? shapes;
  if (bestMoveUci != null && bestMoveUci.trim().length >= 4) {
    final trimmed = bestMoveUci.trim();
    final orig = trimmed.substring(0, 2);
    final dest = trimmed.substring(2, 4);
    if (orig != dest) {
      shapes = ISet<cg.Shape>({
        cg.Arrow(
          color: const Color(0xCC10B981),
          orig: orig,
          dest: dest,
          scale: 0.9,
        ),
      });
    }
  }

  IMap<cg.SquareId, cg.Annotation>? annotations;
  if (annotationSymbol != null &&
      annotationColor != null &&
      annotationSquare != null &&
      annotationSquare.length == 2) {
    annotations = IMap<cg.SquareId, cg.Annotation>({
      annotationSquare: cg.Annotation(
        symbol: annotationSymbol,
        color: annotationColor,
      ),
    });
  }

  cg.ValidMoves? cgValidMoves;
  if (interactive && validMoves != null) {
    cgValidMoves = IMap<cg.SquareId, ISet<cg.SquareId>>({
      for (final entry in validMoves.entries)
        entry.key: ISet<cg.SquareId>(entry.value),
    });
  }

  final interactableSide = interactive
      ? (sideToMove == cg.Side.white
          ? cg.InteractableSide.white
          : cg.InteractableSide.black)
      : cg.InteractableSide.none;

  return ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: cg.Board(
      key: const Key('review_chessground_board'),
      size: size,
      settings: const cg.BoardSettings(
        colorScheme: cg.BoardColorScheme.green,
        enableCoordinates: true,
        animationDuration: Duration(milliseconds: 180),
        autoQueenPromotion: true,
        showLastMove: true,
        showValidMoves: true,
      ),
      data: cg.BoardData(
        interactableSide: interactableSide,
        orientation: orientation,
        fen: fen,
        sideToMove: sideToMove,
        lastMove: lastMove,
        validMoves: cgValidMoves,
        shapes: shapes,
        annotations: annotations,
      ),
      onMove: interactive
          ? (move, {bool? isDrop, bool? isPremove}) {
              onMovePlayed?.call(move.uci);
            }
          : null,
    ),
  );
}
