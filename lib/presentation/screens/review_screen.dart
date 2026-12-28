import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/puzzle_evaluator.dart';
import '../../domain/coach/template_realizer.dart';
import '../../domain/engine/chess_rules.dart';
import '../../domain/models/insights_models.dart';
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
/// tappable eval graph, plain-English coach card, Best Line & Why It Fails PV
/// preview, Quiz/Explore modes, and Retry Mistake puzzle mode.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({
    super.key,
    required this.game,
    this.showOverviewOnOpen = false,
    this.initialPly,
  });

  final Game game;

  /// When `true`, automatically displays [GameReviewOverviewSheet] once the
  /// game's analyzed moves finish loading.
  final bool showOverviewOnOpen;

  /// Optional starting ply to open the review directly at a specific moment
  /// (e.g. jumping from Learning or Insights).
  final int? initialPly;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  static const PuzzleMoveEvaluator _puzzleEvaluator = PuzzleMoveEvaluator();

  late bool _whiteAtBottom;
  int _currentPly = 0;
  bool _isDraggingBoard = false;
  bool _overviewShownOnce = false;

  // Show Best Line PV state
  bool _isShowingBestLine = false;
  List<_PvStep> _pvSteps = const <_PvStep>[];
  int _pvStepIndex = 0;

  // Why It Fails refutation PV state
  bool _isShowingRefutation = false;
  List<_PvStep> _refutationSteps = const <_PvStep>[];
  int _refutationStepIndex = 0;

  // Retry Mistake state
  bool _isRetryingMistake = false;
  RetryFeedbackStatus _retryStatus = RetryFeedbackStatus.waiting;
  String? _retryBoardFen;
  String? _retryLastMoveUci;
  String? _retryAlternateSan;
  int _retryAttemptGeneration = 0;

  // Quiz mode state (hides arrows & explanations on unretried user mistakes)
  bool _quizMode = false;
  final Set<int> _revealedOrRetriedMoveIds = <int>{};

  // Explore ("what-if") mode state
  bool _isExploring = false;
  String? _exploreFen;
  String? _exploreLastMoveUci;
  int? _exploreCpWhite;
  int? _exploreMateWhite;
  String? _exploreBestReplyUci;
  String? _exploreBestReplySan;
  bool _isExploreThinking = false;
  int _exploreEvalGeneration = 0;
  final List<String> _exploreLineSans = <String>[];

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

  static List<int> _collectKeyMomentPlies(List<Move> moves) {
    final plies = <int>[];
    for (final move in moves) {
      final cls = MoveClassification.fromDbValue(move.classification);
      if (cls == MoveClassification.blunder ||
          cls == MoveClassification.miss ||
          cls == MoveClassification.mistake) {
        plies.add(move.ply);
      }
    }
    return plies;
  }

  static int? _findPrevKeyMoment(List<int> keyPlies, int currentPly) {
    for (var i = keyPlies.length - 1; i >= 0; i--) {
      if (keyPlies[i] < currentPly) return keyPlies[i];
    }
    return null;
  }

  static int? _findNextKeyMoment(List<int> keyPlies, int currentPly) {
    for (final ply in keyPlies) {
      if (ply > currentPly) return ply;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _whiteAtBottom = widget.game.userColor.trim().toLowerCase() != 'black';
    _currentPly = math.max(0, widget.initialPly ?? 0);
  }

  void _clearSpecialModes() {
    _isShowingBestLine = false;
    _pvSteps = const <_PvStep>[];
    _pvStepIndex = 0;
    _isShowingRefutation = false;
    _refutationSteps = const <_PvStep>[];
    _refutationStepIndex = 0;
    _isRetryingMistake = false;
    _retryStatus = RetryFeedbackStatus.waiting;
    _retryBoardFen = null;
    _retryLastMoveUci = null;
    _retryAlternateSan = null;
    _retryAttemptGeneration++;
    _isExploring = false;
    _exploreFen = null;
    _exploreLastMoveUci = null;
    _exploreCpWhite = null;
    _exploreMateWhite = null;
    _exploreBestReplyUci = null;
    _exploreBestReplySan = null;
    _isExploreThinking = false;
    _exploreEvalGeneration++;
    _exploreLineSans.clear();
    _isDraggingBoard = false;
  }

  void _goToPly(int ply, int maxPly) {
    final target = ply.clamp(0, maxPly);
    if (target == _currentPly &&
        !_isShowingBestLine &&
        !_isShowingRefutation &&
        !_isRetryingMistake &&
        !_isExploring) {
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

  void _toggleQuizMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _quizMode = !_quizMode;
      if (_quizMode) {
        _isShowingBestLine = false;
        _pvSteps = const <_PvStep>[];
        _pvStepIndex = 0;
        _isShowingRefutation = false;
        _refutationSteps = const <_PvStep>[];
        _refutationStepIndex = 0;
      }
    });
  }

  void _toggleExploreMode(String baseFen, int? baseCp, int? baseMate) {
    HapticFeedback.selectionClick();
    if (_isExploring) {
      setState(() {
        _clearSpecialModes();
      });
      return;
    }
    setState(() {
      _clearSpecialModes();
      _isExploring = true;
      _exploreFen = baseFen;
      _exploreLastMoveUci = null;
      _exploreCpWhite = baseCp;
      _exploreMateWhite = baseMate;
      _exploreBestReplyUci = null;
      _exploreBestReplySan = null;
      _isExploreThinking = false;
      _exploreLineSans.clear();
    });
  }

  void _resetExplore(String baseFen, int? baseCp, int? baseMate) {
    HapticFeedback.selectionClick();
    setState(() {
      _exploreEvalGeneration++;
      _exploreFen = baseFen;
      _exploreLastMoveUci = null;
      _exploreCpWhite = baseCp;
      _exploreMateWhite = baseMate;
      _exploreBestReplyUci = null;
      _exploreBestReplySan = null;
      _isExploreThinking = false;
      _exploreLineSans.clear();
      _isDraggingBoard = false;
    });
  }

  Future<void> _handleExploreMovePlayed(String playedUci) async {
    if (!_isExploring || _exploreFen == null) return;
    final fromFen = _exploreFen!;
    final san = uciToSanRules(fromFen, playedUci) ?? playedUci;
    final nextFen = applyUciMoveRules(fromFen, playedUci);
    if (nextFen == null) return;

    final gen = ++_exploreEvalGeneration;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _exploreFen = nextFen;
      _exploreLastMoveUci = playedUci;
      _exploreLineSans.add(san);
      _exploreBestReplyUci = null;
      _exploreBestReplySan = null;
      _isExploreThinking = !ref.read(analysisControllerProvider).isBusy;
      _isDraggingBoard = false;
    });

    if (ref.read(analysisControllerProvider).isBusy) return;

    try {
      final engine = ref.read(chessEngineProvider);
      final eval = await engine.evaluate(
        nextFen,
        depth: 12,
        movetimeMs: 220,
      );
      if (!mounted || !_isExploring || gen != _exploreEvalGeneration) return;
      final replyUci = eval.bestMoveUci.trim();
      final replySan = replyUci.length >= 4
          ? (uciToSanRules(nextFen, replyUci) ?? replyUci)
          : null;
      setState(() {
        _exploreCpWhite = eval.primary.cpWhite;
        _exploreMateWhite = eval.primary.mateWhite;
        _exploreBestReplyUci = replyUci.length >= 4 ? replyUci : null;
        _exploreBestReplySan = replySan;
        _isExploreThinking = false;
      });
    } catch (_) {
      if (!mounted || gen != _exploreEvalGeneration) return;
      setState(() {
        _isExploreThinking = false;
      });
    }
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

  void _toggleRefutation(Move move) {
    HapticFeedback.selectionClick();
    if (_isShowingRefutation) {
      setState(() {
        _isShowingRefutation = false;
        _refutationSteps = const <_PvStep>[];
        _refutationStepIndex = 0;
      });
      return;
    }

    final rawPv = move.refutationPvUci?.trim() ?? '';
    if (rawPv.isEmpty) return;
    final tokens =
        rawPv.split(RegExp(r'\s+')).where((t) => t.length >= 4).toList();
    if (tokens.isEmpty) return;

    final steps = <_PvStep>[_PvStep(fen: move.fenAfter)];
    var currentFen = move.fenAfter;
    for (final uci in tokens) {
      final san = uciToSanRules(currentFen, uci) ?? uci;
      final nextFen = applyUciMoveRules(currentFen, uci);
      if (nextFen == null) break;
      steps.add(_PvStep(fen: nextFen, uciMove: uci, sanMove: san));
      currentFen = nextFen;
    }

    setState(() {
      _clearSpecialModes();
      _isShowingRefutation = true;
      _refutationSteps = steps;
      _refutationStepIndex = steps.length > 1 ? 1 : 0;
    });
  }

  void _stepRefutation(int delta) {
    if (!_isShowingRefutation || _refutationSteps.isEmpty) return;
    final next =
        (_refutationStepIndex + delta).clamp(0, _refutationSteps.length - 1);
    if (next == _refutationStepIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _refutationStepIndex = next;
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
      _retryAlternateSan = null;
    });
  }

  void _exitRetryMistake() {
    HapticFeedback.selectionClick();
    setState(() {
      _isRetryingMistake = false;
      _retryStatus = RetryFeedbackStatus.waiting;
      _retryBoardFen = null;
      _retryLastMoveUci = null;
      _retryAlternateSan = null;
      _retryAttemptGeneration++;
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
      _revealedOrRetriedMoveIds.add(move.id);
      _retryAttemptGeneration++;
      _retryStatus = RetryFeedbackStatus.revealed;
      _retryBoardFen = solvedFen ?? move.fenBefore;
      _retryLastMoveUci = bestUci.length >= 4 ? bestUci : null;
      _retryAlternateSan = null;
      _isDraggingBoard = false;
    });
  }

  Future<void> _handleRetryMovePlayed(Move move, String playedUci) async {
    if (!_isRetryingMistake) return;
    if (_retryStatus == RetryFeedbackStatus.correct ||
        _retryStatus == RetryFeedbackStatus.correctAlternate ||
        _retryStatus == RetryFeedbackStatus.revealed ||
        _retryStatus == RetryFeedbackStatus.checking) {
      return;
    }

    final attemptGen = ++_retryAttemptGeneration;
    final actual = playedUci.trim().toLowerCase();
    final expected = (move.bestMoveUci ?? '').trim().toLowerCase();
    final gameBlunder = move.uciMove.trim().toLowerCase();

    final opponentName = widget.game.userColor.trim().toLowerCase() == 'black'
        ? widget.game.whitePlayer
        : widget.game.blackPlayer;
    final puzzle = MistakePuzzle(
      move: move,
      gameId: widget.game.id,
      userColor: widget.game.userColor,
      opponentName: opponentName,
      playedAt: widget.game.playedAt,
      openingName: widget.game.openingName,
      ecoCode: widget.game.ecoCode,
    );

    final isIncompletePromotion = expected.length == 5 &&
        actual.length == 4 &&
        expected.startsWith(actual);
    final needsAsyncEngineCheck = actual.isNotEmpty &&
        actual != expected &&
        actual != gameBlunder &&
        !isIncompletePromotion &&
        applyUciMoveRules(move.fenBefore, actual) != null &&
        (move.cpEvalBefore != null || move.mateEvalBefore != null) &&
        !ref.read(analysisControllerProvider).isBusy;

    if (needsAsyncEngineCheck && mounted) {
      setState(() {
        _retryStatus = RetryFeedbackStatus.checking;
        _isDraggingBoard = false;
      });
    }

    final result = await _puzzleEvaluator.evaluateAttempt(
      puzzle: puzzle,
      playedUci: playedUci,
      engine: needsAsyncEngineCheck ? ref.read(chessEngineProvider) : null,
      canUseEngine: needsAsyncEngineCheck,
    );

    if (!mounted || !_isRetryingMistake || attemptGen != _retryAttemptGeneration) {
      return;
    }

    if (result.isAccepted) {
      unawaited(HapticFeedback.mediumImpact());
      final cls = MoveClassification.fromDbValue(move.classification);
      if (cls == MoveClassification.blunder || cls == MoveClassification.miss) {
        unawaited(
          ref.read(appDatabaseProvider).markPuzzleSolved(
                moveId: move.id,
                username: widget.game.username,
              ),
        );
      }
      setState(() {
        _revealedOrRetriedMoveIds.add(move.id);
        _retryStatus = result.verdict == PuzzleMoveVerdict.alternateExcellent
            ? RetryFeedbackStatus.correctAlternate
            : RetryFeedbackStatus.correct;
        _retryAlternateSan = result.playedSan;
        _retryBoardFen = result.afterFen ?? move.fenBefore;
        _retryLastMoveUci = result.playedUci;
        _isDraggingBoard = false;
      });
    } else if (result.verdict == PuzzleMoveVerdict.playableButWeaker) {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _retryStatus = RetryFeedbackStatus.playable;
        _retryBoardFen = move.fenBefore;
        _retryLastMoveUci = null;
        _isDraggingBoard = false;
      });
    } else {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _retryStatus = RetryFeedbackStatus.incorrect;
        _retryBoardFen = move.fenBefore;
        _retryLastMoveUci = null;
        _isDraggingBoard = false;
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
    final List<int> loadedKeyMoments = loadedMoves != null
        ? _collectKeyMomentPlies(loadedMoves)
        : const <int>[];
    final int? loadedPrevMistake =
        _findPrevKeyMoment(loadedKeyMoments, loadedEffectivePly);
    final int? loadedNextMistake =
        _findNextKeyMoment(loadedKeyMoments, loadedEffectivePly);
    final Move? loadedCurrentMove =
        (loadedMoves != null && loadedEffectivePly > 0)
            ? loadedMoves[loadedEffectivePly - 1]
            : null;
    final String loadedBaseFen = loadedCurrentMove != null
        ? loadedCurrentMove.fenAfter
        : (loadedMoves != null && loadedMoves.isNotEmpty
            ? loadedMoves.first.fenBefore
            : _kInitialFen);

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
          onJumpToPly: (ply) {
            if (mounted && loadedMoves.isNotEmpty) {
              _goToPly(ply, loadedMoves.length);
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
              if (loadedMoves != null && loadedMoves.isNotEmpty) ...[
                _AppBarModeChip(
                  key: const Key('review_quiz_toggle'),
                  label: 'Quiz',
                  icon: Icons.quiz_outlined,
                  active: _quizMode,
                  activeColor: palette.amber,
                  activeTextColor: palette.amberLight,
                  tooltip: _quizMode
                      ? 'Disable Quiz mode'
                      : 'Quiz mode: hide answers on your mistakes',
                  onTap: _toggleQuizMode,
                ),
                const SizedBox(width: 4),
                _AppBarModeChip(
                  key: const Key('review_explore_toggle'),
                  label: 'Explore',
                  icon: Icons.explore_outlined,
                  active: _isExploring,
                  activeColor: palette.sky,
                  activeTextColor: palette.sky,
                  tooltip: _isExploring
                      ? 'Exit Explore mode'
                      : 'Explore what-if moves with Stockfish',
                  onTap: () => _toggleExploreMode(
                    loadedBaseFen,
                    loadedCurrentMove?.cpEvalAfter,
                    loadedCurrentMove?.mateEvalAfter,
                  ),
                ),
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
                      onJumpToPly: (ply) {
                        if (mounted) {
                          _goToPly(ply, loadedMoves.length);
                        }
                      },
                    );
                  },
                  tooltip: 'Game overview',
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 48),
                  icon: const Icon(Icons.assessment_outlined),
                ),
              ],
              IconButton(
                key: const Key('flip_board_button'),
                onPressed: _toggleFlip,
                tooltip: 'Flip board',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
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
                            hasPrevMistake: loadedPrevMistake != null,
                            hasNextMistake: loadedNextMistake != null,
                            onFirst: () => _goToPly(0, loadedMaxPly),
                            onPrevMistake: loadedPrevMistake == null
                                ? null
                                : () =>
                                    _goToPly(loadedPrevMistake, loadedMaxPly),
                            onPrev: () =>
                                _goToPly(loadedEffectivePly - 1, loadedMaxPly),
                            onNext: () =>
                                _goToPly(loadedEffectivePly + 1, loadedMaxPly),
                            onNextMistake: loadedNextMistake == null
                                ? null
                                : () =>
                                    _goToPly(loadedNextMistake, loadedMaxPly),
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
          final keyMomentPlies = _collectKeyMomentPlies(moves);
          final prevMistakePly =
              _findPrevKeyMoment(keyMomentPlies, effectivePly);
          final nextMistakePly =
              _findNextKeyMoment(keyMomentPlies, effectivePly);

          final isQuizHidden = _quizMode &&
              !_isRetryingMistake &&
              !_isExploring &&
              currentMove != null &&
              CoachCard.canRetryMove(
                move: currentMove,
                userColor: widget.game.userColor,
              ) &&
              !_revealedOrRetriedMoveIds.contains(currentMove.id);

          final baseGameFen = currentMove != null
              ? currentMove.fenAfter
              : (moves.isNotEmpty ? moves.first.fenBefore : _kInitialFen);

          // Determine board display state
          String displayFen;
          String? lastMoveUci;
          String? bestMoveArrowUci;
          String? annotationSymbol;
          Color? annotationColor;
          String? annotationSquare;
          bool boardInteractive = false;
          Map<String, Set<String>>? validMoves;

          if (_isExploring) {
            displayFen = _exploreFen ?? baseGameFen;
            lastMoveUci = _exploreLastMoveUci;
            bestMoveArrowUci = _exploreBestReplyUci;
            boardInteractive = true;
            validMoves = _getLegalMovesForFen(displayFen);
          } else if (_isRetryingMistake && currentMove != null) {
            displayFen = _retryBoardFen ?? currentMove.fenBefore;
            lastMoveUci = _retryLastMoveUci;
            final isSolved = _retryStatus == RetryFeedbackStatus.correct ||
                _retryStatus == RetryFeedbackStatus.correctAlternate ||
                _retryStatus == RetryFeedbackStatus.revealed;
            bestMoveArrowUci = isSolved ? currentMove.bestMoveUci : null;
            boardInteractive =
                !isSolved && _retryStatus != RetryFeedbackStatus.checking;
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
          } else if (_isShowingRefutation && _refutationSteps.isNotEmpty) {
            final idx = _refutationStepIndex.clamp(0, _refutationSteps.length - 1);
            final step = _refutationSteps[idx];
            displayFen = step.fen;
            lastMoveUci = step.uciMove;
            bestMoveArrowUci = (idx + 1 < _refutationSteps.length)
                ? _refutationSteps[idx + 1].uciMove
                : null;
          } else if (currentMove != null) {
            displayFen = currentMove.fenAfter;
            lastMoveUci = currentMove.uciMove;
            if (!isQuizHidden) {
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
            }
          } else {
            displayFen = baseGameFen;
          }

          // Sync EvalBar & CoachCard with the active mode's position.
          final int? evalCp;
          final int? evalMate;
          final String evalFen;
          if (_isExploring) {
            evalCp = _exploreCpWhite;
            evalMate = _exploreMateWhite;
            evalFen = displayFen;
          } else if ((_isRetryingMistake || _isShowingBestLine) &&
              currentMove != null) {
            evalCp = currentMove.cpEvalBefore ?? currentMove.cpEvalAfter;
            evalMate = currentMove.mateEvalBefore ??
                (currentMove.cpEvalBefore == null
                    ? currentMove.mateEvalAfter
                    : null);
            evalFen = currentMove.fenBefore;
          } else if (_isShowingRefutation && currentMove != null) {
            evalCp = currentMove.cpEvalAfter;
            evalMate = currentMove.mateEvalAfter;
            evalFen = currentMove.fenAfter;
          } else {
            evalCp = currentMove?.cpEvalAfter;
            evalMate = currentMove?.mateEvalAfter;
            evalFen = displayFen;
          }
          final evalIsWhiteToMove = _isWhiteToMoveFromFen(evalFen);
          final material = _MaterialState.fromFen(displayFen);

          final pvTotalSteps =
              _pvSteps.isNotEmpty ? _pvSteps.length - 1 : 0;
          final String? pvCurrentSan =
              (_isShowingBestLine &&
                      _pvStepIndex >= 0 &&
                      _pvStepIndex < _pvSteps.length)
                  ? _pvSteps[_pvStepIndex].sanMove
                  : null;

          final refutationTotalSteps =
              _refutationSteps.isNotEmpty ? _refutationSteps.length - 1 : 0;
          final String? refutationCurrentSan =
              (_isShowingRefutation &&
                      _refutationStepIndex >= 0 &&
                      _refutationStepIndex < _refutationSteps.length)
                  ? _refutationSteps[_refutationStepIndex].sanMove
                  : null;

          final scrollPhysics = _isDraggingBoard
              ? const NeverScrollableScrollPhysics()
              : null;

          final ValueChanged<String>? boardMoveHandler = _isExploring
              ? (uci) => unawaited(_handleExploreMovePlayed(uci))
              : (currentMove == null
                  ? null
                  : (uci) => unawaited(
                        _handleRetryMovePlayed(currentMove, uci),
                      ));

          return LayoutBuilder(
            builder: (context, constraints) {
              final header = _GameReviewHeader(game: widget.game);
              final exploreBanner = _isExploring
                  ? _ExploreBanner(
                      lineSans: _exploreLineSans,
                      bestReplySan: _exploreBestReplySan,
                      isThinking: _isExploreThinking,
                      evalLabel: EvalBar.formatEvalLabel(
                        cpWhite: _exploreCpWhite,
                        mateWhite: _exploreMateWhite,
                        isWhiteToMove: evalIsWhiteToMove,
                      ),
                      onReset: () => _resetExplore(
                        baseGameFen,
                        currentMove?.cpEvalAfter,
                        currentMove?.mateEvalAfter,
                      ),
                      onExit: () => _toggleExploreMode(
                        baseGameFen,
                        currentMove?.cpEvalAfter,
                        currentMove?.mateEvalAfter,
                      ),
                    )
                  : null;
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
                isShowingRefutation: _isShowingRefutation,
                refutationStepIndex: _refutationStepIndex,
                refutationTotalSteps: refutationTotalSteps,
                refutationCurrentSan: refutationCurrentSan,
                onToggleRefutation: currentMove == null
                    ? null
                    : () => _toggleRefutation(currentMove),
                onRefutationPrev: () => _stepRefutation(-1),
                onRefutationNext: () => _stepRefutation(1),
                isRetryingMistake: _isRetryingMistake,
                retryStatus: _retryStatus,
                retryAlternateSan: _retryAlternateSan,
                onStartRetry: currentMove == null
                    ? null
                    : () => _startRetryMistake(currentMove),
                onExitRetry: _exitRetryMistake,
                onShowSolution: currentMove == null
                    ? null
                    : () => _showRetrySolution(currentMove),
                isQuizHidden: isQuizHidden,
                onRevealQuiz: currentMove == null
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _revealedOrRetriedMoveIds.add(currentMove.id);
                        });
                      },
              );
              final moveStrip = _MoveListStrip(
                moves: moves,
                currentPly: effectivePly,
                onSelectPly: (ply) => _goToPly(ply, maxPly),
              );
              final navBar = _NavigationControlsBar(
                currentPly: effectivePly,
                maxPly: maxPly,
                hasPrevMistake: prevMistakePly != null,
                hasNextMistake: nextMistakePly != null,
                onFirst: () => _goToPly(0, maxPly),
                onPrevMistake: prevMistakePly == null
                    ? null
                    : () => _goToPly(prevMistakePly, maxPly),
                onPrev: () => _goToPly(effectivePly - 1, maxPly),
                onNext: () => _goToPly(effectivePly + 1, maxPly),
                onNextMistake: nextMistakePly == null
                    ? null
                    : () => _goToPly(nextMistakePly, maxPly),
                onLast: () => _goToPly(maxPly, maxPly),
              );

              final topIsWhite = !_whiteAtBottom;
              final topPlayerLabel = _BoardPlayerLabel(
                name: topIsWhite
                    ? widget.game.whitePlayer
                    : widget.game.blackPlayer,
                rating: topIsWhite
                    ? widget.game.whiteRating
                    : widget.game.blackRating,
                isWhite: topIsWhite,
                accuracy: topIsWhite
                    ? widget.game.whiteAccuracy
                    : widget.game.blackAccuracy,
                capturedSymbols: topIsWhite
                    ? material.capturedByWhite
                    : material.capturedByBlack,
                materialAdvantage: topIsWhite
                    ? material.whiteAdvantage
                    : material.blackAdvantage,
              );
              final bottomIsWhite = _whiteAtBottom;
              final bottomPlayerLabel = _BoardPlayerLabel(
                name: bottomIsWhite
                    ? widget.game.whitePlayer
                    : widget.game.blackPlayer,
                rating: bottomIsWhite
                    ? widget.game.whiteRating
                    : widget.game.blackRating,
                isWhite: bottomIsWhite,
                accuracy: bottomIsWhite
                    ? widget.game.whiteAccuracy
                    : widget.game.blackAccuracy,
                capturedSymbols: bottomIsWhite
                    ? material.capturedByWhite
                    : material.capturedByBlack,
                materialAdvantage: bottomIsWhite
                    ? material.whiteAdvantage
                    : material.blackAdvantage,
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
                                  topPlayerLabel,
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
                                          onMovePlayed: boardMoveHandler,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  bottomPlayerLabel,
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
                                  if (exploreBanner != null) ...[
                                    const SizedBox(height: 10),
                                    exploreBanner,
                                  ],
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
              final maxBoardByWidth = constraints.maxWidth -
                  horizontalPadding * 2 -
                  28 -
                  8;
              final maxBoardByHeight =
                  math.max(180.0, constraints.maxHeight - 130.0);
              final boardSize = math
                  .min(maxBoardByWidth, maxBoardByHeight)
                  .clamp(180.0, 440.0)
                  .toDouble();
              final boardColumnWidth = boardSize + 36;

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
                    const SizedBox(height: 8),
                    Center(
                      child: SizedBox(
                        width: boardColumnWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            topPlayerLabel,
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
                                    onMovePlayed: boardMoveHandler,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            bottomPlayerLabel,
                          ],
                        ),
                      ),
                    ),
                    if (exploreBanner != null) ...[
                      const SizedBox(height: 10),
                      exploreBanner,
                    ],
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

