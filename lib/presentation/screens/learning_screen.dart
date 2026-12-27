import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  incorrect,
  correct,
  revealed,
}

/// Dedicated Learning screen hosting the Personal Mistake Puzzle Trainer built
/// from the user's locally analyzed blunders and misses.
class LearningScreen extends ConsumerStatefulWidget {
  const LearningScreen({super.key});

  @override
  ConsumerState<LearningScreen> createState() => _LearningScreenState();
}

class _LearningScreenState extends ConsumerState<LearningScreen> {
  int _currentPuzzleIndex = 0;
  int? _activePuzzleMoveId;
  _PuzzleStatus _puzzleStatus = _PuzzleStatus.waiting;
  bool _showHint = false;
  String? _puzzleBoardFen;
  String? _puzzleLastMoveUci;
  bool _isDraggingBoard = false;
  final Map<String, Set<int>> _solvedMoveIdsByUser = <String, Set<int>>{};

  String _userKey(String username) => username.trim().toLowerCase();

  void _resetPuzzleState() {
    _currentPuzzleIndex = 0;
    _activePuzzleMoveId = null;
    _puzzleStatus = _PuzzleStatus.waiting;
    _showHint = false;
    _puzzleBoardFen = null;
    _puzzleLastMoveUci = null;
    _isDraggingBoard = false;
  }

