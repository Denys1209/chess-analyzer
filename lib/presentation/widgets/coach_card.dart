import 'package:flutter/material.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/template_realizer.dart';
import '../../domain/models/motif_fact.dart';
import '../../domain/models/move_classification.dart';
import '../theme/app_palette.dart';
import 'classification_style.dart';
import 'eval_bar.dart';

/// Feedback state during interactive "Retry Mistake" mode.
enum RetryFeedbackStatus {
  waiting,
  checking,
  correct,
  correctAlternate,
  playable,
  incorrect,
  revealed,
}

/// Displays move classification, plain-English coach commentary, Best Line PV
/// stepper controls, Why It Fails refutation stepper, and Retry Mistake actions.
class CoachCard extends StatelessWidget {
  const CoachCard({
    super.key,
    required this.move,
    required this.gameId,
    required this.userColor,
    this.templateRealizer,
    this.displayCpWhite,
    this.displayMateWhite,
    this.displayIsWhiteToMove,
    this.isShowingBestLine = false,
    this.pvStepIndex = 0,
    this.pvTotalSteps = 0,
    this.pvCurrentSan,
    this.onToggleBestLine,
    this.onPvPrev,
    this.onPvNext,
    this.isShowingRefutation = false,
    this.refutationStepIndex = 0,
    this.refutationTotalSteps = 0,
    this.refutationCurrentSan,
    this.onToggleRefutation,
    this.onRefutationPrev,
    this.onRefutationNext,
    this.isRetryingMistake = false,
    this.retryStatus = RetryFeedbackStatus.waiting,
    this.retryAlternateSan,
    this.onStartRetry,
    this.onExitRetry,
    this.onShowSolution,
    this.isQuizHidden = false,
    this.onRevealQuiz,
  });

  /// Currently selected move (`null` at starting position ply `0`).
  final Move? move;

  /// Database ID of the game (used as deterministic seed for [TemplateRealizer]).
  final int gameId;

  /// Synced user's color (`"white"` or `"black"`).
  final String userColor;

  /// Realizer for generating plain-English explanations from `motifFactsJson`.
  final TemplateRealizer? templateRealizer;

  /// Optional override centipawn evaluation displayed in the eval chip
  /// (e.g. `cpEvalBefore` during Retry Mistake or Show Best Line mode).
  final int? displayCpWhite;

  /// Optional override mate evaluation displayed in the eval chip.
  final int? displayMateWhite;

  /// Optional side-to-move flag for the displayed evaluation position.
  final bool? displayIsWhiteToMove;

  /// Whether PV preview ("Show Best Line") is currently active.
  final bool isShowingBestLine;

  /// Current step index within the best-line PV (`0..pvTotalSteps`).
  final int pvStepIndex;

  /// Total number of moves in the best-line PV.
  final int pvTotalSteps;

  /// Optional SAN of the currently stepped PV move.
  final String? pvCurrentSan;

  /// Toggles "Show Best Line" / "Exit Line".
  final VoidCallback? onToggleBestLine;

  /// Steps backward along the PV.
  final VoidCallback? onPvPrev;

  /// Steps forward along the PV.
  final VoidCallback? onPvNext;

  /// Whether "Why It Fails" refutation PV preview is currently active.
  final bool isShowingRefutation;

  /// Current step index within the refutation PV (`0..refutationTotalSteps`).
  final int refutationStepIndex;

  /// Total number of moves in the refutation PV.
  final int refutationTotalSteps;

  /// Optional SAN of the currently stepped refutation move.
  final String? refutationCurrentSan;

  /// Toggles "Why It Fails" / "Exit Line".
  final VoidCallback? onToggleRefutation;

  /// Steps backward along the refutation PV.
  final VoidCallback? onRefutationPrev;

  /// Steps forward along the refutation PV.
  final VoidCallback? onRefutationNext;

  /// Whether "Retry Mistake" interactive mode is active.
  final bool isRetryingMistake;

