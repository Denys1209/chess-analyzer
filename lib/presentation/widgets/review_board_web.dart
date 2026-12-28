import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Builds the Flutter Web interactive 8x8 chessboard widget.
Widget buildPlatformReviewBoard({
  required double size,
  required String fen,
  required bool whiteAtBottom,
  String? lastMoveUci,
  String? bestMoveUci,
  String? threatArrowUci,
  String? hintSquare,
  Set<String>? highlightSquares,
  Color? highlightSquaresColor,
  String? annotationSymbol,
  Color? annotationColor,
  String? annotationSquare,
  bool interactive = false,
  Map<String, Set<String>>? validMoves,
  ValueChanged<String>? onMovePlayed,
}) {
  return _WebReviewBoard(
    size: size,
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
  );
}

class _WebReviewBoard extends StatefulWidget {
  const _WebReviewBoard({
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

  @override
  State<_WebReviewBoard> createState() => _WebReviewBoardState();
}

class _WebReviewBoardState extends State<_WebReviewBoard> {
  String? _selectedSquare;

  @override
  void didUpdateWidget(covariant _WebReviewBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fen != widget.fen || !widget.interactive) {
      _selectedSquare = null;
    }
  }

  Map<String, String> _parsePieces(String fen) {
    final pieces = <String, String>{};
    final placement = fen.trim().split(RegExp(r'\s+')).first;
    final ranks = placement.split('/');
    for (var r = 0; r < 8 && r < ranks.length; r++) {
      var file = 0;
      final boardRank = 8 - r;
      for (final ch in ranks[r].split('')) {
        final empty = int.tryParse(ch);
        if (empty != null) {
          file += empty;
        } else if (file < 8) {
          final sq = '${String.fromCharCode(97 + file)}$boardRank';
          pieces[sq] = ch;
          file++;
        }
      }
    }
    return pieces;
  }

  Future<void> _handleSquareTap(String sq, Map<String, String> pieces) async {
    if (!widget.interactive) return;
    final valid = widget.validMoves ?? const <String, Set<String>>{};

    if (_selectedSquare != null) {
      final targets = valid[_selectedSquare!];
      if (targets != null && targets.contains(sq)) {
        final from = _selectedSquare!;
        final movingPiece = pieces[from];
        final isWhitePromo = movingPiece == 'P' && sq.endsWith('8');
        final isBlackPromo = movingPiece == 'p' && sq.endsWith('1');
        setState(() => _selectedSquare = null);

        if (isWhitePromo || isBlackPromo) {
          final promo = await _showPromotionDialog(isWhite: isWhitePromo);
          if (!mounted || promo == null) return;
          widget.onMovePlayed?.call('$from$sq$promo');
          return;
        }

        widget.onMovePlayed?.call('$from$sq');
        return;
      }
    }

    if (valid.containsKey(sq) && valid[sq]!.isNotEmpty) {
      setState(() {
        _selectedSquare = _selectedSquare == sq ? null : sq;
      });
    } else {
      setState(() => _selectedSquare = null);
    }
  }

  Future<String?> _showPromotionDialog({required bool isWhite}) {
    final options = isWhite
        ? const [
            ('q', 'Q', 'Queen'),
            ('r', 'R', 'Rook'),
            ('b', 'B', 'Bishop'),
            ('n', 'N', 'Knight'),
          ]
        : const [
            ('q', 'q', 'Queen'),
            ('r', 'r', 'Rook'),
            ('b', 'b', 'Bishop'),
            ('n', 'n', 'Knight'),
          ];

    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          key: const Key('web_promotion_dialog'),
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFF334155)),
          ),
          title: const Text(
            'Choose Promotion',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF8FAFC),
            ),
          ),
          content: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final (uciChar, fenChar, label) in options)
                Semantics(
                  button: true,
                  label: 'Promote to $label',
                  child: InkWell(
                    key: Key('promote_$uciChar'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => Navigator.of(dialogContext).pop(uciChar),
                    child: Container(
                      width: 52,
                      height: 56,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF334155)),
                      ),
                      alignment: Alignment.center,
                      child: _PieceGlyph(fenChar: fenChar, squareSize: 44),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final pieces = _parsePieces(widget.fen);
    final sqSize = widget.size / 8.0;
    final lastFrom =
        (widget.lastMoveUci != null && widget.lastMoveUci!.length >= 4)
            ? widget.lastMoveUci!.substring(0, 2)
            : null;
    final lastTo =
        (widget.lastMoveUci != null && widget.lastMoveUci!.length >= 4)
            ? widget.lastMoveUci!.substring(2, 4)
            : null;

    final normalizedHint = widget.hintSquare?.trim().toLowerCase();
    final normalizedHighlights = widget.highlightSquares
            ?.map((s) => s.trim().toLowerCase())
            .toSet() ??
        const <String>{};
    final legalDests = (_selectedSquare != null && widget.interactive)
        ? (widget.validMoves?[_selectedSquare!] ?? const <String>{})
        : const <String>{};

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        key: const Key('review_web_board'),
        width: widget.size,
        height: widget.size,
        child: Stack(
          children: [
            Column(
              children: List.generate(8, (visualRow) {
                return Row(
                  children: List.generate(8, (visualCol) {
                    final fileIdx =
                        widget.whiteAtBottom ? visualCol : 7 - visualCol;
                    final rankIdx =
                        widget.whiteAtBottom ? 7 - visualRow : visualRow;
                    final fileChar = String.fromCharCode(97 + fileIdx);
                    final rankChar = '${rankIdx + 1}';
                    final sq = '$fileChar$rankChar';
                    final isLight = (fileIdx + rankIdx).isOdd;
                    final isLastMove = sq == lastFrom || sq == lastTo;
                    final isHint =
                        normalizedHint != null && sq == normalizedHint;
                    final isHighlighted = normalizedHighlights.contains(sq);
                    final isSelected = sq == _selectedSquare;
                    final isLegalDest = legalDests.contains(sq);
                    final piece = pieces[sq];

                    Color squareColor = isLight
                        ? const Color(0xFFDCE4EC)
                        : const Color(0xFF56736E);
                    if (isLastMove) {
                      squareColor = Color.alphaBlend(
                        const Color(0x6610B981),
                        squareColor,
                      );
                    }
                    if (isHighlighted) {
                      squareColor = Color.alphaBlend(
                        const Color(0x5510B981),
                        squareColor,
                      );
                    }
                    if (isHint) {
                      squareColor = Color.alphaBlend(
                        const Color(0xBBF59E0B),
                        squareColor,
                      );
                    }
                    if (isSelected) {
                      squareColor = Color.alphaBlend(
                        const Color(0xAA38BDF8),
                        squareColor,
                      );
                    }

                    final coordColor = isLight
                        ? const Color(0xFF56736E)
                        : const Color(0xFFDCE4EC);

                    return GestureDetector(
                      key: Key('board_sq_$sq'),
                      onTap: widget.interactive
                          ? () => _handleSquareTap(sq, pieces)
                          : null,
                      child: Container(
                        width: sqSize,
                        height: sqSize,
                        color: squareColor,
                        child: Stack(
                          children: [
                            if (visualCol == 0)
                              Positioned(
                                top: 2,
                                left: 3,
                                child: Text(
                                  rankChar,
                                  style: TextStyle(
                                    fontSize: (sqSize * 0.22).clamp(8.0, 12.0),
                                    fontWeight: FontWeight.w700,
                                    color: coordColor,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            if (visualRow == 7)
                              Positioned(
                                bottom: 2,
                                right: 3,
                                child: Text(
                                  fileChar,
                                  style: TextStyle(
                                    fontSize: (sqSize * 0.22).clamp(8.0, 12.0),
                                    fontWeight: FontWeight.w700,
                                    color: coordColor,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            if (piece != null)
                              Center(
                                child: _PieceGlyph(
                                  fenChar: piece,
                                  squareSize: sqSize,
                                ),
                              ),
                            if (isLegalDest)
                              Center(
                                child: Container(
                                  width: piece != null
                                      ? sqSize * 0.82
                                      : sqSize * 0.30,
                                  height: piece != null
                                      ? sqSize * 0.82
                                      : sqSize * 0.30,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: piece != null
                                        ? Colors.transparent
                                        : const Color(0x660F172A),
                                    border: piece != null
                                        ? Border.all(
                                            color: const Color(0x770F172A),
                                            width: sqSize * 0.08,
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
                );
              }),
            ),
            if (widget.bestMoveUci != null &&
                widget.bestMoveUci!.trim().length >= 4)
              IgnorePointer(
                child: CustomPaint(
                  size: Size(widget.size, widget.size),
                  painter: _MoveArrowPainter(
                    moveUci: widget.bestMoveUci!.trim(),
                    whiteAtBottom: widget.whiteAtBottom,
                    shaftColor: const Color(0xDD38BDF8),
                    headColor: const Color(0xEE38BDF8),
                  ),
                ),
              ),
            if (widget.threatArrowUci != null &&
                widget.threatArrowUci!.trim().length >= 4)
              IgnorePointer(
                child: CustomPaint(
                  size: Size(widget.size, widget.size),
                  painter: _MoveArrowPainter(
                    moveUci: widget.threatArrowUci!.trim(),
                    whiteAtBottom: widget.whiteAtBottom,
                    shaftColor: const Color(0xDDEF4444),
                    headColor: const Color(0xEEEF4444),
                  ),
                ),
              ),
            if (widget.annotationSymbol != null &&
                widget.annotationColor != null &&
                widget.annotationSquare != null &&
                widget.annotationSquare!.length == 2)
              _AnnotationBadgeOverlay(
                square: widget.annotationSquare!,
                symbol: widget.annotationSymbol!,
                color: widget.annotationColor!,
                squareSize: sqSize,
                whiteAtBottom: widget.whiteAtBottom,
              ),
          ],
        ),
      ),
    );
  }
}

class _PieceGlyph extends StatelessWidget {
  const _PieceGlyph({
    required this.fenChar,
    required this.squareSize,
  });

  final String fenChar;
  final double squareSize;

  static const Map<String, String> _glyphs = {
    'K': '♔',
    'Q': '♕',
    'R': '♖',
    'B': '♗',
    'N': '♘',
    'P': '♙',
    'k': '♚',
    'q': '♛',
    'r': '♜',
    'b': '♝',
    'n': '♞',
    'p': '♟',
  };

  @override
  Widget build(BuildContext context) {
    final isWhite = fenChar.codeUnitAt(0) < 97;
    final glyph = _glyphs[fenChar] ?? '';
    return Text(
      glyph,
      style: TextStyle(
        fontSize: squareSize * 0.74,
        height: 1.0,
        color: isWhite ? const Color(0xFFFFFFFF) : const Color(0xFF0F172A),
        shadows: isWhite
            ? const [
                Shadow(
                  color: Color(0xCC0F172A),
                  blurRadius: 2.5,
                  offset: Offset(0, 1),
                ),
                Shadow(
                  color: Color(0xAA0F172A),
                  blurRadius: 1.0,
                  offset: Offset(0, 0),
                ),
              ]
            : const [
                Shadow(
                  color: Color(0x66FFFFFF),
                  blurRadius: 1.5,
                  offset: Offset(0, 0.5),
                ),
              ],
      ),
    );
  }
}

class _MoveArrowPainter extends CustomPainter {
  const _MoveArrowPainter({
    required this.moveUci,
    required this.whiteAtBottom,
    required this.shaftColor,
    required this.headColor,
  });

  final String moveUci;
  final bool whiteAtBottom;
  final Color shaftColor;
  final Color headColor;

  Offset? _squareCenter(String sq, double sqSize) {
    if (sq.length != 2) return null;
    final file = sq.codeUnitAt(0) - 97;
    final rank = sq.codeUnitAt(1) - 49;
    if (file < 0 || file > 7 || rank < 0 || rank > 7) return null;
    final col = whiteAtBottom ? file : 7 - file;
    final row = whiteAtBottom ? 7 - rank : rank;
    return Offset((col + 0.5) * sqSize, (row + 0.5) * sqSize);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final sqSize = size.width / 8.0;
    final from = _squareCenter(moveUci.substring(0, 2), sqSize);
    final to = _squareCenter(moveUci.substring(2, 4), sqSize);
    if (from == null || to == null || from == to) return;

    final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
    final headLength = sqSize * 0.42;
    final headWidth = sqSize * 0.36;
    final shaftEnd = Offset(
      to.dx - math.cos(angle) * (headLength * 0.72),
      to.dy - math.sin(angle) * (headLength * 0.72),
    );

    final shaftPaint = Paint()
      ..color = shaftColor
      ..strokeWidth = sqSize * 0.19
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(from, shaftEnd, shaftPaint);

    final headPath = Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo(
        to.dx -
            headLength * math.cos(angle) +
            (headWidth / 2) * math.sin(angle),
        to.dy -
            headLength * math.sin(angle) -
            (headWidth / 2) * math.cos(angle),
      )
      ..lineTo(
        to.dx -
            headLength * math.cos(angle) -
            (headWidth / 2) * math.sin(angle),
        to.dy -
            headLength * math.sin(angle) +
            (headWidth / 2) * math.cos(angle),
      )
      ..close();

    final headPaint = Paint()
      ..color = headColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(headPath, headPaint);
  }

  @override
  bool shouldRepaint(covariant _MoveArrowPainter oldDelegate) {
    return oldDelegate.moveUci != moveUci ||
        oldDelegate.whiteAtBottom != whiteAtBottom ||
        oldDelegate.shaftColor != shaftColor ||
        oldDelegate.headColor != headColor;
  }
}

class _AnnotationBadgeOverlay extends StatelessWidget {
  const _AnnotationBadgeOverlay({
    required this.square,
    required this.symbol,
    required this.color,
    required this.squareSize,
    required this.whiteAtBottom,
  });

  final String square;
  final String symbol;
  final Color color;
  final double squareSize;
  final bool whiteAtBottom;

  @override
  Widget build(BuildContext context) {
    final file = square.codeUnitAt(0) - 97;
    final rank = square.codeUnitAt(1) - 49;
    if (file < 0 || file > 7 || rank < 0 || rank > 7) {
      return const SizedBox.shrink();
    }
    final col = whiteAtBottom ? file : 7 - file;
    final row = whiteAtBottom ? 7 - rank : rank;
    final badgeSize = (squareSize * 0.42).clamp(16.0, 26.0);
    final left = ((col + 1) * squareSize - badgeSize * 0.85)
        .clamp(2.0, squareSize * 8 - badgeSize - 2.0);
    final top = (row * squareSize - badgeSize * 0.15)
        .clamp(2.0, squareSize * 8 - badgeSize - 2.0);
    final fgColor =
        color.computeLuminance() > 0.45 ? const Color(0xFF0F172A) : Colors.white;

    return Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: Container(
          key: const Key('board_annotation_badge'),
          width: badgeSize,
          height: badgeSize,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.5),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Text(
                symbol,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: fgColor,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
