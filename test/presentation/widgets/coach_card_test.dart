import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/domain/models/move_classification.dart';
import 'package:chess_analyzer/presentation/providers/voice_coach_provider.dart';
import 'package:chess_analyzer/presentation/widgets/classification_style.dart';
import 'package:chess_analyzer/presentation/widgets/coach_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Move _makeMove({
  int ply = 5,
  String san = 'Qh5',
  String classification = 'blunder',
  String? bestMoveUci = 'g1f3',
  String? bestMoveSan = 'Nf3',
  String? bestPvUci = 'g1f3 b8c6',
  String? refutationPvUci,
  int? cpEvalBefore = 30,
  int? cpEvalAfter = -280,
  String? motifJson,
}) {
  return Move(
    id: ply,
    gameId: 7,
    ply: ply,
    fenBefore: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
    fenAfter: 'rnbqkbnr/pppp1ppp/8/4p2Q/4P3/8/PPPP1PPP/RNB1KBNR b KQkq - 1 2',
    uciMove: 'd1h5',
    sanMove: san,
    bestMoveUci: bestMoveUci,
    bestMoveSan: bestMoveSan,
    cpEvalBefore: cpEvalBefore,
    mateEvalBefore: null,
    cpEvalAfter: cpEvalAfter,
    mateEvalAfter: null,
    secondBestCp: 10,
    secondBestMate: null,
    bestPvUci: bestPvUci,
    refutationPvUci: refutationPvUci,
    winPctDrop: 24.5,
    moveAccuracy: 34.0,
    classification: classification,
    motifFactsJson: motifJson,
  );
}