class _AppBarModeChip extends StatelessWidget {
  const _AppBarModeChip({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.activeColor,
    required this.activeTextColor,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final Color activeColor;
  final Color activeTextColor;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? activeColor.withValues(alpha: 0.18)
                : palette.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: active
                  ? activeColor.withValues(alpha: 0.7)
                  : palette.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: active ? activeTextColor : palette.textSubtle,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: active ? activeTextColor : palette.textSubtle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExploreBanner extends StatelessWidget {
  const _ExploreBanner({
    required this.lineSans,
    required this.bestReplySan,
    required this.isThinking,
    required this.evalLabel,
    required this.onReset,
    required this.onExit,
  });

  final List<String> lineSans;
  final String? bestReplySan;
  final bool isThinking;
  final String evalLabel;
  final VoidCallback onReset;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final statusText = lineSans.isEmpty
        ? 'Play any legal move on the board to test lines with Stockfish.'
        : isThinking
            ? 'Played ${lineSans.join(' ')} · Stockfish thinking...'
            : bestReplySan != null
                ? 'Played ${lineSans.join(' ')} · Best reply: $bestReplySan ($evalLabel)'
                : 'Played ${lineSans.join(' ')} · Eval $evalLabel';

    return Container(
      key: const Key('explore_mode_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: palette.sky.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.sky.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.explore_rounded, size: 18, color: palette.sky),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              statusText,
              key: const Key('explore_status_text'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: palette.textPrimary,
              ),
            ),
          ),
          if (lineSans.isNotEmpty) ...[
            const SizedBox(width: 6),
            TextButton(
              key: const Key('explore_reset_button'),
              onPressed: onReset,
              style: TextButton.styleFrom(
                foregroundColor: palette.sky,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: const Size(44, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Reset',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
          IconButton(
            key: const Key('explore_exit_button'),
            onPressed: onExit,
            tooltip: 'Exit Explore mode',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: Icon(Icons.close_rounded, size: 18, color: palette.textSubtle),
          ),
        ],
      ),
    );
  }
}

class _MaterialState {
  const _MaterialState({
    required this.capturedByWhite,
    required this.capturedByBlack,
    required this.whiteAdvantage,
    required this.blackAdvantage,
  });

  final String capturedByWhite;
  final String capturedByBlack;
  final int whiteAdvantage;
  final int blackAdvantage;

  static _MaterialState fromFen(String fen) {
    final placement = fen.trim().split(RegExp(r'\s+')).first;
    final counts = <String, int>{
      'Q': 0,
      'R': 0,
      'B': 0,
      'N': 0,
      'P': 0,
      'q': 0,
      'r': 0,
      'b': 0,
      'n': 0,
      'p': 0,
    };
    for (var i = 0; i < placement.length; i++) {
      final ch = placement[i];
      if (counts.containsKey(ch)) {
        counts[ch] = counts[ch]! + 1;
      }
    }

    final whiteScore = counts['Q']! * 9 +
        counts['R']! * 5 +
        counts['B']! * 3 +
        counts['N']! * 3 +
        counts['P']!;
    final blackScore = counts['q']! * 9 +
        counts['r']! * 5 +
        counts['b']! * 3 +
        counts['n']! * 3 +
        counts['p']!;

    String buildCaptured(Map<String, int> start, Map<String, String> symbols) {
      final buf = StringBuffer();
      for (final entry in start.entries) {
        final missing = math.max(0, entry.value - (counts[entry.key] ?? 0));
        for (var i = 0; i < missing; i++) {
          buf.write(symbols[entry.key]!);
        }
      }
      return buf.toString();
    }

    final capturedByWhite = buildCaptured(
      const {'q': 1, 'r': 2, 'b': 2, 'n': 2, 'p': 8},
      const {'q': '♛', 'r': '♜', 'b': '♝', 'n': '♞', 'p': '♟'},
    );
    final capturedByBlack = buildCaptured(
      const {'Q': 1, 'R': 2, 'B': 2, 'N': 2, 'P': 8},
      const {'Q': '♕', 'R': '♖', 'B': '♗', 'N': '♘', 'P': '♙'},
    );

    final diff = whiteScore - blackScore;
    return _MaterialState(
      capturedByWhite: capturedByWhite,
      capturedByBlack: capturedByBlack,
      whiteAdvantage: diff > 0 ? diff : 0,
      blackAdvantage: diff < 0 ? -diff : 0,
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

    return Container(
      key: const Key('review_header'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Icon(
            Icons.menu_book_rounded,
            size: 14,
            color: palette.textMuted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              opening,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: palette.textSecondary,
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
    );
  }
}

class _BoardPlayerLabel extends StatelessWidget {
  const _BoardPlayerLabel({
    required this.name,
    required this.rating,
    required this.isWhite,
    this.accuracy,
    this.capturedSymbols = '',
    this.materialAdvantage = 0,
  });

  final String name;
  final int rating;
  final bool isWhite;
  final double? accuracy;
  final String capturedSymbols;
  final int materialAdvantage;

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
        const SizedBox(width: 4),
        Text(
          '($rating)',
          style: TextStyle(
            fontSize: 11.5,
            color: palette.textMuted,
          ),
        ),
        if (capturedSymbols.isNotEmpty || materialAdvantage > 0) ...[
          const SizedBox(width: 6),
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (capturedSymbols.isNotEmpty)
                  Flexible(
                    child: Text(
                      capturedSymbols,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.textMuted,
                        letterSpacing: -1.0,
                      ),
                    ),
                  ),
                if (materialAdvantage > 0) ...[
                  const SizedBox(width: 3),
                  Text(
                    '+$materialAdvantage',
                    key: Key(
                      isWhite
                          ? 'material_advantage_white'
                          : 'material_advantage_black',
                    ),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: palette.textSubtle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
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
    required this.hasPrevMistake,
    required this.hasNextMistake,
    required this.onFirst,
    required this.onPrevMistake,
    required this.onPrev,
    required this.onNext,
    required this.onNextMistake,
    required this.onLast,
  });

  final int currentPly;
  final int maxPly;
  final bool hasPrevMistake;
  final bool hasNextMistake;
  final VoidCallback onFirst;
  final VoidCallback? onPrevMistake;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback? onNextMistake;
  final VoidCallback onLast;

  static String formatMoveLabel(int currentPly, int maxPly) {
    final totalMoves = (maxPly + 1) ~/ 2;
    if (currentPly <= 0) {
      return 'Move 0 / $totalMoves';
    }
    final moveNum = (currentPly + 1) ~/ 2;
    return currentPly.isOdd
        ? 'Move $moveNum / $totalMoves'
        : 'Move $moveNum... / $totalMoves';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final canBack = currentPly > 0;
    final canForward = currentPly < maxPly;
    final moveLabel = formatMoveLabel(currentPly, maxPly);

    return Container(
      key: const Key('review_nav_controls'),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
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
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.first_page_rounded, size: 22),
            color: palette.textPrimary,
            disabledColor: palette.disabled,
          ),
          IconButton(
            key: const Key('nav_prev_mistake_button'),
            onPressed: hasPrevMistake ? onPrevMistake : null,
            tooltip: 'Previous key moment',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.skip_previous_rounded, size: 20),
            color: palette.amberLight,
            disabledColor: palette.disabled,
          ),
          IconButton(
            key: const Key('nav_prev_button'),
            onPressed: canBack ? onPrev : null,
            tooltip: 'Previous move',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.chevron_left_rounded, size: 24),
            color: palette.textPrimary,
            disabledColor: palette.disabled,
          ),
          Flexible(
            child: Text(
              moveLabel,
              key: const Key('nav_ply_counter'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: palette.textSubtle,
              ),
            ),
          ),
          IconButton(
            key: const Key('nav_next_button'),
            onPressed: canForward ? onNext : null,
            tooltip: 'Next move',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.chevron_right_rounded, size: 24),
            color: palette.textPrimary,
            disabledColor: palette.disabled,
          ),
          IconButton(
            key: const Key('nav_next_mistake_button'),
            onPressed: hasNextMistake ? onNextMistake : null,
            tooltip: 'Next key moment',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.skip_next_rounded, size: 20),
            color: palette.amberLight,
            disabledColor: palette.disabled,
          ),
          IconButton(
            key: const Key('nav_last_button'),
            onPressed: canForward ? onLast : null,
            tooltip: 'Last move',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.last_page_rounded, size: 22),
            color: palette.textPrimary,
            disabledColor: palette.disabled,
          ),
        ],
      ),
    );
  }
}