  /// Feedback status shown during Retry Mistake mode.
  final RetryFeedbackStatus retryStatus;

  /// Optional SAN of an accepted alternate excellent move during Retry Mistake.
  final String? retryAlternateSan;

  /// Starts Retry Mistake mode on the current move.
  final VoidCallback? onStartRetry;

  /// Exits Retry Mistake mode.
  final VoidCallback? onExitRetry;

  /// Reveals the engine's best move during Retry Mistake mode.
  final VoidCallback? onShowSolution;

  /// When `true`, hides classification, eval, and commentary so Quiz mode
  /// does not spoil a mistake before the user retries it.
  final bool isQuizHidden;

  /// Reveals the hidden analysis for the current move in Quiz mode.
  final VoidCallback? onRevealQuiz;

  /// Returns `true` when [move] is an error (`inaccuracy`, `mistake`, `miss`,
  /// or `blunder`) with a non-empty `refutationPvUci`.
  static bool canShowRefutation(Move move) {
    final cls = MoveClassification.fromDbValue(move.classification);
    final isErrorMove = cls == MoveClassification.inaccuracy ||
        cls == MoveClassification.mistake ||
        cls == MoveClassification.miss ||
        cls == MoveClassification.blunder;
    if (!isErrorMove) return false;
    return (move.refutationPvUci?.trim().isNotEmpty ?? false);
  }

  /// Returns `true` when [move] is a user-played `mistake`, `blunder`, or
  /// `miss` that has a valid engine best move to retry.
  static bool canRetryMove({
    required Move move,
    required String userColor,
  }) {
    final normalizedColor = userColor.trim().toLowerCase();
    final isWhiteMove = move.ply.isOdd;
    final isUserMove =
        (normalizedColor == 'white' && isWhiteMove) ||
        (normalizedColor == 'black' && !isWhiteMove);
    if (!isUserMove) return false;

    final cls = MoveClassification.fromDbValue(move.classification);
    final isErrorMove = cls == MoveClassification.mistake ||
        cls == MoveClassification.blunder ||
        cls == MoveClassification.miss;
    if (!isErrorMove) return false;

    final bestUci = move.bestMoveUci?.trim() ?? '';
    return bestUci.length >= 4;
  }