void main() {
  final realizer = TemplateRealizer(const {
    'blunder:hangs_piece': [
      '{played} leaves your {piece} undefended on {square}; {best} was much safer.',
    ],
    'default:default': [
      '{played} continues the game.',
    ],
  });

  group('CoachCard helpers & styles', () {
    test('all MoveClassifications have a ClassificationStyle with crisp badges',
        () {
      for (final cls in MoveClassification.values) {
        final style = ClassificationStyle.of(cls);
        expect(style.label, cls.label);
        if (cls == MoveClassification.book) {
          expect(style.symbol, 'B');
          expect(style.icon, Icons.menu_book_rounded);
        } else {
          expect(style.symbol, cls.symbol);
        }
      }

      // Good moves suppress board badge clutter.
      expect(ClassificationStyle.of(MoveClassification.good).showOnBoard, isFalse);
      expect(ClassificationStyle.of(MoveClassification.blunder).showOnBoard, isTrue);

      // Blunder (#EF4444) and Miss (#F97316) have distinct colors.
      final blunderStyle = ClassificationStyle.of(MoveClassification.blunder);
      final missStyle = ClassificationStyle.of(MoveClassification.miss);
      expect(blunderStyle.color, const Color(0xFFEF4444));
      expect(missStyle.color, const Color(0xFFF97316));
      expect(blunderStyle.color, isNot(missStyle.color));
    });

    test('canRetryMove enforces user turn, error classification, and bestMoveUci',
        () {
      // Ply 5 is White's move
      final whiteBlunder = _makeMove(ply: 5, classification: 'blunder');
      expect(
        CoachCard.canRetryMove(move: whiteBlunder, userColor: 'white'),
        isTrue,
      );
      expect(
        CoachCard.canRetryMove(move: whiteBlunder, userColor: 'black'),
        isFalse,
      );

      final whiteBest = _makeMove(ply: 5, classification: 'best');
      expect(
        CoachCard.canRetryMove(move: whiteBest, userColor: 'white'),
        isFalse,
      );

      final blackMiss = _makeMove(ply: 6, classification: 'miss');
      expect(
        CoachCard.canRetryMove(move: blackMiss, userColor: 'black'),
        isTrue,
      );

      final noBest = _makeMove(ply: 5, classification: 'mistake', bestMoveUci: '');
      expect(
        CoachCard.canRetryMove(move: noBest, userColor: 'white'),
        isFalse,
      );
    });
  });

  group('CoachCard widget', () {
    testWidgets('renders Starting Position when move is null', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: null,
              gameId: 1,
              userColor: 'white',
            ),
          ),
        ),
      );
      expect(find.text('Starting Position'), findsOneWidget);
    });

    testWidgets('renders book icon badge instead of emoji for book moves',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(ply: 1, san: 'e4', classification: 'book'),
              gameId: 7,
              userColor: 'white',
              templateRealizer: realizer,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.menu_book_rounded), findsOneWidget);
      expect(find.text('📖'), findsNothing);
    });

    testWidgets('renders classification badge, realized explanation, and buttons',
        (tester) async {
      var toggledBestLine = false;
      var startedRetry = false;
      const fact = MotifFact(
        motif: MotifType.hangsPiece,
        piece: 'Q',
        square: 'h5',
        playedSan: 'Qh5',
        bestSan: 'Nf3',
      );
      final move = _makeMove(motifJson: fact.toJsonString());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: move,
              gameId: 7,
              userColor: 'white',
              templateRealizer: realizer,
              onToggleBestLine: () => toggledBestLine = true,
              onStartRetry: () => startedRetry = true,
            ),
          ),
        ),
      );

      expect(find.byType(AnimatedSwitcher), findsOneWidget);
      expect(find.text('??'), findsOneWidget);
      expect(find.text('3. Qh5'), findsOneWidget);
      expect(find.text('-2.8'), findsOneWidget);
      expect(find.text('Acc 34%'), findsOneWidget);
      expect(
        find.textContaining('leaves your queen undefended on h5'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('toggle_best_line_button')));
      await tester.tap(find.byKey(const Key('retry_mistake_button')));
      expect(toggledBestLine, isTrue);
      expect(startedRetry, isTrue);
    });

    testWidgets('renders PV stepper controls when isShowingBestLine is true',
        (tester) async {
      var prevCalled = false;
      var nextCalled = false;
      var exitCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(),
              gameId: 7,
              userColor: 'white',
              isShowingBestLine: true,
              pvStepIndex: 1,
              pvTotalSteps: 2,
              pvCurrentSan: 'Nf3',
              onPvPrev: () => prevCalled = true,
              onPvNext: () => nextCalled = true,
              onToggleBestLine: () => exitCalled = true,
            ),
          ),
        ),
      );

      expect(find.text('Best Line 1/2 · Nf3'), findsOneWidget);
      expect(find.text('Exit Line'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pv_prev_button')));
      await tester.tap(find.byKey(const Key('pv_next_button')));
      await tester.tap(find.byKey(const Key('toggle_best_line_button')));

      expect(prevCalled, isTrue);
      expect(nextCalled, isTrue);
      expect(exitCalled, isTrue);
    });

    testWidgets('renders Retry Mistake feedback states cleanly', (tester) async {
      var showSolutionCalled = false;
      var exitRetryCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(),
              gameId: 7,
              userColor: 'white',
              isRetryingMistake: true,
              retryStatus: RetryFeedbackStatus.incorrect,
              onShowSolution: () => showSolutionCalled = true,
              onExitRetry: () => exitRetryCalled = true,
            ),
          ),
        ),
      );

      expect(find.text('Not quite — try again!'), findsOneWidget);
      await tester.tap(find.byKey(const Key('retry_show_solution_button')));
      await tester.tap(find.byKey(const Key('retry_exit_button')));
      expect(showSolutionCalled, isTrue);
      expect(exitRetryCalled, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(),
              gameId: 7,
              userColor: 'white',
              isRetryingMistake: true,
              retryStatus: RetryFeedbackStatus.correct,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Correct! You found the best move.'), findsOneWidget);
      expect(find.byKey(const Key('retry_show_solution_button')), findsNothing);
    });

    testWidgets(
        'respects displayCpWhite/displayMateWhite overrides and formats mate 0 as #',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(),
              gameId: 7,
              userColor: 'white',
              displayCpWhite: 30,
              displayMateWhite: null,
              isRetryingMistake: true,
            ),
          ),
        ),
      );

      expect(
        tester.widget<Text>(find.byKey(const Key('coach_eval_chip'))).data,
        '+0.3',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(),
              gameId: 7,
              userColor: 'white',
              displayCpWhite: 10000,
              displayMateWhite: 0,
              displayIsWhiteToMove: false,
            ),
          ),
        ),
      );

      expect(
        tester.widget<Text>(find.byKey(const Key('coach_eval_chip'))).data,
        '#',
      );
      expect(find.text('M0'), findsNothing);
    });

    testWidgets(
        'renders Why It Fails button & refutation stepper, Eval Swing chip, AnimatedSize, and high-contrast Good label',
        (tester) async {
      var toggledRefutation = false;
      var refPrev = false;
      var refNext = false;

      final blunderWithRef = _makeMove(
        classification: 'blunder',
        refutationPvUci: 'g7g6 h5e5 d8e7',
        cpEvalBefore: 30,
        cpEvalAfter: -280,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: blunderWithRef,
              gameId: 7,
              userColor: 'white',
              onToggleRefutation: () => toggledRefutation = true,
            ),
          ),
        ),
      );

      expect(find.byType(AnimatedSize), findsOneWidget);
      expect(find.byKey(const Key('coach_eval_swing_chip')), findsOneWidget);
      expect(find.text('▼ 3.1'), findsOneWidget);
      expect(find.byKey(const Key('toggle_refutation_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('toggle_refutation_button')));
      expect(toggledRefutation, isTrue);

      // Active refutation stepper state
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: blunderWithRef,
              gameId: 7,
              userColor: 'white',
              isShowingRefutation: true,
              refutationStepIndex: 1,
              refutationTotalSteps: 3,
              refutationCurrentSan: 'g6',
              onRefutationPrev: () => refPrev = true,
              onRefutationNext: () => refNext = true,
              onToggleRefutation: () => toggledRefutation = false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('refutation_stepper_bar')), findsOneWidget);
      expect(find.text('Why It Fails 1/3 · g6'), findsOneWidget);
      await tester.tap(find.byKey(const Key('refutation_prev_button')));
      await tester.tap(find.byKey(const Key('refutation_next_button')));
      expect(refPrev, isTrue);
      expect(refNext, isTrue);

      // Good classification uses high-contrast text color (not dark slate #475569)
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(
                classification: 'good',
                cpEvalBefore: 0,
                cpEvalAfter: 180,
              ),
              gameId: 7,
              userColor: 'white',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final goodLabel = tester.widget<Text>(
        find.byKey(const Key('coach_classification_label')),
      );
      expect(goodLabel.style?.color, isNot(const Color(0xFF475569)));
      expect(
        goodLabel.style?.color,
        ClassificationStyle.of(MoveClassification.good).textColor,
      );
      expect(find.text('▲ 1.8'), findsOneWidget);
    });

    testWidgets(
        'renders Retry | Best Line | Why Fails on a single balanced row at 390px and handles forced-mate swing',
        (tester) async {
      const mateBlunder = Move(
        id: 9,
        gameId: 7,
        ply: 9,
        fenBefore:
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
        fenAfter:
            'rnbqkbnr/pppp1ppp/8/4p2Q/4P3/8/PPPP1PPP/RNB1KBNR b KQkq - 1 2',
        uciMove: 'd1h5',
        sanMove: 'Qh5',
        bestMoveUci: 'g1f3',
        bestMoveSan: 'Nf3',
        cpEvalBefore: 50,
        mateEvalBefore: null,
        cpEvalAfter: null,
        mateEvalAfter: -2,
        secondBestCp: 10,
        secondBestMate: null,
        bestPvUci: 'g1f3 b8c6',
        refutationPvUci: 'g7g6 h5e5',
        winPctDrop: 45.0,
        moveAccuracy: 10.0,
        classification: 'blunder',
        motifFactsJson: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 390,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: CoachCard(
                  move: mateBlunder,
                  gameId: 7,
                  userColor: 'white',
                  onStartRetry: () {},
                  onToggleBestLine: () {},
                  onToggleRefutation: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Forced-mate swing chip shown
      expect(find.text('▼ M2'), findsOneWidget);
      // Blunder classification label uses WCAG AA textColor
      final blunderLabel = tester.widget<Text>(
        find.byKey(const Key('coach_classification_label')),
      );
      expect(
        blunderLabel.style?.color,
        ClassificationStyle.of(MoveClassification.blunder).textColor,
      );

      // All 3 action buttons sit on a single row with >= 44dp height, Retry first
      final retryRect = tester.getRect(
        find.byKey(const Key('retry_mistake_button')),
      );
      final bestRect = tester.getRect(
        find.byKey(const Key('toggle_best_line_button')),
      );
      final refRect = tester.getRect(
        find.byKey(const Key('toggle_refutation_button')),
      );
      expect(retryRect.height, greaterThanOrEqualTo(44));
      expect(bestRect.height, greaterThanOrEqualTo(44));
      expect(refRect.height, greaterThanOrEqualTo(44));
      expect(retryRect.top, closeTo(bestRect.top, 1.0));
      expect(bestRect.top, closeTo(refRect.top, 1.0));
      expect(retryRect.left, lessThan(bestRect.left));
      expect(bestRect.left, lessThan(refRect.left));
    });

    testWidgets(
        'swaps cleanly into Explore mode card with Undo, Reset, Exit, and busy notice',
        (tester) async {
      var undoCalled = false;
      var resetCalled = false;
      var exitCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(),
              gameId: 7,
              userColor: 'white',
              isExploring: true,
              exploreLineSans: const ['Nf3', 'Nc6'],
              exploreBestReplySan: 'Bb5',
              isExploreEngineBusy: false,
              onExploreUndo: () => undoCalled = true,
              onExploreReset: () => resetCalled = true,
              onExitExplore: () => exitCalled = true,
            ),
          ),
        ),
      );

      expect(find.text('Explore Mode'), findsOneWidget);
      expect(find.textContaining('Played Nf3 Nc6'), findsOneWidget);
      expect(find.textContaining('Best reply: Bb5'), findsOneWidget);
      // Original blunder explanation is cleanly swapped out (not stacked!)
      expect(find.byKey(const Key('coach_explanation_text')), findsNothing);

      await tester.tap(find.byKey(const Key('explore_undo_button')));
      await tester.tap(find.byKey(const Key('explore_reset_button')));
      await tester.tap(find.byKey(const Key('explore_exit_button')));
      expect(undoCalled, isTrue);
      expect(resetCalled, isTrue);
      expect(exitCalled, isTrue);
    });

    testWidgets(
        'renders coach_speak_button and inline Piper voice download banner when notDownloaded',
        (tester) async {
      var speakTapped = false;
      var downloadTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(),
              gameId: 7,
              userColor: 'white',
              voiceStatus: VoiceCoachStatus.notDownloaded,
              onSpeakPressed: () => speakTapped = true,
              onDownloadVoice: () => downloadTapped = true,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('coach_speak_button')), findsOneWidget);
      expect(find.byKey(const Key('coach_voice_download_banner')), findsNothing);

      await tester.tap(find.byKey(const Key('coach_speak_button')));
      await tester.pumpAndSettle();

      expect(speakTapped, isTrue);
      expect(
        find.byKey(const Key('coach_voice_download_banner')),
        findsOneWidget,
      );
      expect(
        find.textContaining('en_US-hfc_female-medium'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('coach_voice_download_button')));
      expect(downloadTapped, isTrue);

      // While downloading, banner shows progress percentage and Cancel button.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CoachCard(
              move: _makeMove(),
              gameId: 7,
              userColor: 'white',
              voiceStatus: VoiceCoachStatus.downloading,
              voiceDownloadProgress: 0.42,
              onSpeakPressed: () {},
              onCancelVoiceDownload: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('42%'), findsOneWidget);
      expect(find.byKey(const Key('coach_voice_cancel_button')), findsOneWidget);
    });
  });
}
