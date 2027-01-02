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
import '../../domain/models/motif_fact.dart';
import '../../domain/models/move_classification.dart';
import '../providers/app_providers.dart';
import '../providers/voice_coach_provider.dart';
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

class _ExploreSnapshot {
  const _ExploreSnapshot({
    required this.fen,
    this.lastMoveUci,
    this.cpWhite,
    this.mateWhite,
    this.bestReplyUci,
    this.bestReplySan,
  });

  final String fen;
  final String? lastMoveUci;
  final int? cpWhite;
  final int? mateWhite;
  final String? bestReplyUci;
  final String? bestReplySan;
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
  VoiceCoachController? _voiceController;
  String? _lastAutoSpokenMoveKey;
  String? _lastPrefetchedMoveKey;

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
  bool _retryIsGameBlunder = false;
  String? _retryRefutationSan;
  int _retryAttemptsCount = 0;
  int _retryHintsUsed = 0;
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
  final List<_ExploreSnapshot> _exploreHistory = <_ExploreSnapshot>[];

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
    _voiceController = ref.read(voiceCoachProvider.notifier);
  }

  @override
  void dispose() {
    unawaited(_voiceController?.stop());
    super.dispose();
  }

  static final RegExp _squarePattern = RegExp(r'^[a-h][1-8]$');

  static Color _motifHighlightColor(Move? move) {
    if (move == null) return const Color(0xCC10B981);
    final cls = MoveClassification.fromDbValue(move.classification);
    return switch (cls) {
      MoveClassification.blunder => const Color(0xCCEF4444),
      MoveClassification.miss ||
      MoveClassification.mistake =>
        const Color(0xCCF97316),
      MoveClassification.inaccuracy => const Color(0xCCF59E0B),
      _ => const Color(0xCC10B981),
    };
  }

  static Set<String>? _extractMotifHighlightSquares(Move? move) {
    final raw = move?.motifFactsJson?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final fact = MotifFact.fromJsonString(raw);
      final squares = <String>{};
      for (final candidate in <String?>[
        fact.square,
        fact.targetSquare,
        fact.secondaryTargetSquare,
      ]) {
        final sq = candidate?.trim().toLowerCase();
        if (sq != null && _squarePattern.hasMatch(sq)) {
          squares.add(sq);
        }
      }
      return squares.isEmpty ? null : squares;
    } catch (_) {
      return null;
    }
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
    _retryIsGameBlunder = false;
    _retryRefutationSan = null;
    _retryAttemptsCount = 0;
    _retryHintsUsed = 0;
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
    _exploreHistory.clear();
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
    unawaited(HapticFeedback.selectionClick());
    unawaited(_voiceController?.stop());
    _lastAutoSpokenMoveKey = null;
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

  void _selectReviewMode() {
    if (!_quizMode && !_isExploring) return;
    HapticFeedback.selectionClick();
    setState(() {
      _quizMode = false;
      _clearSpecialModes();
    });
  }

  void _toggleQuizMode() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_isExploring) {
        _clearSpecialModes();
        _quizMode = true;
        return;
      }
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
      _quizMode = false;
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
      _exploreHistory.clear();
    });
  }

  void _exploreUndo() {
    if (!_isExploring || _exploreHistory.isEmpty) return;
    HapticFeedback.selectionClick();
    final previous = _exploreHistory.removeLast();
    setState(() {
      _exploreEvalGeneration++;
      if (_exploreLineSans.isNotEmpty) {
        _exploreLineSans.removeLast();
      }
      _exploreFen = previous.fen;
      _exploreLastMoveUci = previous.lastMoveUci;
      _exploreCpWhite = previous.cpWhite;
      _exploreMateWhite = previous.mateWhite;
      _exploreBestReplyUci = previous.bestReplyUci;
      _exploreBestReplySan = previous.bestReplySan;
      _isExploreThinking = false;
      _isDraggingBoard = false;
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
      _exploreHistory.clear();
      _isDraggingBoard = false;
    });
  }

  Future<void> _handleExploreMovePlayed(String playedUci) async {
    if (!_isExploring || _exploreFen == null) return;
    final fromFen = _exploreFen!;
    final san = uciToSanRules(fromFen, playedUci) ?? playedUci;
    final nextFen = applyUciMoveRules(fromFen, playedUci);
    if (nextFen == null) return;

    final snapshot = _ExploreSnapshot(
      fen: fromFen,
      lastMoveUci: _exploreLastMoveUci,
      cpWhite: _exploreCpWhite,
      mateWhite: _exploreMateWhite,
      bestReplyUci: _exploreBestReplyUci,
      bestReplySan: _exploreBestReplySan,
    );

    final gen = ++_exploreEvalGeneration;
    final isBusy = ref.read(analysisControllerProvider).isBusy;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _exploreHistory.add(snapshot);
      _exploreFen = nextFen;
      _exploreLastMoveUci = playedUci;
      _exploreLineSans.add(san);
      _exploreBestReplyUci = null;
      _exploreBestReplySan = null;
      _isExploreThinking = !isBusy;
      _isDraggingBoard = false;
    });

    if (isBusy) return;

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
      _retryIsGameBlunder = false;
      _retryRefutationSan = null;
      _retryAttemptsCount = 0;
      _retryHintsUsed = 0;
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
      _retryIsGameBlunder = false;
      _retryRefutationSan = null;
      _retryAttemptsCount = 0;
      _retryHintsUsed = 0;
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
      _retryHintsUsed++;
      _retryAttemptGeneration++;
      _retryStatus = RetryFeedbackStatus.revealed;
      _retryBoardFen = solvedFen ?? move.fenBefore;
      _retryLastMoveUci = bestUci.length >= 4 ? bestUci : null;
      _retryAlternateSan = null;
      _retryIsGameBlunder = false;
      _retryRefutationSan = null;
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

    _retryAttemptsCount++;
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
        _retryIsGameBlunder = false;
        _retryRefutationSan = null;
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
      if (cls == MoveClassification.blunder ||
          cls == MoveClassification.miss ||
          cls == MoveClassification.mistake) {
        unawaited(
          ref.read(appDatabaseProvider).recordPuzzleSolve(
                moveId: move.id,
                attempts: _retryAttemptsCount,
                hintsUsed: _retryHintsUsed,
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
        _retryIsGameBlunder = false;
        _retryRefutationSan = null;
        _retryBoardFen = result.afterFen ?? move.fenBefore;
        _retryLastMoveUci = result.playedUci;
        _isDraggingBoard = false;
      });
    } else if (result.verdict == PuzzleMoveVerdict.playableButWeaker) {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _retryStatus = RetryFeedbackStatus.playable;
        _retryIsGameBlunder = result.isGameBlunder;
        _retryRefutationSan = result.refutationSan;
        _retryBoardFen = move.fenBefore;
        _retryLastMoveUci = null;
        _isDraggingBoard = false;
      });
    } else {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _retryStatus = RetryFeedbackStatus.incorrect;
        _retryIsGameBlunder = result.isGameBlunder;
        _retryRefutationSan = result.refutationSan;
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
    final isEngineBusy = ref.watch(
      analysisControllerProvider.select((s) => s.isBusy),
    );
    final voiceState = ref.watch(voiceCoachProvider);
    final voiceController = ref.read(voiceCoachProvider.notifier);
    _voiceController = voiceController;
    final TemplateRealizer? realizer = realizerAsync.valueOrNull;

    final openingLabel = (widget.game.openingName != null &&
            widget.game.openingName!.trim().isNotEmpty)
        ? (widget.game.ecoCode != null && widget.game.ecoCode!.trim().isNotEmpty
            ? '${widget.game.ecoCode} · ${widget.game.openingName}'
            : widget.game.openingName!)
        : 'Standard Chess';
    final appBarSubtitle = '$openingLabel · ${widget.game.result}';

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
        final aspectRatio = outerConstraints.maxHeight > 0
            ? outerConstraints.maxWidth / outerConstraints.maxHeight
            : 1.0;
        final isWide = outerConstraints.maxWidth >= 840 ||
            (outerConstraints.maxWidth >= 680 && aspectRatio > 1.25);

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 4,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Game Review',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  appBarSubtitle,
                  key: const Key('review_header'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: palette.textMuted,
                  ),
                ),
              ],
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
                      onJumpToPly: (ply) {
                        if (mounted) {
                          _goToPly(ply, loadedMoves.length);
                        }
                      },
                    );
                  },
                  tooltip: 'Game overview',
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: const Icon(Icons.assessment_outlined),
                ),
              IconButton(
                key: const Key('flip_board_button'),
                onPressed: _toggleFlip,
                tooltip: 'Flip board',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(Icons.swap_vert_rounded),
              ),
              const SizedBox(width: 4),
            ],
            bottom: (loadedMoves != null && loadedMoves.isNotEmpty)
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(52),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: _ReviewModeStrip(
                        isQuiz: _quizMode && !_isExploring,
                        isExploring: _isExploring,
                        onSelectReview: _selectReviewMode,
                        onSelectQuiz: _toggleQuizMode,
                        onSelectExplore: () => _toggleExploreMode(
                          loadedBaseFen,
                          loadedCurrentMove?.cpEvalAfter,
                          loadedCurrentMove?.mateEvalAfter,
                        ),
                      ),
                    ),
                  )
                : null,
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
          String? threatArrowUci;
          Set<String>? highlightSquares;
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
            // Red threat arrow for the NEXT refutation move (never blue bestMoveUci).
            threatArrowUci = (idx + 1 < _refutationSteps.length)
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
              highlightSquares = _extractMotifHighlightSquares(currentMove);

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

          final String? currentExplanation = (currentMove != null &&
                  !isQuizHidden &&
                  !_isExploring &&
                  !_isRetryingMistake)
              ? CoachCard.renderExplanation(
                  move: currentMove,
                  gameId: widget.game.id,
                  templateRealizer: realizer,
                  isUserMove: (widget.game.userColor.trim().toLowerCase() ==
                              'white' &&
                          currentMove.ply.isOdd) ||
                      (widget.game.userColor.trim().toLowerCase() == 'black' &&
                          !currentMove.ply.isOdd),
                  moverLabel: currentMove.ply.isOdd ? 'White' : 'Black',
                )
              : null;

          if (voiceState.autoSpeak &&
              voiceState.isInstalled &&
              !_isExploring &&
              !_isRetryingMistake) {
            final Move? nextMove =
                effectivePly < moves.length ? moves[effectivePly] : null;
            final bool nextIsQuizHidden = _quizMode &&
                nextMove != null &&
                CoachCard.canRetryMove(
                  move: nextMove,
                  userColor: widget.game.userColor,
                ) &&
                !_revealedOrRetriedMoveIds.contains(nextMove.id);
            final String? nextExplanation =
                (nextMove != null && !nextIsQuizHidden)
                    ? CoachCard.renderExplanation(
                        move: nextMove,
                        gameId: widget.game.id,
                        templateRealizer: realizer,
                        isUserMove: (widget.game.userColor
                                        .trim()
                                        .toLowerCase() ==
                                    'white' &&
                                nextMove.ply.isOdd) ||
                            (widget.game.userColor.trim().toLowerCase() ==
                                    'black' &&
                                !nextMove.ply.isOdd),
                        moverLabel: nextMove.ply.isOdd ? 'White' : 'Black',
                      )
                    : null;

            final bool shouldAutoSpeak =
                currentMove != null && currentExplanation != null;
            final String? autoSpeakKey = shouldAutoSpeak
                ? '${widget.game.id}:${currentMove.ply}'
                : null;
            final bool triggerSpeak =
                autoSpeakKey != null && _lastAutoSpokenMoveKey != autoSpeakKey;
            if (triggerSpeak) {
              _lastAutoSpokenMoveKey = autoSpeakKey;
            }

            final String? prefetchKey =
                (nextMove != null && nextExplanation != null)
                    ? '${widget.game.id}:${nextMove.ply}'
                    : null;
            final bool triggerPrefetch =
                prefetchKey != null && _lastPrefetchedMoveKey != prefetchKey;
            if (triggerPrefetch) {
              _lastPrefetchedMoveKey = prefetchKey;
            }

            if (triggerSpeak || triggerPrefetch) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                if (triggerSpeak) {
                  unawaited(
                    voiceController.speak(
                      currentExplanation!,
                      toggleIfSame: false,
                    ),
                  );
                }
                if (triggerPrefetch) {
                  voiceController.prefetch(nextExplanation!);
                }
              });
            }
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final evalGraph = EvalGraph(
                moves: moves,
                currentPly: effectivePly,
                isQuizMasked: isQuizHidden,
                onSelectPly: (ply) => _goToPly(ply, maxPly),
              );
              final coachCard = CoachCard(
                move: currentMove,
                gameId: widget.game.id,
                userColor: widget.game.userColor,
                templateRealizer: realizer,
                voiceStatus: voiceState.status,
                voiceDownloadProgress: voiceState.downloadProgress,
                onSpeakPressed: currentExplanation == null
                    ? null
                    : () {
                        if (voiceState.isActiveSpeech) {
                          unawaited(voiceController.stop());
                        } else {
                          unawaited(voiceController.speak(currentExplanation));
                        }
                      },
                onDownloadVoice: () =>
                    unawaited(voiceController.downloadVoice()),
                onCancelVoiceDownload: voiceController.cancelDownload,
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
                retryIsGameBlunder: _retryIsGameBlunder,
                retryRefutationSan: _retryRefutationSan,
                retryEngineBusy: isEngineBusy,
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
                isExploring: _isExploring,
                exploreLineSans: _exploreLineSans,
                exploreBestReplySan: _exploreBestReplySan,
                isExploreThinking: _isExploreThinking,
                isExploreEngineBusy: isEngineBusy,
                onExploreUndo: _exploreUndo,
                onExploreReset: () => _resetExplore(
                  baseGameFen,
                  currentMove?.cpEvalAfter,
                  currentMove?.mateEvalAfter,
                ),
                onExitExplore: () => _toggleExploreMode(
                  baseGameFen,
                  currentMove?.cpEvalAfter,
                  currentMove?.mateEvalAfter,
                ),
              );
              final moveStrip = _MoveListStrip(
                moves: moves,
                currentPly: effectivePly,
                hideBadges: isQuizHidden,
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
                accuracy: isQuizHidden
                    ? null
                    : (topIsWhite
                        ? widget.game.whiteAccuracy
                        : widget.game.blackAccuracy),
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
                accuracy: isQuizHidden
                    ? null
                    : (bottomIsWhite
                        ? widget.game.whiteAccuracy
                        : widget.game.blackAccuracy),
                capturedSymbols: bottomIsWhite
                    ? material.capturedByWhite
                    : material.capturedByBlack,
                materialAdvantage: bottomIsWhite
                    ? material.whiteAdvantage
                    : material.blackAdvantage,
              );

              Widget buildEvalColumn(double boardSize) {
                if (isQuizHidden) {
                  return _QuizMaskedEvalBar(height: boardSize);
                }
                return SizedBox(
                  height: boardSize,
                  child: EvalBar(
                    cpWhite: evalCp,
                    mateWhite: evalMate,
                    isWhiteToMove: evalIsWhiteToMove,
                    whiteAtBottom: _whiteAtBottom,
                  ),
                );
              }

              if (isWide) {
                final availHeight = constraints.maxHeight - 84;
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
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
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
                                      buildEvalColumn(boardSize),
                                      const SizedBox(width: 10),
                                      _wrapBoardWithScrollLock(
                                        interactive: boardInteractive,
                                        child: ReviewBoard(
                                          size: boardSize,
                                          fen: displayFen,
                                          whiteAtBottom: _whiteAtBottom,
                                          lastMoveUci: lastMoveUci,
                                          bestMoveUci: bestMoveArrowUci,
                                          threatArrowUci: threatArrowUci,
                                          highlightSquares: highlightSquares,
                                          highlightSquaresColor:
                                              _motifHighlightColor(currentMove),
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
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        evalGraph,
                                        const SizedBox(height: 12),
                                        coachCard,
                                        const SizedBox(height: 12),
                                        moveStrip,
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                navBar,
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              // Mobile / narrow stacked layout
              const horizontalPadding = 12.0;
              final maxBoardByWidth = constraints.maxWidth -
                  horizontalPadding * 2 -
                  28 -
                  8;
              final maxBoardByHeight =
                  math.max(180.0, constraints.maxHeight - 110.0);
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
                                buildEvalColumn(boardSize),
                                const SizedBox(width: 8),
                                _wrapBoardWithScrollLock(
                                  interactive: boardInteractive,
                                  child: ReviewBoard(
                                    size: boardSize,
                                    fen: displayFen,
                                    whiteAtBottom: _whiteAtBottom,
                                    lastMoveUci: lastMoveUci,
                                    bestMoveUci: bestMoveArrowUci,
                                    threatArrowUci: threatArrowUci,
                                    highlightSquares: highlightSquares,
                                    highlightSquaresColor:
                                        _motifHighlightColor(currentMove),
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

class _ReviewModeStrip extends StatelessWidget {
  const _ReviewModeStrip({
    required this.isQuiz,
    required this.isExploring,
    required this.onSelectReview,
    required this.onSelectQuiz,
    required this.onSelectExplore,
  });

  final bool isQuiz;
  final bool isExploring;
  final VoidCallback onSelectReview;
  final VoidCallback onSelectQuiz;
  final VoidCallback onSelectExplore;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isReview = !isQuiz && !isExploring;

    return Container(
      key: const Key('review_mode_strip'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModeSegmentButton(
              key: const Key('review_mode_review'),
              label: 'Review',
              icon: Icons.analytics_outlined,
              active: isReview,
              activeColor: palette.emerald,
              activeTextColor: palette.emeraldLight,
              tooltip: 'Standard Game Review mode',
              onTap: onSelectReview,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _ModeSegmentButton(
              key: const Key('review_quiz_toggle'),
              label: 'Quiz',
              icon: Icons.quiz_outlined,
              active: isQuiz,
              activeColor: palette.amber,
              activeTextColor: palette.amberLight,
              tooltip: isQuiz
                  ? 'Disable Quiz mode'
                  : 'Quiz mode: hide answers on your mistakes',
              onTap: onSelectQuiz,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _ModeSegmentButton(
              key: const Key('review_explore_toggle'),
              label: 'Explore',
              icon: Icons.explore_outlined,
              active: isExploring,
              activeColor: palette.sky,
              activeTextColor: palette.sky,
              tooltip: isExploring
                  ? 'Exit Explore mode'
                  : 'Explore what-if moves with Stockfish',
              onTap: onSelectExplore,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeSegmentButton extends StatelessWidget {
  const _ModeSegmentButton({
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
      child: Semantics(
        button: true,
        selected: active,
        label: '$label mode',
        child: Material(
          color: active
              ? activeColor.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: active
                        ? activeColor.withValues(alpha: 0.65)
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: active ? activeTextColor : palette.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w600,
                          color: active ? activeTextColor : palette.textSubtle,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuizMaskedEvalBar extends StatelessWidget {
  const _QuizMaskedEvalBar({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Semantics(
      label: 'Evaluation hidden in Quiz mode',
      child: Container(
        key: const Key('eval_bar_quiz_masked'),
        width: 28,
        height: height,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: palette.border),
        ),
        alignment: Alignment.center,
        child: Text(
          '?',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: palette.textMuted,
          ),
        ),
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
      const {
        'q': '♛\uFE0E',
        'r': '♜\uFE0E',
        'b': '♝\uFE0E',
        'n': '♞\uFE0E',
        'p': '♟\uFE0E',
      },
    );
    final capturedByBlack = buildCaptured(
      const {'Q': 1, 'R': 2, 'B': 2, 'N': 2, 'P': 8},
      const {
        'Q': '♕\uFE0E',
        'R': '♖\uFE0E',
        'B': '♗\uFE0E',
        'N': '♘\uFE0E',
        'P': '♙\uFE0E',
      },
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
        Expanded(
          child: Row(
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
                flex: 3,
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
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (capturedSymbols.isNotEmpty || materialAdvantage > 0) ...[
                const SizedBox(width: 6),
                Flexible(
                  flex: 2,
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
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (accuracy != null) ...[
          const SizedBox(width: 8),
          Text(
            '${accuracy!.toStringAsFixed(1)}%',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: palette.emeraldLight,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

class _MoveListStrip extends StatefulWidget {
  const _MoveListStrip({
    required this.moves,
    required this.currentPly,
    required this.onSelectPly,
    this.hideBadges = false,
  });

  final List<Move> moves;
  final int currentPly;
  final ValueChanged<int> onSelectPly;
  final bool hideBadges;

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
                  if (!widget.hideBadges &&
                      cls != MoveClassification.good &&
                      cls != MoveClassification.book) ...[
                    const SizedBox(width: 4),
                    Text(
                      style.symbol,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: style.textColor,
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
      constraints: const BoxConstraints(minHeight: 52, maxHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Tooltip(
            message: 'Previous key moment',
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: const Key('nav_prev_mistake_button'),
                borderRadius: BorderRadius.circular(10),
                onTap: hasPrevMistake ? onPrevMistake : null,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.chevron_left_rounded,
                        size: 16,
                        color: hasPrevMistake
                            ? palette.amberLight
                            : palette.disabled,
                      ),
                      Icon(
                        Icons.bolt_rounded,
                        size: 18,
                        color: hasPrevMistake
                            ? palette.amberLight
                            : palette.disabled,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          Tooltip(
            message: 'Previous move (hold for start)',
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: const Key('nav_prev_button'),
                borderRadius: BorderRadius.circular(10),
                onTap: canBack ? onPrev : null,
                onLongPress: canBack ? onFirst : null,
                child: SizedBox(
                  width: 48,
                  height: 44,
                  child: Center(
                    child: Icon(
                      Icons.chevron_left_rounded,
                      size: 26,
                      color: canBack ? palette.textPrimary : palette.disabled,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              moveLabel,
              key: const Key('nav_ply_counter'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: palette.textSubtle,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Tooltip(
            message: 'Next move (hold for end)',
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: const Key('nav_next_button'),
                borderRadius: BorderRadius.circular(10),
                onTap: canForward ? onNext : null,
                onLongPress: canForward ? onLast : null,
                child: SizedBox(
                  width: 48,
                  height: 44,
                  child: Center(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 26,
                      color:
                          canForward ? palette.textPrimary : palette.disabled,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          Tooltip(
            message: 'Next key moment',
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: const Key('nav_next_mistake_button'),
                borderRadius: BorderRadius.circular(10),
                onTap: hasNextMistake ? onNextMistake : null,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.bolt_rounded,
                        size: 18,
                        color: hasNextMistake
                            ? palette.amberLight
                            : palette.disabled,
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: hasNextMistake
                            ? palette.amberLight
                            : palette.disabled,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
