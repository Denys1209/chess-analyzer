import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/template_realizer.dart';
import '../../domain/engine/chess_rules.dart';
import '../../domain/models/move_classification.dart';
import '../providers/app_providers.dart';
import '../theme/app_palette.dart';
import '../widgets/classification_style.dart';
import '../widgets/coach_card.dart';
import '../widgets/eval_bar.dart';
import '../widgets/eval_graph.dart';
import '../widgets/game_review_overview_sheet.dart';
import '../widgets/review_board.dart';

const String _kInitialFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

class _PvStep {
  const _PvStep({
    required this.fen,
    this.uciMove,
    this.sanMove,
  });

  final String fen;
  final String? uciMove;
  final String? sanMove;
}

/// Interactive game review screen with chessboard, animated eval bar,
/// tappable eval graph, plain-English coach card, Best Line PV preview,
/// and Retry Mistake puzzle mode.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({
    super.key,
    required this.game,
    this.showOverviewOnOpen = false,
  });

  final Game game;

  /// When `true`, automatically displays [GameReviewOverviewSheet] once the
  /// game's analyzed moves finish loading.
  final bool showOverviewOnOpen;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  late bool _whiteAtBottom;
  int _currentPly = 0;
  bool _isDraggingBoard = false;
  bool _overviewShownOnce = false;

  // Show Best Line PV state
  bool _isShowingBestLine = false;
  List<_PvStep> _pvSteps = const <_PvStep>[];
  int _pvStepIndex = 0;

  // Retry Mistake state
  bool _isRetryingMistake = false;
  RetryFeedbackStatus _retryStatus = RetryFeedbackStatus.waiting;
  String? _retryBoardFen;
  String? _retryLastMoveUci;

  // Memoized legal moves for the current interactive FEN so pointer-down
  // scroll-lock setState does not re-parse the FEN on every touch.
  String? _cachedLegalMovesFen;
  Map<String, Set<String>>? _cachedLegalMoves;

  Map<String, Set<String>> _getLegalMovesForFen(String fen) {
    if (_cachedLegalMovesFen == fen && _cachedLegalMoves != null) {
      return _cachedLegalMoves!;
    }
    final computed = legalMovesBySquareRules(fen);
    _cachedLegalMovesFen = fen;
    _cachedLegalMoves = computed;
    return computed;
  }

  static bool _isWhiteToMoveFromFen(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    return !(parts.length >= 2 && parts[1] == 'b');
  }

  @override
  void initState() {
    super.initState();
    _whiteAtBottom = widget.game.userColor.trim().toLowerCase() != 'black';
  }

  void _clearSpecialModes() {
    _isShowingBestLine = false;
    _pvSteps = const <_PvStep>[];
    _pvStepIndex = 0;
    _isRetryingMistake = false;
    _retryStatus = RetryFeedbackStatus.waiting;
    _retryBoardFen = null;
    _retryLastMoveUci = null;
    _isDraggingBoard = false;
  }

  void _goToPly(int ply, int maxPly) {
    final target = ply.clamp(0, maxPly);
    if (target == _currentPly && !_isShowingBestLine && !_isRetryingMistake) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _currentPly = target;
      _clearSpecialModes();
    });
  }

  void _toggleFlip() {
    HapticFeedback.selectionClick();
    setState(() {
      _whiteAtBottom = !_whiteAtBottom;
    });
  }

  void _toggleBestLine(Move move) {
    HapticFeedback.selectionClick();
    if (_isShowingBestLine) {
      setState(() {
        _isShowingBestLine = false;
        _pvSteps = const <_PvStep>[];
        _pvStepIndex = 0;
      });
      return;
    }

    final rawPv = move.bestPvUci?.trim() ?? '';
    final tokens = rawPv.isNotEmpty
        ? rawPv.split(RegExp(r'\s+')).where((t) => t.length >= 4).toList()
        : <String>[
            if (move.bestMoveUci != null &&
                move.bestMoveUci!.trim().length >= 4)
              move.bestMoveUci!.trim(),
          ];

    final steps = <_PvStep>[_PvStep(fen: move.fenBefore)];
    var currentFen = move.fenBefore;
    for (final uci in tokens) {
      final san = uciToSanRules(currentFen, uci) ?? uci;
      final nextFen = applyUciMoveRules(currentFen, uci);
      if (nextFen == null) break;
      steps.add(_PvStep(fen: nextFen, uciMove: uci, sanMove: san));
      currentFen = nextFen;
    }

    setState(() {
      _clearSpecialModes();
      _isShowingBestLine = true;
      _pvSteps = steps;
      _pvStepIndex = steps.length > 1 ? 1 : 0;
    });
  }

  void _stepPv(int delta) {
    if (!_isShowingBestLine || _pvSteps.isEmpty) return;
    final next = (_pvStepIndex + delta).clamp(0, _pvSteps.length - 1);
    if (next == _pvStepIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pvStepIndex = next;
    });
  }

  void _startRetryMistake(Move move) {
    HapticFeedback.selectionClick();
    setState(() {
      _clearSpecialModes();
      _isRetryingMistake = true;
      _retryStatus = RetryFeedbackStatus.waiting;
      _retryBoardFen = move.fenBefore;
      _retryLastMoveUci = null;
    });
  }

  void _exitRetryMistake() {
    HapticFeedback.selectionClick();
    setState(() {
      _isRetryingMistake = false;
      _retryStatus = RetryFeedbackStatus.waiting;
      _retryBoardFen = null;
      _retryLastMoveUci = null;
      _isDraggingBoard = false;
    });
  }

  void _showRetrySolution(Move move) {
    HapticFeedback.selectionClick();
    final bestUci = move.bestMoveUci?.trim() ?? '';
    final solvedFen = bestUci.length >= 4
        ? applyUciMoveRules(move.fenBefore, bestUci)
        : null;
    setState(() {
      _retryStatus = RetryFeedbackStatus.revealed;
      _retryBoardFen = solvedFen ?? move.fenBefore;
      _retryLastMoveUci = bestUci.length >= 4 ? bestUci : null;
      _isDraggingBoard = false;
    });
  }

  void _handleRetryMovePlayed(Move move, String playedUci) {
    if (!_isRetryingMistake) return;
    if (_retryStatus == RetryFeedbackStatus.correct ||
        _retryStatus == RetryFeedbackStatus.revealed) {
      return;
    }

    final expected = (move.bestMoveUci ?? '').trim().toLowerCase();
    final actual = playedUci.trim().toLowerCase();
    // Require exact UCI match (including 5-char promotion suffix like e7e8n).
    final isMatch = expected.isNotEmpty && actual == expected;

    if (isMatch) {
      HapticFeedback.mediumImpact();
      final afterFen = applyUciMoveRules(move.fenBefore, expected) ??
          move.fenBefore;
      setState(() {
        _retryStatus = RetryFeedbackStatus.correct;
        _retryBoardFen = afterFen;
        _retryLastMoveUci = actual;
        _isDraggingBoard = false;
      });
    } else {
      HapticFeedback.lightImpact();
      setState(() {
        _retryStatus = RetryFeedbackStatus.incorrect;
        _retryBoardFen = move.fenBefore;
        _retryLastMoveUci = null;
      });
    }
  }

  Widget _wrapBoardWithScrollLock({
    required bool interactive,
    required Widget child,
  }) {
    return Listener(
      onPointerDown: interactive
          ? (_) {
              if (!_isDraggingBoard) {
                setState(() => _isDraggingBoard = true);
              }
            }
          : null,
      onPointerUp: (_) {
        if (_isDraggingBoard) {
          setState(() => _isDraggingBoard = false);
        }
      },
      onPointerCancel: (_) {
        if (_isDraggingBoard) {
          setState(() => _isDraggingBoard = false);
        }
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final movesAsync = ref.watch(gameMovesProvider(widget.game.id));
    final realizerAsync = ref.watch(templateRealizerProvider);
    final TemplateRealizer? realizer = realizerAsync.valueOrNull;

    final loadedMoves = movesAsync.valueOrNull;
    final int loadedMaxPly = loadedMoves?.length ?? 0;
    final int loadedEffectivePly =
        loadedMaxPly > 0 ? _currentPly.clamp(0, loadedMaxPly) : 0;

    if (widget.showOverviewOnOpen &&
        !_overviewShownOnce &&
        loadedMoves != null &&
        loadedMoves.isNotEmpty) {
      _overviewShownOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showGameReviewOverviewSheet(
          context,
          game: widget.game,
          moves: loadedMoves,
          onStartReview: () {
            if (mounted && _currentPly == 0 && loadedMoves.isNotEmpty) {
              _goToPly(1, loadedMoves.length);
            }
          },
        );
      });
    }

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        final isWide = outerConstraints.maxWidth >= 840;

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'Game Review',
              style:
                  TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.3),
            ),
            actions: [
              if (loadedMoves != null && loadedMoves.isNotEmpty)
                IconButton(
                  key: const Key('review_overview_button'),
                  onPressed: () {
                    showGameReviewOverviewSheet(
                      context,
                      game: widget.game,
                      moves: loadedMoves,
                      onStartReview: () {
                        if (mounted && _currentPly == 0) {
                          _goToPly(1, loadedMoves.length);
                        }
                      },
                    );
                  },
                  tooltip: 'Game overview',
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: const Icon(Icons.assessment_outlined),
                ),
              IconButton(
                key: const Key('flip_board_button'),
                onPressed: _toggleFlip,
                tooltip: 'Flip board',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.swap_vert_rounded),
              ),
              const SizedBox(width: 4),
            ],
          ),
          bottomNavigationBar:
              (!isWide && loadedMoves != null && loadedMoves.isNotEmpty)
                  ? ColoredBox(
                      color: palette.surface,
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                          child: _NavigationControlsBar(
                            currentPly: loadedEffectivePly,
                            maxPly: loadedMaxPly,
                            onFirst: () => _goToPly(0, loadedMaxPly),
                            onPrev: () =>
                                _goToPly(loadedEffectivePly - 1, loadedMaxPly),
                            onNext: () =>
                                _goToPly(loadedEffectivePly + 1, loadedMaxPly),
                            onLast: () => _goToPly(loadedMaxPly, loadedMaxPly),
                          ),
                        ),
                      ),
                    )
                  : null,
          body: movesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Failed to load analyzed moves: $err',
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.errorText),
            ),
          ),
        ),
        data: (moves) {
          if (moves.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No analyzed moves found for this game.',
                  style: TextStyle(color: palette.textMuted),
                ),
              ),
            );
          }

          final maxPly = moves.length;
          final effectivePly = _currentPly.clamp(0, maxPly);
          final Move? currentMove =
              effectivePly > 0 ? moves[effectivePly - 1] : null;

          // Determine board display state
          String displayFen;
          String? lastMoveUci;
          String? bestMoveArrowUci;
          String? annotationSymbol;
          Color? annotationColor;
          String? annotationSquare;
          bool boardInteractive = false;
          Map<String, Set<String>>? validMoves;

          if (_isRetryingMistake && currentMove != null) {
            displayFen = _retryBoardFen ?? currentMove.fenBefore;
            lastMoveUci = _retryLastMoveUci;
            final isSolved = _retryStatus == RetryFeedbackStatus.correct ||
                _retryStatus == RetryFeedbackStatus.revealed;
            bestMoveArrowUci = isSolved ? currentMove.bestMoveUci : null;
            boardInteractive = !isSolved;
            if (boardInteractive) {
              validMoves = _getLegalMovesForFen(displayFen);
            }
          } else if (_isShowingBestLine && _pvSteps.isNotEmpty) {
            final idx = _pvStepIndex.clamp(0, _pvSteps.length - 1);
            final step = _pvSteps[idx];
            displayFen = step.fen;
            lastMoveUci = step.uciMove;
            // Draw arrow for the NEXT PV move only; suppress on the final PV step.
            bestMoveArrowUci =
                (idx + 1 < _pvSteps.length) ? _pvSteps[idx + 1].uciMove : null;
          } else if (currentMove != null) {
            displayFen = currentMove.fenAfter;
            lastMoveUci = currentMove.uciMove;
            final cls =
                MoveClassification.fromDbValue(currentMove.classification);
            final style = ClassificationStyle.of(cls);
            final playedLower = currentMove.uciMove.trim().toLowerCase();
            final bestLower =
                currentMove.bestMoveUci?.trim().toLowerCase() ?? '';
            final suppressBestArrow = cls == MoveClassification.best ||
                cls == MoveClassification.book ||
                bestLower.isEmpty ||
                playedLower == bestLower;
            bestMoveArrowUci =
                suppressBestArrow ? null : currentMove.bestMoveUci;

            if (style.showOnBoard && currentMove.uciMove.length >= 4) {
              annotationSymbol = style.symbol;
              annotationColor = style.color;
              annotationSquare = currentMove.uciMove.substring(2, 4);
            }
          } else {
            displayFen =
                moves.isNotEmpty ? moves.first.fenBefore : _kInitialFen;
          }

          // Sync EvalBar & CoachCard with fenBefore during Retry Mistake and Show Best Line.
          final int? evalCp;
          final int? evalMate;
          final String evalFen;
          if ((_isRetryingMistake || _isShowingBestLine) &&
              currentMove != null) {
            evalCp = currentMove.cpEvalBefore ?? currentMove.cpEvalAfter;
            evalMate = currentMove.mateEvalBefore ??
                (currentMove.cpEvalBefore == null
                    ? currentMove.mateEvalAfter
                    : null);
            evalFen = currentMove.fenBefore;
          } else {
            evalCp = currentMove?.cpEvalAfter;
            evalMate = currentMove?.mateEvalAfter;
            evalFen = displayFen;
          }
          final evalIsWhiteToMove = _isWhiteToMoveFromFen(evalFen);

          final pvTotalSteps =
              _pvSteps.isNotEmpty ? _pvSteps.length - 1 : 0;
          final String? pvCurrentSan =
              (_isShowingBestLine &&
                      _pvStepIndex >= 0 &&
                      _pvStepIndex < _pvSteps.length)
                  ? _pvSteps[_pvStepIndex].sanMove
                  : null;

          final scrollPhysics = _isDraggingBoard
              ? const NeverScrollableScrollPhysics()
              : null;

          return LayoutBuilder(
            builder: (context, constraints) {
              final header = _GameReviewHeader(game: widget.game);
              final evalGraph = EvalGraph(
                moves: moves,
                currentPly: effectivePly,
                onSelectPly: (ply) => _goToPly(ply, maxPly),
              );
              final coachCard = CoachCard(
                move: currentMove,
                gameId: widget.game.id,
                userColor: widget.game.userColor,
                templateRealizer: realizer,
                displayCpWhite: evalCp,
                displayMateWhite: evalMate,
                displayIsWhiteToMove: evalIsWhiteToMove,
                isShowingBestLine: _isShowingBestLine,
                pvStepIndex: _pvStepIndex,
                pvTotalSteps: pvTotalSteps,
                pvCurrentSan: pvCurrentSan,
                onToggleBestLine: currentMove == null
                    ? null
                    : () => _toggleBestLine(currentMove),
                onPvPrev: () => _stepPv(-1),
                onPvNext: () => _stepPv(1),
                isRetryingMistake: _isRetryingMistake,
                retryStatus: _retryStatus,
                onStartRetry: currentMove == null
                    ? null
                    : () => _startRetryMistake(currentMove),
                onExitRetry: _exitRetryMistake,
                onShowSolution: currentMove == null
                    ? null
                    : () => _showRetrySolution(currentMove),
              );
              final moveStrip = _MoveListStrip(
                moves: moves,
                currentPly: effectivePly,
                onSelectPly: (ply) => _goToPly(ply, maxPly),
              );
              final navBar = _NavigationControlsBar(
                currentPly: effectivePly,
                maxPly: maxPly,
                onFirst: () => _goToPly(0, maxPly),
                onPrev: () => _goToPly(effectivePly - 1, maxPly),
                onNext: () => _goToPly(effectivePly + 1, maxPly),
                onLast: () => _goToPly(maxPly, maxPly),
              );

              if (isWide) {
                final availHeight = constraints.maxHeight - 96;
                final maxBoardWidth = constraints.maxWidth * 0.50 - 52;
                final safeHeight = math.max(180.0, availHeight);
                final boardSize = math
                    .min(maxBoardWidth, safeHeight)
                    .clamp(180.0, 560.0)
                    .toDouble();

                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1220),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: boardSize + 38,
                            child: SingleChildScrollView(
                              physics: scrollPhysics,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _BoardPlayerLabel(
                                    name: _whiteAtBottom
                                        ? widget.game.blackPlayer
                                        : widget.game.whitePlayer,
                                    rating: _whiteAtBottom
                                        ? widget.game.blackRating
                                        : widget.game.whiteRating,
                                    isWhite: !_whiteAtBottom,
                                    accuracy: _whiteAtBottom
                                        ? widget.game.blackAccuracy
                                        : widget.game.whiteAccuracy,
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        height: boardSize,
                                        child: EvalBar(
                                          cpWhite: evalCp,
                                          mateWhite: evalMate,
                                          isWhiteToMove: evalIsWhiteToMove,
                                          whiteAtBottom: _whiteAtBottom,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      _wrapBoardWithScrollLock(
                                        interactive: boardInteractive,
                                        child: ReviewBoard(
                                          size: boardSize,
                                          fen: displayFen,
                                          whiteAtBottom: _whiteAtBottom,
                                          lastMoveUci: lastMoveUci,
                                          bestMoveUci: bestMoveArrowUci,
                                          annotationSymbol: annotationSymbol,
                                          annotationColor: annotationColor,
                                          annotationSquare: annotationSquare,
                                          interactive: boardInteractive,
                                          validMoves: validMoves,
                                          onMovePlayed: currentMove == null
                                              ? null
                                              : (uci) => _handleRetryMovePlayed(
                                                    currentMove,
                                                    uci,
                                                  ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  _BoardPlayerLabel(
                                    name: _whiteAtBottom
                                        ? widget.game.whitePlayer
                                        : widget.game.blackPlayer,
                                    rating: _whiteAtBottom
                                        ? widget.game.whiteRating
                                        : widget.game.blackRating,
                                    isWhite: _whiteAtBottom,
                                    accuracy: _whiteAtBottom
                                        ? widget.game.whiteAccuracy
                                        : widget.game.blackAccuracy,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  header,
                                  const SizedBox(height: 12),
                                  evalGraph,
                                  const SizedBox(height: 12),
                                  coachCard,
                                  const SizedBox(height: 12),
                                  moveStrip,
                                  const SizedBox(height: 12),
                                  navBar,
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              // Mobile / narrow stacked layout (< 840px)
              const horizontalPadding = 12.0;
              final boardSize = (constraints.maxWidth -
                      horizontalPadding * 2 -
                      28 -
                      8)
                  .clamp(220.0, 440.0)
                  .toDouble();

              return SingleChildScrollView(
                key: const Key('review_mobile_scroll'),
                physics: scrollPhysics,
                padding: const EdgeInsets.fromLTRB(
                  horizontalPadding,
                  6,
                  horizontalPadding,
                  16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 10),
                    _BoardPlayerLabel(
                      name: _whiteAtBottom
                          ? widget.game.blackPlayer
                          : widget.game.whitePlayer,
                      rating: _whiteAtBottom
                          ? widget.game.blackRating
                          : widget.game.whiteRating,
                      isWhite: !_whiteAtBottom,
                      accuracy: _whiteAtBottom
                          ? widget.game.blackAccuracy
                          : widget.game.whiteAccuracy,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: boardSize,
                          child: EvalBar(
                            cpWhite: evalCp,
                            mateWhite: evalMate,
                            isWhiteToMove: evalIsWhiteToMove,
                            whiteAtBottom: _whiteAtBottom,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _wrapBoardWithScrollLock(
                          interactive: boardInteractive,
                          child: ReviewBoard(
                            size: boardSize,
                            fen: displayFen,
                            whiteAtBottom: _whiteAtBottom,
                            lastMoveUci: lastMoveUci,
                            bestMoveUci: bestMoveArrowUci,
                            annotationSymbol: annotationSymbol,
                            annotationColor: annotationColor,
                            annotationSquare: annotationSquare,
                            interactive: boardInteractive,
                            validMoves: validMoves,
                            onMovePlayed: currentMove == null
                                ? null
                                : (uci) =>
                                    _handleRetryMovePlayed(currentMove, uci),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _BoardPlayerLabel(
                      name: _whiteAtBottom
                          ? widget.game.whitePlayer
                          : widget.game.blackPlayer,
                      rating: _whiteAtBottom
                          ? widget.game.whiteRating
                          : widget.game.blackRating,
                      isWhite: _whiteAtBottom,
                      accuracy: _whiteAtBottom
                          ? widget.game.whiteAccuracy
                          : widget.game.blackAccuracy,
                    ),
                    const SizedBox(height: 10),
                    coachCard,
                    const SizedBox(height: 10),
                    evalGraph,
                    const SizedBox(height: 10),
                    moveStrip,
                  ],
                ),
              );
            },
          );
        },
      ),
    );
      },
    );
  }
}

class _GameReviewHeader extends StatelessWidget {
  const _GameReviewHeader({required this.game});

  final Game game;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final opening = (game.openingName != null &&
            game.openingName!.trim().isNotEmpty)
        ? (game.ecoCode != null && game.ecoCode!.trim().isNotEmpty
            ? '${game.ecoCode} · ${game.openingName}'
            : game.openingName!)
        : 'Standard Chess';

    final whiteAcc =
        game.whiteAccuracy != null ? '${game.whiteAccuracy!.round()}%' : '--';
    final blackAcc =
        game.blackAccuracy != null ? '${game.blackAccuracy!.round()}%' : '--';

    return Container(
      key: const Key('review_header'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${game.whitePlayer} (${game.whiteRating}) vs ${game.blackPlayer} (${game.blackRating})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: palette.background,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: palette.border),
                ),
                child: Text(
                  game.result,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: palette.textSubtle,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                opening,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: palette.textMuted,
                ),
              ),
              Text(
                'White Acc $whiteAcc · Black Acc $blackAcc',
                key: const Key('review_accuracy_summary'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: palette.emeraldLight,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BoardPlayerLabel extends StatelessWidget {
  const _BoardPlayerLabel({
    required this.name,
    required this.rating,
    required this.isWhite,
    this.accuracy,
  });

  final String name;
  final int rating;
  final bool isWhite;
  final double? accuracy;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: isWhite ? palette.textPrimary : palette.background,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: palette.disabled),
          ),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          '($rating)',
          style: TextStyle(
            fontSize: 12,
            color: palette.textMuted,
          ),
        ),
        const Spacer(),
        if (accuracy != null)
          Text(
            '${accuracy!.toStringAsFixed(1)}%',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: palette.emeraldLight,
            ),
          ),
      ],
    );
  }
}

