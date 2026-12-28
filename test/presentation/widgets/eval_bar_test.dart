import 'package:chess_analyzer/presentation/theme/app_palette.dart';
import 'package:chess_analyzer/presentation/widgets/eval_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EvalBar formatting and fill math', () {
    test('formats centipawn and mate scores cleanly', () {
      expect(EvalBar.formatEvalLabel(cpWhite: 140), '+1.4');
      expect(EvalBar.formatEvalLabel(cpWhite: -80), '-0.8');
      expect(EvalBar.formatEvalLabel(cpWhite: 0), '0.0');
      expect(EvalBar.formatEvalLabel(cpWhite: 4), '0.0');
      expect(EvalBar.formatEvalLabel(mateWhite: 3), 'M3');
      expect(EvalBar.formatEvalLabel(mateWhite: -2), '-M2');
      expect(EvalBar.formatEvalLabel(mateWhite: 0), '#');
      expect(
        EvalBar.formatEvalLabel(mateWhite: 0, cpWhite: 10000),
        '#',
      );
      expect(
        EvalBar.formatEvalLabel(mateWhite: 0, isWhiteToMove: false),
        '#',
      );
    });

    test('computes white fill fraction with mate clamping and checkmate side',
        () {
      expect(EvalBar.whiteFillFraction(cpWhite: 0), closeTo(0.5, 0.001));
      expect(EvalBar.whiteFillFraction(cpWhite: 300), greaterThan(0.7));
      expect(EvalBar.whiteFillFraction(cpWhite: -300), lessThan(0.3));
      expect(EvalBar.whiteFillFraction(mateWhite: 2), 1.0);
      expect(EvalBar.whiteFillFraction(mateWhite: -1), 0.0);
      expect(
        EvalBar.whiteFillFraction(mateWhite: 0, cpWhite: 10000),
        1.0,
      );
      expect(
        EvalBar.whiteFillFraction(mateWhite: 0, isWhiteToMove: false),
        1.0,
      );
      expect(
        EvalBar.whiteFillFraction(mateWhite: 0, cpWhite: -10000),
        0.0,
      );
      expect(
        EvalBar.whiteFillFraction(mateWhite: 0, isWhiteToMove: true),
        0.0,
      );
    });
  });

  group('EvalBar widget', () {
    testWidgets('renders White advantage label at bottom when whiteAtBottom',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 320,
                child: EvalBar(cpWhite: 140, whiteAtBottom: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('+1.4'), findsOneWidget);
      final whiteRect =
          tester.getRect(find.byKey(const Key('eval_bar_white_fill')));
      final blackRect =
          tester.getRect(find.byKey(const Key('eval_bar_black_fill')));
      expect(whiteRect.height, greaterThan(blackRect.height));
      expect(whiteRect.bottom, greaterThan(blackRect.bottom));
    });

    testWidgets('respects flipped orientation (whiteAtBottom: false)',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 320,
                child: EvalBar(mateWhite: -2, whiteAtBottom: false),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('-M2'), findsOneWidget);
      final whiteRect =
          tester.getRect(find.byKey(const Key('eval_bar_white_fill')));
      final blackRect =
          tester.getRect(find.byKey(const Key('eval_bar_black_fill')));
      expect(whiteRect.height, closeTo(0.0, 0.5));
      expect(blackRect.height, closeTo(318.0, 4.0));
    });

    testWidgets(
        'renders full winning fill and # label on checkmate (mateWhite: 0)',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 320,
                child: EvalBar(
                  mateWhite: 0,
                  cpWhite: 10000,
                  whiteAtBottom: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('#'), findsOneWidget);
      expect(find.text('M0'), findsNothing);
      var whiteRect =
          tester.getRect(find.byKey(const Key('eval_bar_white_fill')));
      var blackRect =
          tester.getRect(find.byKey(const Key('eval_bar_black_fill')));
      expect(whiteRect.height, closeTo(318.0, 4.0));
      expect(blackRect.height, closeTo(0.0, 0.5));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 320,
                child: EvalBar(
                  mateWhite: 0,
                  cpWhite: -10000,
                  whiteAtBottom: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('#'), findsOneWidget);
      expect(find.text('M0'), findsNothing);
      whiteRect =
          tester.getRect(find.byKey(const Key('eval_bar_white_fill')));
      blackRect =
          tester.getRect(find.byKey(const Key('eval_bar_black_fill')));
      expect(whiteRect.height, closeTo(0.0, 0.5));
      expect(blackRect.height, closeTo(318.0, 4.0));
    });

    testWidgets(
        'uses surfaceDeep black fill, foreground border, and 11sp tabular typography',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [AppPalette.dark],
          ),
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                height: 320,
                child: EvalBar(cpWhite: -120, whiteAtBottom: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final blackFill = tester.widget<Container>(
        find.byKey(const Key('eval_bar_black_fill')),
      );
      expect(blackFill.color, AppPalette.dark.surfaceDeep);

      final container = tester.widget<Container>(
        find.byKey(const Key('eval_bar_container')),
      );
      final fg = container.foregroundDecoration as BoxDecoration?;
      expect(fg, isNotNull);
      expect(fg!.border, Border.all(color: AppPalette.dark.border));

      final labelWidget = tester.widget<Text>(
        find.byKey(const Key('eval_bar_label')),
      );
      expect(labelWidget.style?.fontSize, 11);
      expect(
        labelWidget.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(tester.getSize(find.byKey(const Key('eval_bar_container'))).width,
          26);
    });

    testWidgets(
        'renders neutral masked bar with centered ? and hides eval when isMasked is true',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [AppPalette.dark],
          ),
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                height: 320,
                child: EvalBar(
                  cpWhite: 340,
                  whiteAtBottom: true,
                  isMasked: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('?'), findsOneWidget);
      expect(find.text('+3.4'), findsNothing);
      expect(find.byKey(const Key('eval_bar_white_fill')), findsNothing);
      expect(find.byKey(const Key('eval_bar_black_fill')), findsNothing);

      final container = tester.widget<Container>(
        find.byKey(const Key('eval_bar_container')),
      );
      final bg = container.decoration as BoxDecoration?;
      expect(bg?.color, AppPalette.dark.surface);

      final labelWidget = tester.widget<Text>(
        find.byKey(const Key('eval_bar_label')),
      );
      expect(labelWidget.style?.color, AppPalette.dark.textMuted);
    });
  });
}
