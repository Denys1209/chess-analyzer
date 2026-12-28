import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/coach/puzzle_evaluator.dart';
import '../../domain/coach/template_realizer.dart';
import '../../domain/engine/chess_rules.dart';
import '../../domain/models/insights_models.dart';
import '../../domain/models/move_classification.dart';
import '../providers/app_providers.dart';
import '../theme/app_palette.dart';
import '../widgets/classification_style.dart';
import '../widgets/coach_card.dart';
import '../widgets/review_board.dart';

enum _PuzzleStatus {
  waiting,
  checking,
  playable,
  incorrect,
  correct,
  correctAlternate,
  revealed,
}

enum _LearningTab {
  unsolved,
  solved,
}

/// Dedicated Learning screen hosting the Personal Mistake Puzzle Trainer with
/// persistent SQLite-backed **To Solve** and **Solved** queues, animated game
/// mistake replays, and multi-solution engine verification.
class LearningScreen extends ConsumerStatefulWidget {
  const LearningScreen({super.key});

  @override
  ConsumerState<LearningScreen> createState() => _LearningScreenState();
}

class _LearningScreenState extends ConsumerState<LearningScreen> {
  static const PuzzleMoveEvaluator _evaluator = PuzzleMoveEvaluator();
  static const Duration _mistakePreviewDuration = Duration(milliseconds: 950);

  _LearningTab _activeTab = _LearningTab.unsolved;
  int _currentPuzzleIndex = 0;
  int? _activePuzzleMoveId;
  int? _autoReplayedMoveId;
  MistakePuzzle? _justSolvedPuzzle;
  _PuzzleStatus _puzzleStatus = _PuzzleStatus.waiting;
  String? _acceptedAlternateSan;
  bool _showHint = false;
  bool _isReplayingMistake = false;
  String? _puzzleBoardFen;
  String? _puzzleLastMoveUci;
  bool _isDraggingBoard = false;
  Timer? _replayTimer;
  Timer? _replayDelayTimer;
  int _evalAttemptGeneration = 0;

  String _userKey(String username) => username.trim().toLowerCase();

  @override
  void dispose() {
    _cancelReplayTimers();
    super.dispose();
  }

  void _cancelReplayTimers() {
    _replayDelayTimer?.cancel();
    _replayDelayTimer = null;
    _replayTimer?.cancel();
    _replayTimer = null;
  }

  void _resetPuzzleState() {
    _cancelReplayTimers();
    _evalAttemptGeneration++;
    _currentPuzzleIndex = 0;
    _activePuzzleMoveId = null;
    _autoReplayedMoveId = null;
    _justSolvedPuzzle = null;
    _puzzleStatus = _PuzzleStatus.waiting;
    _acceptedAlternateSan = null;
    _showHint = false;
    _isReplayingMistake = false;
    _puzzleBoardFen = null;
    _puzzleLastMoveUci = null;
    _isDraggingBoard = false;
  }

