import 'package:flutter/material.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/template_realizer.dart';
import '../../domain/models/motif_fact.dart';
import '../../domain/models/move_classification.dart';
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
    final currentMove = move;
    if (currentMove == null) {
      return Container(
        key: const Key('coach_card'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF334155)),
        ),
        child: const Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: Color(0xFF0F172A),
              child: Icon(
                Icons.school_outlined,
                size: 18,
                color: Color(0xFF34D399),
              ),
            ),
            SizedBox(width: 12),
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
                      color: Color(0xFFF8FAFC),
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Step forward or tap the evaluation graph to inspect any move.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF94A3B8),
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
    final evalLabel = EvalBar.formatEvalLabel(
      cpWhite: currentMove.cpEvalAfter,
      mateWhite: currentMove.mateEvalAfter,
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

    return Container(
      key: const Key('coach_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isRetryingMistake
              ? const Color(0xFFF59E0B).withOpacity(0.6)
              : isShowingBestLine
                  ? const Color(0xFF10B981).withOpacity(0.6)
                  : const Color(0xFF334155),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                key: const Key('coach_classification_badge'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: style.color,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  style.symbol,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: style.foregroundColor,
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
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFF8FAFC),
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
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF334155)),
                    ),
                    child: Text(
                      evalLabel,
                      key: const Key('coach_eval_chip'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFF8FAFC),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Acc ${currentMove.moveAccuracy.round()}%',
                    key: const Key('coach_accuracy_label'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (isRetryingMistake) ...[
            _RetryFeedbackPanel(
              status: retryStatus,
              bestMoveLabel:
                  currentMove.bestMoveSan ?? currentMove.bestMoveUci ?? '',
              onShowSolution: onShowSolution,
              onExitRetry: onExitRetry,
            ),
          ] else ...[
            Text(
              explanation,
              key: const Key('coach_explanation_text'),
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: Color(0xFFE2E8F0),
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
                        foregroundColor: const Color(0xFF34D399),
                        side: BorderSide(
                          color: const Color(0xFF10B981).withOpacity(0.5),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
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
                        backgroundColor:
                            const Color(0xFFF59E0B).withOpacity(0.18),
                        foregroundColor: const Color(0xFFFBBF24),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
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
    final label = currentSan != null && currentSan!.isNotEmpty
        ? 'Best Line $stepIndex/$totalSteps · $currentSan'
        : 'Best Line $stepIndex/$totalSteps';

    return Container(
      key: const Key('pv_stepper_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF064E3B).withOpacity(0.42),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFF10B981).withOpacity(0.45),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            key: const Key('pv_prev_button'),
            onPressed: stepIndex > 0 ? onPrev : null,
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            tooltip: 'Previous best-line move',
            color: const Color(0xFFA7F3D0),
            disabledColor: const Color(0xFF475569),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
          ),
          Expanded(
            child: Text(
              label,
              key: const Key('pv_step_label'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFA7F3D0),
              ),
            ),
          ),
          IconButton(
            key: const Key('pv_next_button'),
            onPressed: stepIndex < totalSteps ? onNext : null,
            icon: const Icon(Icons.chevron_right_rounded, size: 20),
            tooltip: 'Next best-line move',
            color: const Color(0xFFA7F3D0),
            disabledColor: const Color(0xFF475569),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
          ),
          const SizedBox(width: 4),
          TextButton(
            key: const Key('toggle_best_line_button'),
            onPressed: onExit,
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFF8FAFC),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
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
    final (message, bgColor, borderColor, textColor, icon) = switch (status) {
      RetryFeedbackStatus.correct => (
          'Correct! You found the best move.',
          const Color(0xFF064E3B).withOpacity(0.55),
          const Color(0xFF10B981),
          const Color(0xFFA7F3D0),
          Icons.check_circle_rounded,
        ),
      RetryFeedbackStatus.incorrect => (
          'Not quite — try again!',
          const Color(0xFF4C0519).withOpacity(0.75),
          const Color(0xFFF43F5E),
          const Color(0xFFFECDD3),
          Icons.cancel_rounded,
        ),
      RetryFeedbackStatus.revealed => (
          'Best move: $bestMoveLabel',
          const Color(0xFF064E3B).withOpacity(0.5),
          const Color(0xFF10B981),
          const Color(0xFFA7F3D0),
          Icons.lightbulb_rounded,
        ),
      RetryFeedbackStatus.waiting => (
          'Play the best move on the board.',
          const Color(0xFF451A03).withOpacity(0.5),
          const Color(0xFFF59E0B),
          const Color(0xFFFDE68A),
          Icons.touch_app_rounded,
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          key: const Key('retry_feedback_banner'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor.withOpacity(0.6)),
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
                  foregroundColor: const Color(0xFF34D399),
                  side: BorderSide(
                    color: const Color(0xFF10B981).withOpacity(0.5),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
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
                foregroundColor: const Color(0xFFCBD5E1),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                minimumSize: Size.zero,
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