class _MoveListStrip extends StatefulWidget {
  const _MoveListStrip({
    required this.moves,
    required this.currentPly,
    required this.onSelectPly,
  });

  final List<Move> moves;
  final int currentPly;
  final ValueChanged<int> onSelectPly;

  @override
  State<_MoveListStrip> createState() => _MoveListStripState();
}

class _MoveListStripState extends State<_MoveListStrip> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToCurrentPly(animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant _MoveListStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPly != widget.currentPly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToCurrentPly(animate: true);
      });
    }
  }

  void _scrollToCurrentPly({required bool animate}) {
    if (!mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0) return;

    if (widget.currentPly <= 0) {
      if (animate) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(0);
      }
      return;
    }

    final idx = widget.moves.indexWhere((m) => m.ply == widget.currentPly);
    if (idx < 0) return;
    const estimatedChipWidth = 74.0;
    final viewport = position.viewportDimension;
    final targetOffset = (idx * estimatedChipWidth - (viewport - estimatedChipWidth) / 2)
        .clamp(0.0, position.maxScrollExtent);

    if (animate) {
      _scrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollController.jumpTo(targetOffset);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SizedBox(
      key: const Key('move_list_strip'),
      height: 44,
      child: ListView.separated(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        itemCount: widget.moves.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final move = widget.moves[index];
          final isActive = move.ply == widget.currentPly;
          final moveNum = (move.ply + 1) ~/ 2;
          final prefix = move.ply.isOdd ? '$moveNum. ' : '';
          final cls = MoveClassification.fromDbValue(move.classification);
          final style = ClassificationStyle.of(cls);

          return InkWell(
            key: Key('move_chip_${move.ply}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => widget.onSelectPly(move.ply),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isActive
                    ? palette.emerald.withValues(alpha: 0.22)
                    : palette.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isActive ? palette.emerald : palette.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$prefix${move.sanMove}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive
                          ? palette.textPrimary
                          : palette.textSubtle,
                    ),
                  ),
                  if (cls != MoveClassification.good &&
                      cls != MoveClassification.book) ...[
                    const SizedBox(width: 4),
                    Text(
                      style.symbol,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: style.color,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _NavigationControlsBar extends StatelessWidget {
  const _NavigationControlsBar({
    required this.currentPly,
    required this.maxPly,
    required this.onFirst,
    required this.onPrev,
    required this.onNext,
    required this.onLast,
  });

  final int currentPly;
  final int maxPly;
  final VoidCallback onFirst;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onLast;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final canBack = currentPly > 0;
    final canForward = currentPly < maxPly;

    return Container(
      key: const Key('review_nav_controls'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            key: const Key('nav_first_button'),
            onPressed: canBack ? onFirst : null,
            tooltip: 'First move',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.first_page_rounded),
            color: palette.textPrimary,
            disabledColor: palette.disabled,
          ),
          IconButton(
            key: const Key('nav_prev_button'),
            onPressed: canBack ? onPrev : null,
            tooltip: 'Previous move',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.chevron_left_rounded),
            color: palette.textPrimary,
            disabledColor: palette.disabled,
          ),
          Text(
            'Ply $currentPly / $maxPly',
            key: const Key('nav_ply_counter'),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: palette.textSubtle,
            ),
          ),
          IconButton(
            key: const Key('nav_next_button'),
            onPressed: canForward ? onNext : null,
            tooltip: 'Next move',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.chevron_right_rounded),
            color: palette.textPrimary,
            disabledColor: palette.disabled,
          ),
          IconButton(
            key: const Key('nav_last_button'),
            onPressed: canForward ? onLast : null,
            tooltip: 'Last move',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.last_page_rounded),
            color: palette.textPrimary,
            disabledColor: palette.disabled,
          ),
        ],
      ),
    );
  }
}
