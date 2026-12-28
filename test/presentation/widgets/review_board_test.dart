import 'package:chess_analyzer/presentation/theme/app_palette.dart';
import 'package:chess_analyzer/presentation/widgets/review_board.dart';
import 'package:chess_analyzer/presentation/widgets/review_board_native.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  group('ReviewBoard framing, slate scheme, and overlays', () {
    testWidgets(
        'renders slate/emerald scheme inside 1px bezel with exact size bounds',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [AppPalette.dark],
          ),
          home: const Scaffold(
            body: Center(
              child: ReviewBoard(
                size: 320,
                fen: startFen,
                whiteAtBottom: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bezelFinder = find.byKey(const Key('review_board_bezel'));
      expect(bezelFinder, findsOneWidget);
      expect(tester.getSize(bezelFinder), const Size(320, 320));

      final bezel = tester.widget<Container>(bezelFinder);
      final dec = bezel.decoration as BoxDecoration?;
      expect(dec?.border, Border.all(color: AppPalette.dark.border, width: 1));
      expect(dec?.boxShadow, isNotEmpty);

      final board = tester.widget<cg.Board>(
        find.byKey(const Key('review_chessground_board')),
      );
      expect(board.settings.colorScheme, slateEmeraldBoardScheme);
      expect(board.settings.colorScheme, isNot(cg.BoardColorScheme.green));
      expect(board.size, 318);
    });

    testWidgets(
        'renders optional threatArrowUci red arrow and highlightSquares circles alongside bestMoveUci',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [AppPalette.dark],
          ),
          home: const Scaffold(
            body: Center(
              child: ReviewBoard(
                size: 320,
                fen: startFen,
                whiteAtBottom: true,
                bestMoveUci: 'e2e4',
                threatArrowUci: 'd7d5',
                highlightSquares: {'f3', 'c4'},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final board = tester.widget<cg.Board>(
        find.byKey(const Key('review_chessground_board')),
      );
      final shapes = board.data.shapes;
      expect(shapes, isNotNull);

      final arrows = shapes!.whereType<cg.Arrow>().toList();
      expect(arrows.length, 2);
      expect(
        arrows.any(
          (a) =>
              a.orig == 'e2' &&
              a.dest == 'e4' &&
              a.color == const Color(0xDD38BDF8),
        ),
        isTrue,
      );
      expect(
        arrows.any(
          (a) =>
              a.orig == 'd7' &&
              a.dest == 'd5' &&
              a.color == const Color(0xDDEF4444),
        ),
        isTrue,
      );

      final circles = shapes.whereType<cg.Circle>().toList();
      expect(circles.map((c) => c.orig).toSet(), {'f3', 'c4'});
    });
  });
}
