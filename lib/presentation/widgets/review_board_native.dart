import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart' as dc;
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter/material.dart';

String? _cachedCheckFen;
bool _cachedIsCheck = false;

bool _isCheckForFen(String fen) {
  if (_cachedCheckFen == fen) {
    return _cachedIsCheck;
  }
  var isCheck = false;
  try {
    final setup = dc.Setup.parseFen(fen);
    isCheck = dc.Chess.fromSetup(setup).isCheck;
  } catch (_) {
    isCheck = false;
  }
  _cachedCheckFen = fen;
  _cachedIsCheck = isCheck;
  return isCheck;
}

/// Builds the native `chessground` board widget.
Widget buildPlatformReviewBoard({
  required double size,
  required String fen,
  required bool whiteAtBottom,
  String? lastMoveUci,
  String? bestMoveUci,
  String? hintSquare,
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

  final isCheck = _isCheckForFen(fen);

  cg.Move? lastMove;
  if (lastMoveUci != null && lastMoveUci.trim().length >= 4) {
    lastMove = cg.Move.fromUci(lastMoveUci.trim());
  }

  final shapeSet = <cg.Shape>{};
  if (bestMoveUci != null && bestMoveUci.trim().length >= 4) {
    final trimmed = bestMoveUci.trim();
    final orig = trimmed.substring(0, 2);
    final dest = trimmed.substring(2, 4);
    if (orig != dest) {
      shapeSet.add(
        cg.Arrow(
          color: const Color(0xDD38BDF8),
          orig: orig,
          dest: dest,
          scale: 0.9,
        ),
      );
    }
  }
  if (hintSquare != null && hintSquare.trim().length == 2) {
    shapeSet.add(
      cg.Circle(
        color: const Color(0xCCF59E0B),
        orig: hintSquare.trim().toLowerCase(),
      ),
    );
  }
  final ISet<cg.Shape>? shapes =
      shapeSet.isNotEmpty ? ISet<cg.Shape>(shapeSet) : null;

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
        autoQueenPromotion: false,
        showLastMove: true,
        showValidMoves: true,
      ),
      data: cg.BoardData(
        interactableSide: interactableSide,
        orientation: orientation,
        fen: fen,
        sideToMove: sideToMove,
        isCheck: isCheck,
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