  /// Briefly animates the move the user actually played in the game
  /// (`fenBefore` -> `fenAfter` with mistake highlight/badge -> `fenBefore`)
  /// so they immediately see what happened before finding a better move.
  void _triggerMistakeReplay(
    MistakePuzzle puzzle, {
    bool immediate = false,
  }) {
    final moveUci = puzzle.move.uciMove.trim();
    if (moveUci.length < 4 || puzzle.move.fenAfter == puzzle.move.fenBefore) {
      return;
    }
    _cancelReplayTimers();
    _autoReplayedMoveId = puzzle.move.id;

    void showMistakeFrame() {
      if (!mounted) return;
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _isReplayingMistake = true;
        _showHint = false;
        _puzzleStatus = _PuzzleStatus.waiting;
        _puzzleBoardFen = puzzle.move.fenAfter;
        _puzzleLastMoveUci = moveUci;
      });
      _replayTimer = Timer(_mistakePreviewDuration, () {
        if (!mounted || _activePuzzleMoveId != puzzle.move.id) return;
        setState(() {
          _isReplayingMistake = false;
          _puzzleBoardFen = puzzle.move.fenBefore;
          _puzzleLastMoveUci = null;
        });
      });
    }

    if (immediate) {
      // Brief pause at fenBefore so chessground visibly slides the piece to fenAfter.
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _isReplayingMistake = true;
        _showHint = false;
        _puzzleStatus = _PuzzleStatus.waiting;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
      });
      _replayDelayTimer = Timer(const Duration(milliseconds: 120), showMistakeFrame);
    } else {
      _replayDelayTimer = Timer(const Duration(milliseconds: 180), showMistakeFrame);
    }
  }

  Future<void> _handlePuzzleMovePlayed(
    String activeUsername,
    MistakePuzzle puzzle,
    String playedUci,
  ) async {
    if (_isReplayingMistake) return;
    final isSame = _activePuzzleMoveId == puzzle.move.id;
    final currentStatus = isSame ? _puzzleStatus : _PuzzleStatus.waiting;
    if (currentStatus == _PuzzleStatus.correct ||
        currentStatus == _PuzzleStatus.correctAlternate ||
        currentStatus == _PuzzleStatus.revealed ||
        currentStatus == _PuzzleStatus.checking) {
      return;
    }

    _cancelReplayTimers();
    final attemptGen = ++_evalAttemptGeneration;

    final actual = playedUci.trim().toLowerCase();
    final expected = (puzzle.move.bestMoveUci ?? '').trim().toLowerCase();
    final gameBlunder = puzzle.move.uciMove.trim().toLowerCase();
    final needsAsyncEngineCheck = actual.isNotEmpty &&
        actual != expected &&
        actual != gameBlunder &&
        (puzzle.move.cpEvalBefore != null ||
            puzzle.move.mateEvalBefore != null) &&
        !ref.read(analysisControllerProvider).isBusy;

    if (needsAsyncEngineCheck && mounted) {
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _puzzleStatus = _PuzzleStatus.checking;
        _isDraggingBoard = false;
      });
    }

    final result = await _evaluator.evaluateAttempt(
      puzzle: puzzle,
      playedUci: playedUci,
      engine: needsAsyncEngineCheck ? ref.read(chessEngineProvider) : null,
      canUseEngine: needsAsyncEngineCheck,
    );

    if (!mounted || attemptGen != _evalAttemptGeneration) return;

    if (result.isAccepted) {
      unawaited(HapticFeedback.mediumImpact());
      unawaited(
        ref.read(appDatabaseProvider).markPuzzleSolved(
              moveId: puzzle.move.id,
              username: activeUsername,
            ),
      );
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _justSolvedPuzzle = puzzle;
        _puzzleStatus = result.verdict == PuzzleMoveVerdict.alternateExcellent
            ? _PuzzleStatus.correctAlternate
            : _PuzzleStatus.correct;
        _acceptedAlternateSan = result.playedSan;
        _showHint = false;
        _isReplayingMistake = false;
        _puzzleBoardFen = result.afterFen ?? puzzle.move.fenBefore;
        _puzzleLastMoveUci = result.playedUci;
        _isDraggingBoard = false;
      });
    } else if (result.verdict == PuzzleMoveVerdict.playableButWeaker) {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _puzzleStatus = _PuzzleStatus.playable;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
        _isDraggingBoard = false;
      });
    } else {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _puzzleStatus = _PuzzleStatus.incorrect;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
        _isDraggingBoard = false;
      });
    }
  }

  void _showPuzzleHint(MistakePuzzle puzzle) {
    final isSame = _activePuzzleMoveId == puzzle.move.id;
    final currentStatus = isSame ? _puzzleStatus : _PuzzleStatus.waiting;
    if (currentStatus == _PuzzleStatus.correct ||
        currentStatus == _PuzzleStatus.correctAlternate ||
        currentStatus == _PuzzleStatus.revealed ||
        currentStatus == _PuzzleStatus.checking) {
      return;
    }
    _cancelReplayTimers();
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _activePuzzleMoveId = puzzle.move.id;
      _isReplayingMistake = false;
      _puzzleStatus = _PuzzleStatus.waiting;
      _puzzleBoardFen = puzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
      _showHint = true;
    });
  }

  void _revealPuzzleSolution(MistakePuzzle puzzle) {
    _cancelReplayTimers();
    _evalAttemptGeneration++;
    unawaited(HapticFeedback.selectionClick());
    final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
    final solvedFen = bestUci.length >= 4
        ? applyUciMoveRules(puzzle.move.fenBefore, bestUci)
        : null;
    setState(() {
      _activePuzzleMoveId = puzzle.move.id;
      _isReplayingMistake = false;
      _puzzleStatus = _PuzzleStatus.revealed;
      _showHint = false;
      _puzzleBoardFen = solvedFen ?? puzzle.move.fenBefore;
      _puzzleLastMoveUci = bestUci.length >= 4 ? bestUci : null;
      _isDraggingBoard = false;
    });
  }

  void _advancePuzzle(List<MistakePuzzle> unsolvedPuzzles, int safeIndex) {
    _cancelReplayTimers();
    _evalAttemptGeneration++;
    unawaited(HapticFeedback.selectionClick());
    if (_justSolvedPuzzle != null) {
      final nextIndex = unsolvedPuzzles.isEmpty
          ? 0
          : safeIndex.clamp(0, unsolvedPuzzles.length - 1);
      final nextPuzzle =
          unsolvedPuzzles.isEmpty ? null : unsolvedPuzzles[nextIndex];
      setState(() {
        _justSolvedPuzzle = null;
        _currentPuzzleIndex = nextIndex;
        _activePuzzleMoveId = nextPuzzle?.move.id;
        _autoReplayedMoveId = null;
        _puzzleStatus = _PuzzleStatus.waiting;
        _acceptedAlternateSan = null;
        _showHint = false;
        _isReplayingMistake = false;
        _puzzleBoardFen = nextPuzzle?.move.fenBefore;
        _puzzleLastMoveUci = null;
        _isDraggingBoard = false;
      });
      return;
    }

    if (unsolvedPuzzles.isEmpty) return;
    final nextIndex = (safeIndex + 1) % unsolvedPuzzles.length;
    final nextPuzzle = unsolvedPuzzles[nextIndex];
    setState(() {
      _currentPuzzleIndex = nextIndex;
      _activePuzzleMoveId = nextPuzzle.move.id;
      _autoReplayedMoveId = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _acceptedAlternateSan = null;
      _showHint = false;
      _isReplayingMistake = false;
      _puzzleBoardFen = nextPuzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
      _isDraggingBoard = false;
    });
  }

  Future<void> _practiceAgain(MistakePuzzle puzzle) async {
    _cancelReplayTimers();
    _evalAttemptGeneration++;
    unawaited(HapticFeedback.selectionClick());
    await ref.read(appDatabaseProvider).unmarkPuzzleSolved(puzzle.move.id);
    if (!mounted) return;
    setState(() {
      _activeTab = _LearningTab.unsolved;
      _justSolvedPuzzle = null;
      _activePuzzleMoveId = puzzle.move.id;
      _autoReplayedMoveId = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _acceptedAlternateSan = null;
      _showHint = false;
      _isReplayingMistake = false;
      _puzzleBoardFen = puzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    ref.listen<String>(activeUsernameProvider, (previous, next) {
      if (previous != null && _userKey(previous) != _userKey(next)) {
        setState(_resetPuzzleState);
      }
    });

    final activeUsername = ref.watch(activeUsernameProvider);
    final summaryAsync = ref.watch(insightsSummaryProvider);
    final realizer = ref.watch(templateRealizerProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: palette.emerald.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: palette.emerald.withValues(alpha: 0.4),
                ),
              ),
              child: Icon(
                Icons.school_rounded,
                size: 18,
                color: palette.emeraldLight,
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'Learning',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (activeUsername.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    activeUsername,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palette.emeraldLight,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: summaryAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Failed to load puzzles: $error',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.errorText),
                ),
              ),
            ),
            data: (summary) {
              if (activeUsername.isEmpty || summary.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const SizedBox(height: 24),
                    _EmptyLearningState(activeUsername: activeUsername),
                  ],
                );
              }

              final unsolvedPuzzles = summary.puzzles;
              final solvedPuzzles = summary.solvedPuzzles;
              final int safeIndex = unsolvedPuzzles.isEmpty
                  ? 0
                  : _currentPuzzleIndex.clamp(0, unsolvedPuzzles.length - 1);

              final MistakePuzzle? currentPuzzle = _justSolvedPuzzle ??
                  (unsolvedPuzzles.isEmpty ? null : unsolvedPuzzles[safeIndex]);
              final bool isSamePuzzle = currentPuzzle != null &&
                  _activePuzzleMoveId == currentPuzzle.move.id;
              final _PuzzleStatus effectiveStatus = _justSolvedPuzzle != null
                  ? (_puzzleStatus == _PuzzleStatus.correctAlternate
                      ? _PuzzleStatus.correctAlternate
                      : _PuzzleStatus.correct)
                  : (isSamePuzzle ? _puzzleStatus : _PuzzleStatus.waiting);
              final bool effectiveShowHint =
                  _justSolvedPuzzle == null && isSamePuzzle && _showHint;
              final bool effectiveIsReplaying =
                  _justSolvedPuzzle == null && isSamePuzzle && _isReplayingMistake;
              final String? effectiveBoardFen = isSamePuzzle
                  ? (_puzzleBoardFen ?? currentPuzzle.move.fenBefore)
                  : currentPuzzle?.move.fenBefore;
              final String? effectiveLastMoveUci =
                  isSamePuzzle ? _puzzleLastMoveUci : null;

              // Auto-play the game mistake animation once whenever a fresh
              // unsolved puzzle appears on the To Solve tab.
              if (_activeTab == _LearningTab.unsolved &&
                  _justSolvedPuzzle == null &&
                  currentPuzzle != null &&
                  _autoReplayedMoveId != currentPuzzle.move.id) {
                final puzzleToAnimate = currentPuzzle;
                _autoReplayedMoveId = puzzleToAnimate.move.id;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || _justSolvedPuzzle != null) return;
                  _triggerMistakeReplay(puzzleToAnimate);
                });
              }

              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 760;

                  return ListView(
                    key: const Key('learning_list_view'),
                    physics: _isDraggingBoard
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      _LearningTabToggle(
                        activeTab: _activeTab,
                        unsolvedCount: summary.puzzlesCount,
                        solvedCount: summary.solvedPuzzlesCount,
                        onSelect: (tab) {
                          if (tab == _activeTab) return;
                          _cancelReplayTimers();
                          unawaited(HapticFeedback.selectionClick());
                          setState(() {
                            _activeTab = tab;
                            _justSolvedPuzzle = null;
                            _isReplayingMistake = false;
                          });
                        },
                      ),
                      const SizedBox(height: 14),
                      if (_activeTab == _LearningTab.unsolved)
                        _PersonalPuzzleTrainerSection(
                          puzzles: unsolvedPuzzles,
                          currentIndex: safeIndex,
                          currentPuzzle: currentPuzzle,
                          isJustSolved: _justSolvedPuzzle != null,
                          isReplayingMistake: effectiveIsReplaying,
                          status: effectiveStatus,
                          acceptedAlternateSan: _acceptedAlternateSan,
                          showHint: effectiveShowHint,
                          boardFen: effectiveBoardFen,
                          lastMoveUci: effectiveLastMoveUci,
                          unsolvedCount: summary.puzzlesCount,
                          solvedCount: summary.solvedPuzzlesCount,
                          isWide: isWide,
                          realizer: realizer,
                          onBoardPointerDown: () {
                            if (!_isDraggingBoard) {
                              setState(() => _isDraggingBoard = true);
                            }
                          },
                          onBoardPointerEnd: () {
                            if (_isDraggingBoard) {
                              setState(() => _isDraggingBoard = false);
                            }
                          },
                          onMovePlayed: currentPuzzle == null
                              ? null
                              : (uci) {
                                  unawaited(
                                    _handlePuzzleMovePlayed(
                                      activeUsername,
                                      currentPuzzle,
                                      uci,
                                    ),
                                  );
                                },
                          onReplayMistake: currentPuzzle == null
                              ? null
                              : () {
                                  unawaited(HapticFeedback.selectionClick());
                                  _triggerMistakeReplay(
                                    currentPuzzle,
                                    immediate: true,
                                  );
                                },
                          onHint: currentPuzzle == null
                              ? null
                              : () => _showPuzzleHint(currentPuzzle),
                          onShowSolution: currentPuzzle == null
                              ? null
                              : () => _revealPuzzleSolution(currentPuzzle),
                          onNextPuzzle: () =>
                              _advancePuzzle(unsolvedPuzzles, safeIndex),
                          onViewSolved: () {
                            _cancelReplayTimers();
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _activeTab = _LearningTab.solved;
                              _justSolvedPuzzle = null;
                              _isReplayingMistake = false;
                            });
                          },
                        )
                      else
                        _SolvedPuzzlesList(
                          solvedPuzzles: solvedPuzzles,
                          realizer: realizer,
                          onPracticeAgain: _practiceAgain,
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LearningTabToggle extends StatelessWidget {
  const _LearningTabToggle({
    required this.activeTab,
    required this.unsolvedCount,
    required this.solvedCount,
    required this.onSelect,
  });

  final _LearningTab activeTab;
  final int unsolvedCount;
  final int solvedCount;
  final ValueChanged<_LearningTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _TabPill(
              key: const Key('learning_tab_unsolved'),
              label: 'To Solve ($unsolvedCount)',
              icon: Icons.extension_rounded,
              selected: activeTab == _LearningTab.unsolved,
              onTap: () => onSelect(_LearningTab.unsolved),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabPill(
              key: const Key('learning_tab_solved'),
              label: 'Solved ($solvedCount)',
              icon: Icons.check_circle_rounded,
              selected: activeTab == _LearningTab.solved,
              onTap: () => onSelect(_LearningTab.solved),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: selected
              ? palette.emerald.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: selected
              ? Border.all(color: palette.emerald.withValues(alpha: 0.5))
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? palette.emeraldLight : palette.textMuted,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? palette.emeraldLight : palette.textSubtle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SolvedPuzzlesList extends StatelessWidget {
  const _SolvedPuzzlesList({
    required this.solvedPuzzles,
    required this.realizer,
    required this.onPracticeAgain,
  });

  final List<MistakePuzzle> solvedPuzzles;
  final TemplateRealizer? realizer;
  final ValueChanged<MistakePuzzle> onPracticeAgain;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (solvedPuzzles.isEmpty) {
      return Container(
        key: const Key('solved_puzzles_empty_state'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: 40,
              color: palette.textMuted,
            ),
            const SizedBox(height: 12),
            Text(
              'No solved puzzles yet',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Solve puzzles in the To Solve tab and they will move here automatically.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: palette.textSubtle,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      key: const Key('solved_puzzles_list'),
      children: [
        for (final puzzle in solvedPuzzles) ...[
          _SolvedPuzzleCard(
            puzzle: puzzle,
            realizer: realizer,
            onPracticeAgain: () => onPracticeAgain(puzzle),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _SolvedPuzzleCard extends StatelessWidget {
  const _SolvedPuzzleCard({
    required this.puzzle,
    required this.realizer,
    required this.onPracticeAgain,
  });

  final MistakePuzzle puzzle;
  final TemplateRealizer? realizer;
  final VoidCallback onPracticeAgain;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final cls = MoveClassification.fromDbValue(puzzle.move.classification);
    final style = ClassificationStyle.of(cls);
    final moveNumber = (puzzle.move.ply + 1) ~/ 2;
    final bestLabel =
        puzzle.move.bestMoveSan ?? puzzle.move.bestMoveUci ?? 'best move';
    final openingPart = (puzzle.openingName != null &&
            puzzle.openingName!.trim().isNotEmpty)
        ? ' · ${puzzle.openingName!.trim()}'
        : '';
    final explanation = CoachCard.renderExplanation(
      move: puzzle.move,
      gameId: puzzle.gameId,
      templateRealizer: realizer,
    );

    return Container(
      key: Key('solved_puzzle_card_${puzzle.move.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: style.color,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${style.symbol} ${style.label}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: style.foregroundColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'vs ${puzzle.opponentName}$openingPart · Move $moveNumber',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: palette.emeraldLight,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Played ${puzzle.move.sanMove} → Best move: $bestLabel',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.emeraldLight,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            explanation,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: Key('unsolve_puzzle_${puzzle.move.id}'),
              onPressed: onPracticeAgain,
              style: TextButton.styleFrom(
                foregroundColor: palette.textSubtle,
                minimumSize: const Size(48, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.replay_rounded, size: 16),
              label: const Text(
                'Practice Again',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyLearningState extends StatelessWidget {
  const _EmptyLearningState({required this.activeUsername});

  final String activeUsername;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final hasUser = activeUsername.isNotEmpty;
    return Container(
      key: const Key('learning_empty_state'),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: palette.emerald.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.extension_rounded,
              color: palette.emeraldLight,
              size: 28,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            hasUser ? 'No puzzles ready yet' : 'Sync & analyze games to train',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasUser
                ? 'Analyze a game for "$activeUsername" on the Games tab to build your Personal Mistake Puzzles.'
                : 'Enter your Chess.com username on the Games tab and analyze a game to unlock Personal Mistake Puzzles.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              color: palette.textSubtle,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonalPuzzleTrainerSection extends StatelessWidget {
  const _PersonalPuzzleTrainerSection({
    required this.puzzles,
    required this.currentIndex,
    required this.currentPuzzle,
    required this.isJustSolved,
    required this.isReplayingMistake,
    required this.status,
    required this.acceptedAlternateSan,
    required this.showHint,
    required this.boardFen,
    required this.lastMoveUci,
    required this.unsolvedCount,
    required this.solvedCount,
    required this.isWide,
    required this.realizer,
    required this.onBoardPointerDown,
    required this.onBoardPointerEnd,
    required this.onMovePlayed,
    required this.onReplayMistake,
    required this.onHint,
    required this.onShowSolution,
    required this.onNextPuzzle,
    required this.onViewSolved,
  });

  final List<MistakePuzzle> puzzles;
  final int currentIndex;
  final MistakePuzzle? currentPuzzle;
  final bool isJustSolved;
  final bool isReplayingMistake;
  final _PuzzleStatus status;
  final String? acceptedAlternateSan;
  final bool showHint;
  final String? boardFen;
  final String? lastMoveUci;
  final int unsolvedCount;
  final int solvedCount;
  final bool isWide;
  final TemplateRealizer? realizer;
  final VoidCallback onBoardPointerDown;
  final VoidCallback onBoardPointerEnd;
  final ValueChanged<String>? onMovePlayed;
  final VoidCallback? onReplayMistake;
  final VoidCallback? onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback onNextPuzzle;
  final VoidCallback onViewSolved;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final hasAnyPuzzles = unsolvedCount > 0 || solvedCount > 0;

    return Container(
      key: const Key('mistake_puzzle_section'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.extension_rounded,
                    size: 18,
                    color: palette.emeraldLight,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Personal Mistake Puzzles',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (hasAnyPuzzles)
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Container(
                      key: const Key('puzzle_progress_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.background,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: palette.border),
                      ),
                      child: Text(
                        'Unsolved: $unsolvedCount',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                    Container(
                      key: const Key('puzzle_solved_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.emeraldDarkBg.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: palette.emerald.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        'Solved: $solvedCount',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: palette.emeraldText,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (currentPuzzle == null)
            Container(
              key: const Key('puzzle_empty_state'),
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: palette.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    solvedCount > 0
                        ? 'All puzzles solved! Great work — analyze more games to generate fresh puzzles.'
                        : 'No blunder or miss puzzles queued yet — clean play! Analyze more games to build your personal puzzle deck.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: palette.textSecondary),
                  ),
                  if (solvedCount > 0) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const Key('view_solved_puzzles_button'),
                      onPressed: onViewSolved,
                      icon: const Icon(Icons.check_circle_outline_rounded,
                          size: 16),
                      label: Text('View Solved ($solvedCount)'),
                    ),
                  ],
                ],
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final puzzle = currentPuzzle!;
                final maxBoardSize = isWide
                    ? math.min(340.0, constraints.maxWidth * 0.44)
                    : math.min(340.0, constraints.maxWidth);
                final boardSize = math.max(220.0, maxBoardSize);

                final isSolvedOrRevealed = status == _PuzzleStatus.correct ||
                    status == _PuzzleStatus.correctAlternate ||
                    status == _PuzzleStatus.revealed;
                final isInteractive = !isSolvedOrRevealed &&
                    !isReplayingMistake &&
                    status != _PuzzleStatus.checking;
                final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
                final hintSq = (showHint &&
                        !isSolvedOrRevealed &&
                        !isReplayingMistake &&
                        bestUci.length >= 2)
                    ? bestUci.substring(0, 2)
                    : null;
                final validMoves = !isInteractive
                    ? const <String, Set<String>>{}
                    : legalMovesBySquareRules(puzzle.move.fenBefore);

                // Show the mistake badge on destination square during replay.
                final MoveClassification? replayBadgeCls = isReplayingMistake
                    ? MoveClassification.fromDbValue(puzzle.move.classification)
                    : null;
                final String? replayBadgeSquare = (isReplayingMistake &&
                        puzzle.move.uciMove.length >= 4)
                    ? puzzle.move.uciMove.substring(2, 4)
                    : null;
                final Color? replayBadgeColor = replayBadgeCls == null
                    ? null
                    : (replayBadgeCls == MoveClassification.blunder
                        ? const Color(0xFFEF4444)
                        : const Color(0xFFF97316));

                final boardWidget = Center(
                  child: Listener(
                    onPointerDown:
                        isInteractive ? (_) => onBoardPointerDown() : null,
                    onPointerUp: (_) => onBoardPointerEnd(),
                    onPointerCancel: (_) => onBoardPointerEnd(),
                    child: ReviewBoard(
                      key: const Key('puzzle_board'),
                      size: boardSize,
                      fen: boardFen ?? puzzle.move.fenBefore,
                      whiteAtBottom: puzzle.userColor.toLowerCase() != 'black',
                      lastMoveUci: lastMoveUci,
                      bestMoveUci: isSolvedOrRevealed && bestUci.length >= 4
                          ? bestUci
                          : null,
                      annotationSquare: replayBadgeSquare,
                      annotationSymbol: replayBadgeCls?.symbol,
                      annotationColor: replayBadgeColor,
                      hintSquare: hintSq,
                      interactive: isInteractive,
                      validMoves: validMoves,
                      onMovePlayed: onMovePlayed,
                      semanticsLabel:
                          'Personal mistake puzzle board, $unsolvedCount unsolved, $solvedCount solved',
                    ),
                  ),
                );

                final detailsPanel = _PuzzleDetailsPanel(
                  puzzle: puzzle,
                  status: status,
                  acceptedAlternateSan: acceptedAlternateSan,
                  isReplayingMistake: isReplayingMistake,
                  showHint: showHint,
                  hintSquare: hintSq,
                  hasMorePuzzles:
                      isJustSolved ? true : puzzles.length > 1,
                  isLastSolved: isJustSolved && puzzles.isEmpty,
                  realizer: realizer,
                  onReplayMistake: onReplayMistake,
                  onHint: onHint,
                  onShowSolution: onShowSolution,
                  onNextPuzzle: onNextPuzzle,
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      boardWidget,
                      const SizedBox(width: 20),
                      Expanded(child: detailsPanel),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    boardWidget,
                    const SizedBox(height: 14),
                    detailsPanel,
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _PuzzleDetailsPanel extends StatelessWidget {
  const _PuzzleDetailsPanel({
    required this.puzzle,
    required this.status,
    required this.acceptedAlternateSan,
    required this.isReplayingMistake,
    required this.showHint,
    required this.hintSquare,
    required this.hasMorePuzzles,
    required this.isLastSolved,
    required this.realizer,
    required this.onReplayMistake,
    required this.onHint,
    required this.onShowSolution,
    required this.onNextPuzzle,
  });

  final MistakePuzzle puzzle;
  final _PuzzleStatus status;
  final String? acceptedAlternateSan;
  final bool isReplayingMistake;
  final bool showHint;
  final String? hintSquare;
  final bool hasMorePuzzles;
  final bool isLastSolved;
  final TemplateRealizer? realizer;
  final VoidCallback? onReplayMistake;
  final VoidCallback? onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback onNextPuzzle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final cls = MoveClassification.fromDbValue(puzzle.move.classification);
    final style = ClassificationStyle.of(cls);
    final moveNumber = (puzzle.move.ply + 1) ~/ 2;
    final openingPart = (puzzle.openingName != null &&
            puzzle.openingName!.trim().isNotEmpty)
        ? ' · ${puzzle.openingName!.trim()}'
        : '';
    final isSolvedOrRevealed = status == _PuzzleStatus.correct ||
        status == _PuzzleStatus.correctAlternate ||
        status == _PuzzleStatus.revealed;
    final bestLabel =
        puzzle.move.bestMoveSan ?? puzzle.move.bestMoveUci ?? 'best move';

    final (bannerText, bgColor, borderColor, textColor, icon) =
        isReplayingMistake
            ? (
                'In the game, you played ${puzzle.move.sanMove}...',
                palette.errorDarkBg.withValues(alpha: 0.65),
                style.color,
                palette.textPrimary,
                Icons.history_rounded,
              )
            : switch (status) {
                _PuzzleStatus.correct => (
                    'Correct! You found the best move ($bestLabel).',
                    palette.emeraldDarkBg.withValues(alpha: 0.55),
                    palette.emerald,
                    palette.emeraldText,
                    Icons.check_circle_rounded,
                  ),
                _PuzzleStatus.correctAlternate => (
                    'Great find! ${acceptedAlternateSan ?? 'Your move'} is also an excellent move (Top engine choice: $bestLabel).',
                    palette.emeraldDarkBg.withValues(alpha: 0.55),
                    palette.emerald,
                    palette.emeraldText,
                    Icons.check_circle_rounded,
                  ),
                _PuzzleStatus.checking => (
                    'Checking your move with Stockfish...',
                    palette.surface,
                    palette.sky,
                    palette.textSecondary,
                    Icons.hourglass_top_rounded,
                  ),
                _PuzzleStatus.playable => (
                    'Playable, but there is an even stronger move — try again!',
                    palette.amberDarkBg.withValues(alpha: 0.55),
                    palette.amber,
                    palette.amberText,
                    Icons.info_outline_rounded,
                  ),
                _PuzzleStatus.incorrect => (
                    'Not quite — try again!',
                    palette.errorDarkBg.withValues(alpha: 0.75),
                    palette.errorRose,
                    palette.errorText,
                    Icons.cancel_rounded,
                  ),
                _PuzzleStatus.revealed => (
                    'Solution: $bestLabel',
                    palette.emeraldDarkBg.withValues(alpha: 0.5),
                    palette.emerald,
                    palette.emeraldText,
                    Icons.lightbulb_rounded,
                  ),
                _PuzzleStatus.waiting => (
                    showHint && hintSquare != null
                        ? 'Hint: Move the piece on ${hintSquare!.toUpperCase()}.'
                        : 'Your turn as ${puzzle.userColor == 'black' ? 'Black' : 'White'} — find a better move than ${puzzle.move.sanMove}.',
                    palette.amberDarkBg.withValues(alpha: 0.5),
                    palette.amber,
                    palette.amberText,
                    showHint
                        ? Icons.lightbulb_outline_rounded
                        : Icons.touch_app_rounded,
                  ),
              };

    final explanation = isSolvedOrRevealed
        ? CoachCard.renderExplanation(
            move: puzzle.move,
            gameId: puzzle.gameId,
            templateRealizer: realizer,
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: style.color,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${style.symbol} ${style.label}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: style.foregroundColor,
                ),
              ),
            ),
            Text(
              'vs ${puzzle.opponentName}$openingPart · Move $moveNumber',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: palette.textSubtle,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          label: bannerText,
          child: Container(
            key: const Key('puzzle_feedback_banner'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                    bannerText,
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
        if (explanation != null) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('puzzle_coach_explanation'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.school_outlined,
                      size: 15,
                      color: palette.emeraldLight,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Coach Explanation',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.emeraldLight,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  explanation,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!isSolvedOrRevealed) ...[
              OutlinedButton.icon(
                key: const Key('puzzle_replay_mistake_button'),
                onPressed:
                    status == _PuzzleStatus.checking ? null : onReplayMistake,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.textSecondary,
                  side: BorderSide(color: palette.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.history_rounded, size: 16),
                label: const Text(
                  'Replay Mistake',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('puzzle_hint_button'),
                onPressed: status == _PuzzleStatus.checking ? null : onHint,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.amberLight,
                  side: BorderSide(
                    color: palette.amber.withValues(alpha: 0.5),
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
                  'Hint',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('puzzle_show_solution_button'),
                onPressed:
                    status == _PuzzleStatus.checking ? null : onShowSolution,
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
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text(
                  'Show Solution',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            if (isSolvedOrRevealed)
              FilledButton.icon(
                key: const Key('puzzle_next_button'),
                onPressed: hasMorePuzzles ? onNextPuzzle : null,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  isLastSolved
                      ? Icons.done_all_rounded
                      : Icons.arrow_forward_rounded,
                  size: 16,
                ),
                label: Text(
                  isLastSolved ? 'Finish' : 'Next Puzzle',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else
              TextButton.icon(
                key: const Key('puzzle_next_button'),
                onPressed: hasMorePuzzles ? onNextPuzzle : null,
                style: TextButton.styleFrom(
                  foregroundColor: palette.textSubtle,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.skip_next_rounded, size: 16),
                label: const Text(
                  'Skip',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