  /// Renders plain-English commentary from [move.motifFactsJson] using
  /// [templateRealizer].
  static String renderExplanation({
    required Move move,
    required int gameId,
    TemplateRealizer? templateRealizer,
    bool isUserMove = true,
    String? moverLabel,
  }) {
    final classification = MoveClassification.fromDbValue(move.classification);
    MotifFact fact;
    final rawJson = move.motifFactsJson;
    if (rawJson != null && rawJson.trim().isNotEmpty) {
      try {
        fact = MotifFact.fromJsonString(rawJson);
      } catch (_) {
        fact = MotifFact(
          motif: MotifType.positionalFallback,
          playedSan: move.sanMove,
          bestSan: move.bestMoveSan,
        );
      }
    } else {
      fact = MotifFact(
        motif: MotifType.positionalFallback,
        playedSan: move.sanMove,
        bestSan: move.bestMoveSan,
      );
    }

    if (templateRealizer != null) {
      return templateRealizer.realize(
        classification: classification,
        fact: fact,
        gameId: gameId,
        ply: move.ply,
        isUserMove: isUserMove,
        moverLabel: moverLabel,
      );
    }

    final bestPart = (move.bestMoveSan != null &&
            move.bestMoveSan!.isNotEmpty &&
            move.bestMoveSan != move.sanMove)
        ? ' Best was ${move.bestMoveSan}.'
        : '';
    return '${move.sanMove} is classified as ${classification.label.toLowerCase()}.$bestPart';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final currentMove = move;
    if (currentMove == null) {
      return Container(
        key: const Key('coach_card'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: palette.background,
              child: Icon(
                Icons.school_outlined,
                size: 18,
                color: palette.emeraldLight,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Starting Position',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Step forward or tap the evaluation graph to inspect any move.',
                    style: TextStyle(
                      fontSize: 13,
                      color: palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final classification =
        MoveClassification.fromDbValue(currentMove.classification);
    final style = ClassificationStyle.of(classification);
    final hasDisplayEvalOverride =
        displayCpWhite != null || displayMateWhite != null;
    final evalLabel = EvalBar.formatEvalLabel(
      cpWhite: hasDisplayEvalOverride
          ? displayCpWhite
          : currentMove.cpEvalAfter,
      mateWhite: hasDisplayEvalOverride
          ? displayMateWhite
          : currentMove.mateEvalAfter,
      isWhiteToMove: displayIsWhiteToMove,
    );
    final moveNumber = (currentMove.ply + 1) ~/ 2;
    final movePrefix = currentMove.ply.isOdd ? '$moveNumber.' : '$moveNumber...';
    final normalizedUserColor = userColor.trim().toLowerCase();
    final isWhiteMove = currentMove.ply.isOdd;
    final isUserMove = (normalizedUserColor == 'white' && isWhiteMove) ||
        (normalizedUserColor == 'black' && !isWhiteMove);
    final explanation = renderExplanation(
      move: currentMove,
      gameId: gameId,
      templateRealizer: templateRealizer,
      isUserMove: isUserMove,
      moverLabel: isWhiteMove ? 'White' : 'Black',
    );

    final hasBestLine = (currentMove.bestPvUci?.trim().isNotEmpty ?? false) ||
        (currentMove.bestMoveUci?.trim().length ?? 0) >= 4;
    final hasRefutation = canShowRefutation(currentMove);
    final showRetryButton =
        canRetryMove(move: currentMove, userColor: userColor);

    final Widget? evalSwingChip = (!isQuizHidden &&
            !isRetryingMistake &&
            !isShowingBestLine &&
            !isShowingRefutation &&
            currentMove.cpEvalBefore != null &&
            currentMove.cpEvalAfter != null)
        ? _buildEvalSwingChip(
            palette: palette,
            isWhiteMove: currentMove.ply.isOdd,
            cpBefore: currentMove.cpEvalBefore!,
            cpAfter: currentMove.cpEvalAfter!,
          )
        : null;

    final Widget bodyContent = isRetryingMistake
        ? _RetryFeedbackPanel(
            key: ValueKey('retry_${currentMove.ply}_${retryStatus.name}'),
            status: retryStatus,
            bestMoveLabel:
                currentMove.bestMoveSan ?? currentMove.bestMoveUci ?? '',
            alternateSan: retryAlternateSan,
            onShowSolution: onShowSolution,
            onExitRetry: onExitRetry,
          )
        : isQuizHidden
            ? _QuizPromptPanel(
                key: ValueKey('quiz_${currentMove.ply}'),
                onStartRetry: onStartRetry,
                onRevealQuiz: onRevealQuiz,
              )
            : Column(
                key: ValueKey(
                  'commentary_${currentMove.ply}_${isShowingBestLine}_${pvStepIndex}_${isShowingRefutation}_$refutationStepIndex',
                ),
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    explanation,
                    key: const Key('coach_explanation_text'),
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: palette.textSecondary,
                    ),
                  ),
                  if (isShowingBestLine) ...[
                    const SizedBox(height: 12),
                    _PvStepperBar(
                      barKey: const Key('pv_stepper_bar'),
                      prevKey: const Key('pv_prev_button'),
                      nextKey: const Key('pv_next_button'),
                      labelKey: const Key('pv_step_label'),
                      exitKey: const Key('toggle_best_line_button'),
                      titlePrefix: 'Best Line',
                      prevTooltip: 'Previous best-line move',
                      nextTooltip: 'Next best-line move',
                      stepIndex: pvStepIndex,
                      totalSteps: pvTotalSteps,
                      currentSan: pvCurrentSan,
                      backgroundColor:
                          palette.emeraldDarkBg.withValues(alpha: 0.42),
                      borderColor: palette.emerald.withValues(alpha: 0.45),
                      accentTextColor: palette.emeraldText,
                      onPrev: onPvPrev,
                      onNext: onPvNext,
                      onExit: onToggleBestLine,
                    ),
                  ] else if (isShowingRefutation) ...[
                    const SizedBox(height: 12),
                    _PvStepperBar(
                      barKey: const Key('refutation_stepper_bar'),
                      prevKey: const Key('refutation_prev_button'),
                      nextKey: const Key('refutation_next_button'),
                      labelKey: const Key('refutation_step_label'),
                      exitKey: const Key('toggle_refutation_button'),
                      titlePrefix: 'Why It Fails',
                      prevTooltip: 'Previous refutation move',
                      nextTooltip: 'Next refutation move',
                      stepIndex: refutationStepIndex,
                      totalSteps: refutationTotalSteps,
                      currentSan: refutationCurrentSan,
                      backgroundColor:
                          palette.errorDarkBg.withValues(alpha: 0.55),
                      borderColor: palette.errorRose.withValues(alpha: 0.55),
                      accentTextColor: palette.errorText,
                      onPrev: onRefutationPrev,
                      onNext: onRefutationNext,
                      onExit: onToggleRefutation,
                    ),
                  ] else if (hasBestLine ||
                      hasRefutation ||
                      showRetryButton) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (hasBestLine)
                          OutlinedButton.icon(
                            key: const Key('toggle_best_line_button'),
                            onPressed: onToggleBestLine,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: palette.emeraldLight,
                              side: BorderSide(
                                color: palette.emerald.withValues(alpha: 0.5),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              minimumSize: const Size(48, 48),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.route_rounded, size: 16),
                            label: const Text(
                              'Show Best Line',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (hasRefutation)
                          OutlinedButton.icon(
                            key: const Key('toggle_refutation_button'),
                            onPressed: onToggleRefutation,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: palette.errorText,
                              side: BorderSide(
                                color:
                                    palette.errorRose.withValues(alpha: 0.55),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              minimumSize: const Size(48, 48),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(
                              Icons.bolt_rounded,
                              size: 16,
                            ),
                            label: const Text(
                              'Why It Fails',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (showRetryButton)
                          FilledButton.tonalIcon(
                            key: const Key('retry_mistake_button'),
                            onPressed: onStartRetry,
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  palette.amber.withValues(alpha: 0.18),
                              foregroundColor: palette.amberLight,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              minimumSize: const Size(48, 48),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.replay_rounded, size: 16),
                            label: const Text(
                              'Retry Mistake',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              );

    // Ensure "Good" classification label has clear contrast on #1E293B.
    final labelColor = classification == MoveClassification.good
        ? palette.textSubtle
        : style.color;

    return Container(
      key: const Key('coach_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isRetryingMistake || isQuizHidden
              ? palette.amber.withValues(alpha: 0.6)
              : isShowingRefutation
                  ? palette.errorRose.withValues(alpha: 0.6)
                  : isShowingBestLine
                      ? palette.emerald.withValues(alpha: 0.6)
                      : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Semantics(
                label: isQuizHidden
                    ? 'Quiz mode: mistake hidden'
                    : 'Move classification: ${style.label}',
                child: Container(
                  key: const Key('coach_classification_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isQuizHidden ? palette.amber : style.color,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: isQuizHidden
                      ? const Icon(
                          Icons.quiz_rounded,
                          size: 16,
                          color: Color(0xFF451A03),
                        )
                      : (style.icon != null
                          ? Icon(
                              style.icon,
                              size: 16,
                              color: style.foregroundColor,
                            )
                          : Text(
                              style.symbol,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: style.foregroundColor,
                              ),
                            )),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$movePrefix ${currentMove.sanMove}',
                      key: const Key('coach_move_san'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                    Text(
                      isQuizHidden ? 'Quiz · Find the Best Move' : style.label,
                      key: const Key('coach_classification_label'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isQuizHidden ? palette.amberLight : labelColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isQuizHidden) ...[
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (evalSwingChip != null) ...[
                          evalSwingChip,
                          const SizedBox(width: 6),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: palette.background,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: palette.border),
                          ),
                          child: Text(
                            evalLabel,
                            key: const Key('coach_eval_chip'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Acc ${currentMove.moveAccuracy.round()}%',
                      key: const Key('coach_accuracy_label'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              child: bodyContent,
            ),
          ),
        ],
      ),
    );
  }

  static Widget? _buildEvalSwingChip({
    required AppPalette palette,
    required bool isWhiteMove,
    required int cpBefore,
    required int cpAfter,
  }) {
    final deltaCp = isWhiteMove ? (cpAfter - cpBefore) : (cpBefore - cpAfter);
    final deltaPawns = deltaCp / 100.0;
    if (deltaPawns.abs() < 0.2) return null;

    final isDrop = deltaPawns < 0;
    final arrow = isDrop ? '▼' : '▲';
    final bgColor = isDrop
        ? palette.errorDarkBg.withValues(alpha: 0.7)
        : palette.emeraldDarkBg.withValues(alpha: 0.6);
    final borderColor = isDrop
        ? palette.blunderRed.withValues(alpha: 0.55)
        : palette.emerald.withValues(alpha: 0.5);
    final textColor = isDrop ? palette.errorText : palette.emeraldText;

    return Container(
      key: const Key('coach_eval_swing_chip'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        '$arrow ${deltaPawns.abs().toStringAsFixed(1)}',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}

class _PvStepperBar extends StatelessWidget {
  const _PvStepperBar({
    required this.barKey,
    required this.prevKey,
    required this.nextKey,
    required this.labelKey,
    required this.exitKey,
    required this.titlePrefix,
    required this.prevTooltip,
    required this.nextTooltip,
    required this.stepIndex,
    required this.totalSteps,
    required this.currentSan,
    required this.backgroundColor,
    required this.borderColor,
    required this.accentTextColor,
    required this.onPrev,
    required this.onNext,
    required this.onExit,
  });

  final Key barKey;
  final Key prevKey;
  final Key nextKey;
  final Key labelKey;
  final Key exitKey;
  final String titlePrefix;
  final String prevTooltip;
  final String nextTooltip;
  final int stepIndex;
  final int totalSteps;
  final String? currentSan;
  final Color backgroundColor;
  final Color borderColor;
  final Color accentTextColor;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final label = currentSan != null && currentSan!.isNotEmpty
        ? '$titlePrefix $stepIndex/$totalSteps · $currentSan'
        : '$titlePrefix $stepIndex/$totalSteps';

    return Container(
      key: barKey,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          IconButton(
            key: prevKey,
            onPressed: stepIndex > 0 ? onPrev : null,
            icon: const Icon(Icons.chevron_left_rounded, size: 22),
            tooltip: prevTooltip,
            color: accentTextColor,
            disabledColor: palette.disabled,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: EdgeInsets.zero,
          ),
          Expanded(
            child: Text(
              label,
              key: labelKey,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: accentTextColor,
              ),
            ),
          ),
          IconButton(
            key: nextKey,
            onPressed: stepIndex < totalSteps ? onNext : null,
            icon: const Icon(Icons.chevron_right_rounded, size: 22),
            tooltip: nextTooltip,
            color: accentTextColor,
            disabledColor: palette.disabled,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: EdgeInsets.zero,
          ),
          const SizedBox(width: 4),
          TextButton(
            key: exitKey,
            onPressed: onExit,
            style: TextButton.styleFrom(
              foregroundColor: palette.textPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Exit Line',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuizPromptPanel extends StatelessWidget {
  const _QuizPromptPanel({
    super.key,
    required this.onStartRetry,
    required this.onRevealQuiz,
  });

  final VoidCallback? onStartRetry;
  final VoidCallback? onRevealQuiz;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      key: const Key('coach_quiz_prompt'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'You made a mistake here. Try finding a better move before viewing the engine analysis.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.45,
            color: palette.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              key: const Key('retry_mistake_button'),
              onPressed: onStartRetry,
              style: FilledButton.styleFrom(
                backgroundColor: palette.amber.withValues(alpha: 0.2),
                foregroundColor: palette.amberLight,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.replay_rounded, size: 16),
              label: const Text(
                'Try Better Move',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
            OutlinedButton.icon(
              key: const Key('quiz_reveal_button'),
              onPressed: onRevealQuiz,
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.textSubtle,
                side: BorderSide(color: palette.border),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.visibility_outlined, size: 16),
              label: const Text(
                'Reveal Analysis',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RetryFeedbackPanel extends StatelessWidget {
  const _RetryFeedbackPanel({
    super.key,
    required this.status,
    required this.bestMoveLabel,
    required this.alternateSan,
    required this.onShowSolution,
    required this.onExitRetry,
  });

  final RetryFeedbackStatus status;
  final String bestMoveLabel;
  final String? alternateSan;
  final VoidCallback? onShowSolution;
  final VoidCallback? onExitRetry;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final (message, bgColor, borderColor, textColor, icon) = switch (status) {
      RetryFeedbackStatus.correct => (
          'Correct! You found the best move.',
          palette.emeraldDarkBg.withValues(alpha: 0.55),
          palette.emerald,
          palette.emeraldText,
          Icons.check_circle_rounded,
        ),
      RetryFeedbackStatus.correctAlternate => (
          alternateSan != null && alternateSan!.isNotEmpty
              ? 'Great find! $alternateSan is also an excellent move.'
              : 'Great find! That is also an excellent move.',
          palette.emeraldDarkBg.withValues(alpha: 0.55),
          palette.emerald,
          palette.emeraldText,
          Icons.check_circle_rounded,
        ),
      RetryFeedbackStatus.checking => (
          'Checking your move with Stockfish...',
          palette.background,
          palette.sky,
          palette.textSecondary,
          Icons.hourglass_top_rounded,
        ),
      RetryFeedbackStatus.playable => (
          'Playable, but there is an even stronger move — try again!',
          palette.amberDarkBg.withValues(alpha: 0.55),
          palette.amber,
          palette.amberText,
          Icons.info_outline_rounded,
        ),
      RetryFeedbackStatus.incorrect => (
          'Not quite — try again!',
          palette.errorDarkBg.withValues(alpha: 0.75),
          palette.errorRose,
          palette.errorText,
          Icons.cancel_rounded,
        ),
      RetryFeedbackStatus.revealed => (
          'Best move: $bestMoveLabel',
          palette.emeraldDarkBg.withValues(alpha: 0.5),
          palette.emerald,
          palette.emeraldText,
          Icons.lightbulb_rounded,
        ),
      RetryFeedbackStatus.waiting => (
          'Play the best move on the board.',
          palette.amberDarkBg.withValues(alpha: 0.5),
          palette.amber,
          palette.amberText,
          Icons.touch_app_rounded,
        ),
    };

    final isSolved = status == RetryFeedbackStatus.correct ||
        status == RetryFeedbackStatus.correctAlternate ||
        status == RetryFeedbackStatus.revealed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          label: message,
          child: Container(
            key: const Key('retry_feedback_banner'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor.withValues(alpha: 0.6)),
            ),
            child: Row(
              children: [
                Icon(icon, size: 18, color: borderColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    key: const Key('retry_feedback_text'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!isSolved)
              OutlinedButton.icon(
                key: const Key('retry_show_solution_button'),
                onPressed: onShowSolution,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.emeraldLight,
                  side: BorderSide(
                    color: palette.emerald.withValues(alpha: 0.5),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.lightbulb_outline_rounded, size: 16),
                label: const Text(
                  'Show Solution',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            TextButton.icon(
              key: const Key('retry_exit_button'),
              onPressed: onExitRetry,
              style: TextButton.styleFrom(
                foregroundColor: palette.textSubtle,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.close_rounded, size: 16),
              label: const Text(
                'Exit Retry',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
