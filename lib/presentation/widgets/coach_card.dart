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
  correct,
  incorrect,
  revealed,
}

/// Displays move classification, plain-English coach commentary, Best Line PV
/// stepper controls, and Retry Mistake actions.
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
    this.isRetryingMistake = false,
    this.retryStatus = RetryFeedbackStatus.waiting,
    this.onStartRetry,
    this.onExitRetry,
    this.onShowSolution,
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

  /// Whether "Retry Mistake" interactive mode is active.
  final bool isRetryingMistake;

  /// Feedback status shown during Retry Mistake mode.
  final RetryFeedbackStatus retryStatus;

  /// Starts Retry Mistake mode on the current move.
  final VoidCallback? onStartRetry;

  /// Exits Retry Mistake mode.
  final VoidCallback? onExitRetry;

  /// Reveals the engine's best move during Retry Mistake mode.
  final VoidCallback? onShowSolution;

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
    final explanation = renderExplanation(
      move: currentMove,
      gameId: gameId,
      templateRealizer: templateRealizer,
    );

    final hasBestLine = (currentMove.bestPvUci?.trim().isNotEmpty ?? false) ||
        (currentMove.bestMoveUci?.trim().length ?? 0) >= 4;
    final showRetryButton =
        canRetryMove(move: currentMove, userColor: userColor);

    final Widget bodyContent = isRetryingMistake
        ? _RetryFeedbackPanel(
            key: ValueKey('retry_${currentMove.ply}_${retryStatus.name}'),
            status: retryStatus,
            bestMoveLabel:
                currentMove.bestMoveSan ?? currentMove.bestMoveUci ?? '',
            onShowSolution: onShowSolution,
            onExitRetry: onExitRetry,
          )
        : Column(
            key: ValueKey(
              'commentary_${currentMove.ply}_${isShowingBestLine}_$pvStepIndex',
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
                  stepIndex: pvStepIndex,
                  totalSteps: pvTotalSteps,
                  currentSan: pvCurrentSan,
                  onPrev: onPvPrev,
                  onNext: onPvNext,
                  onExit: onToggleBestLine,
                ),
              ] else if (hasBestLine || showRetryButton) ...[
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
                    if (showRetryButton)
                      FilledButton.tonalIcon(
                        key: const Key('retry_mistake_button'),
                        onPressed: onStartRetry,
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.amber.withValues(alpha: 0.18),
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

    return Container(
      key: const Key('coach_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isRetryingMistake
              ? palette.amber.withValues(alpha: 0.6)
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
                label: 'Move classification: ${style.label}',
                child: Container(
                  key: const Key('coach_classification_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: style.color,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: style.icon != null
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
                        ),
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
                      style.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: style.color,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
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
          ),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: bodyContent,
          ),
        ],
      ),
    );
  }
}

class _PvStepperBar extends StatelessWidget {
  const _PvStepperBar({
    required this.stepIndex,
    required this.totalSteps,
    required this.currentSan,
    required this.onPrev,
    required this.onNext,
    required this.onExit,
  });

  final int stepIndex;
  final int totalSteps;
  final String? currentSan;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final label = currentSan != null && currentSan!.isNotEmpty
        ? 'Best Line $stepIndex/$totalSteps · $currentSan'
        : 'Best Line $stepIndex/$totalSteps';

    return Container(
      key: const Key('pv_stepper_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: palette.emeraldDarkBg.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: palette.emerald.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            key: const Key('pv_prev_button'),
            onPressed: stepIndex > 0 ? onPrev : null,
            icon: const Icon(Icons.chevron_left_rounded, size: 22),
            tooltip: 'Previous best-line move',
            color: palette.emeraldText,
            disabledColor: palette.disabled,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: EdgeInsets.zero,
          ),
          Expanded(
            child: Text(
              label,
              key: const Key('pv_step_label'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: palette.emeraldText,
              ),
            ),
          ),
          IconButton(
            key: const Key('pv_next_button'),
            onPressed: stepIndex < totalSteps ? onNext : null,
            icon: const Icon(Icons.chevron_right_rounded, size: 22),
            tooltip: 'Next best-line move',
            color: palette.emeraldText,
            disabledColor: palette.disabled,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: EdgeInsets.zero,
          ),
          const SizedBox(width: 4),
          TextButton(
            key: const Key('toggle_best_line_button'),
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

class _RetryFeedbackPanel extends StatelessWidget {
  const _RetryFeedbackPanel({
    super.key,
    required this.status,
    required this.bestMoveLabel,
    required this.onShowSolution,
    required this.onExitRetry,
  });

  final RetryFeedbackStatus status;
  final String bestMoveLabel;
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
            if (status != RetryFeedbackStatus.correct &&
                status != RetryFeedbackStatus.revealed)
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