  void _handlePuzzleMovePlayed(
    String activeUsername,
    MistakePuzzle puzzle,
    String playedUci,
  ) {
    final isSame = _activePuzzleMoveId == puzzle.move.id;
    final currentStatus = isSame ? _puzzleStatus : _PuzzleStatus.waiting;
    if (currentStatus == _PuzzleStatus.correct ||
        currentStatus == _PuzzleStatus.revealed) {
      return;
    }

    final expected = (puzzle.move.bestMoveUci ?? '').trim().toLowerCase();
    final actual = playedUci.trim().toLowerCase();
    // Require exact UCI match (including 5-char promotion suffix like e7e8n).
    final isMatch = expected.isNotEmpty && actual == expected;

    if (isMatch) {
      HapticFeedback.mediumImpact();
      final afterFen = applyUciMoveRules(puzzle.move.fenBefore, expected) ??
          puzzle.move.fenBefore;
      final key = _userKey(activeUsername);
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _puzzleStatus = _PuzzleStatus.correct;
        _showHint = false;
        _puzzleBoardFen = afterFen;
        _puzzleLastMoveUci = actual;
        _isDraggingBoard = false;
        _solvedMoveIdsByUser.putIfAbsent(key, () => <int>{}).add(
              puzzle.move.id,
            );
      });
    } else {
      HapticFeedback.lightImpact();
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _puzzleStatus = _PuzzleStatus.incorrect;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
      });
    }
  }

  void _showPuzzleHint(MistakePuzzle puzzle) {
    final isSame = _activePuzzleMoveId == puzzle.move.id;
    final currentStatus = isSame ? _puzzleStatus : _PuzzleStatus.waiting;
    if (currentStatus == _PuzzleStatus.correct ||
        currentStatus == _PuzzleStatus.revealed) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _activePuzzleMoveId = puzzle.move.id;
      _puzzleStatus = _PuzzleStatus.waiting;
      _puzzleBoardFen = isSame
          ? (_puzzleBoardFen ?? puzzle.move.fenBefore)
          : puzzle.move.fenBefore;
      _showHint = true;
    });
  }

  void _revealPuzzleSolution(MistakePuzzle puzzle) {
    HapticFeedback.selectionClick();
    final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
    final solvedFen = bestUci.length >= 4
        ? applyUciMoveRules(puzzle.move.fenBefore, bestUci)
        : null;
    setState(() {
      _activePuzzleMoveId = puzzle.move.id;
      _puzzleStatus = _PuzzleStatus.revealed;
      _showHint = false;
      _puzzleBoardFen = solvedFen ?? puzzle.move.fenBefore;
      _puzzleLastMoveUci = bestUci.length >= 4 ? bestUci : null;
      _isDraggingBoard = false;
    });
  }

  void _advancePuzzle(List<MistakePuzzle> puzzles, int safeCurrentIndex) {
    if (puzzles.isEmpty) return;
    HapticFeedback.selectionClick();
    final nextIndex = (safeCurrentIndex + 1) % puzzles.length;
    final nextPuzzle = puzzles[nextIndex];
    setState(() {
      _currentPuzzleIndex = nextIndex;
      _activePuzzleMoveId = nextPuzzle.move.id;
      _puzzleStatus = _PuzzleStatus.waiting;
      _showHint = false;
      _puzzleBoardFen = nextPuzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
      _isDraggingBoard = false;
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

              final puzzles = summary.puzzles;
              final int safeIndex = puzzles.isEmpty
                  ? 0
                  : _currentPuzzleIndex.clamp(0, puzzles.length - 1);
              final MistakePuzzle? currentPuzzle =
                  puzzles.isEmpty ? null : puzzles[safeIndex];
              final bool isSamePuzzle = currentPuzzle != null &&
                  _activePuzzleMoveId == currentPuzzle.move.id;
              final _PuzzleStatus effectiveStatus =
                  isSamePuzzle ? _puzzleStatus : _PuzzleStatus.waiting;
              final bool effectiveShowHint = isSamePuzzle && _showHint;
              final String? effectiveBoardFen = isSamePuzzle
                  ? (_puzzleBoardFen ?? currentPuzzle.move.fenBefore)
                  : currentPuzzle?.move.fenBefore;
              final String? effectiveLastMoveUci =
                  isSamePuzzle ? _puzzleLastMoveUci : null;
              final int solvedCount =
                  _solvedMoveIdsByUser[_userKey(activeUsername)]?.length ?? 0;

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
                      _PersonalPuzzleTrainerSection(
                        puzzles: puzzles,
                        currentIndex: safeIndex,
                        currentPuzzle: currentPuzzle,
                        status: effectiveStatus,
                        showHint: effectiveShowHint,
                        boardFen: effectiveBoardFen,
                        lastMoveUci: effectiveLastMoveUci,
                        solvedCount: solvedCount,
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
                            : (uci) => _handlePuzzleMovePlayed(
                                  activeUsername,
                                  currentPuzzle,
                                  uci,
                                ),
                        onHint: currentPuzzle == null
                            ? null
                            : () => _showPuzzleHint(currentPuzzle),
                        onShowSolution: currentPuzzle == null
                            ? null
                            : () => _revealPuzzleSolution(currentPuzzle),
                        onNextPuzzle: () =>
                            _advancePuzzle(puzzles, safeIndex),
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
    required this.status,
    required this.showHint,
    required this.boardFen,
    required this.lastMoveUci,
    required this.solvedCount,
    required this.isWide,
    required this.realizer,
    required this.onBoardPointerDown,
    required this.onBoardPointerEnd,
    required this.onMovePlayed,
    required this.onHint,
    required this.onShowSolution,
    required this.onNextPuzzle,
  });

  final List<MistakePuzzle> puzzles;
  final int currentIndex;
  final MistakePuzzle? currentPuzzle;
  final _PuzzleStatus status;
  final bool showHint;
  final String? boardFen;
  final String? lastMoveUci;
  final int solvedCount;
  final bool isWide;
  final TemplateRealizer? realizer;
  final VoidCallback onBoardPointerDown;
  final VoidCallback onBoardPointerEnd;
  final ValueChanged<String>? onMovePlayed;
  final VoidCallback? onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback onNextPuzzle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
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
              if (puzzles.isNotEmpty)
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
                        'Puzzle ${currentIndex + 1} / ${puzzles.length}',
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
              child: Text(
                'No blunder or miss puzzles queued yet — clean play! Analyze more games to build your personal puzzle deck.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: palette.textMuted),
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
                    status == _PuzzleStatus.revealed;
                final isInteractive = !isSolvedOrRevealed;
                final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
                final hintSq = (showHint &&
                        !isSolvedOrRevealed &&
                        bestUci.length >= 2)
                    ? bestUci.substring(0, 2)
                    : null;
                final validMoves = isSolvedOrRevealed
                    ? const <String, Set<String>>{}
                    : legalMovesBySquareRules(puzzle.move.fenBefore);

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
                      hintSquare: hintSq,
                      interactive: isInteractive,
                      validMoves: validMoves,
                      onMovePlayed: onMovePlayed,
                      semanticsLabel:
                          'Personal mistake puzzle board, Puzzle ${currentIndex + 1} of ${puzzles.length}',
                    ),
                  ),
                );

                final detailsPanel = _PuzzleDetailsPanel(
                  puzzle: puzzle,
                  status: status,
                  showHint: showHint,
                  hintSquare: hintSq,
                  hasMorePuzzles: puzzles.length > 1,
                  realizer: realizer,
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
    required this.showHint,
    required this.hintSquare,
    required this.hasMorePuzzles,
    required this.realizer,
    required this.onHint,
    required this.onShowSolution,
    required this.onNextPuzzle,
  });

  final MistakePuzzle puzzle;
  final _PuzzleStatus status;
  final bool showHint;
  final String? hintSquare;
  final bool hasMorePuzzles;
  final TemplateRealizer? realizer;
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
    final isSolvedOrRevealed =
        status == _PuzzleStatus.correct || status == _PuzzleStatus.revealed;
    final bestLabel =
        puzzle.move.bestMoveSan ?? puzzle.move.bestMoveUci ?? 'best move';

    final (bannerText, bgColor, borderColor, textColor, icon) =
        switch (status) {
      _PuzzleStatus.correct => (
          'Correct! You found the best move ($bestLabel).',
          palette.emeraldDarkBg.withValues(alpha: 0.55),
          palette.emerald,
          palette.emeraldText,
          Icons.check_circle_rounded,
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
              : 'Your turn as ${puzzle.userColor == 'black' ? 'Black' : 'White'} — find the best move instead of ${puzzle.move.sanMove}.',
          palette.amberDarkBg.withValues(alpha: 0.5),
          palette.amber,
          palette.amberText,
          showHint ? Icons.lightbulb_outline_rounded : Icons.touch_app_rounded,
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
                key: const Key('puzzle_hint_button'),
                onPressed: onHint,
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
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: const Text(
                  'Next Puzzle',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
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
