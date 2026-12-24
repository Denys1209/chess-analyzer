import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/template_realizer.dart';
import '../../domain/engine/chess_rules.dart';
import '../../domain/models/move_classification.dart';
import '../providers/app_providers.dart';
import '../widgets/classification_style.dart';
import '../widgets/coach_card.dart';
import '../widgets/eval_bar.dart';
import '../widgets/eval_graph.dart';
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
  });

  final Game game;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  late bool _whiteAtBottom;
  int _currentPly = 0;

  // Show Best Line PV state
  bool _isShowingBestLine = false;
  List<_PvStep> _pvSteps = const <_PvStep>[];
  int _pvStepIndex = 0;

  // Retry Mistake state
  bool _isRetryingMistake = false;
  RetryFeedbackStatus _retryStatus = RetryFeedbackStatus.waiting;
  String? _retryBoardFen;
  String? _retryLastMoveUci;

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
  }

  void _goToPly(int ply, int maxPly) {
    final target = ply.clamp(0, maxPly);
    if (target == _currentPly && !_isShowingBestLine && !_isRetryingMistake) {
      return;
    }
    setState(() {
      _currentPly = target;
      _clearSpecialModes();
    });
  }

  void _toggleFlip() {
    setState(() {
      _whiteAtBottom = !_whiteAtBottom;
    });
  }

  void _toggleBestLine(Move move) {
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
    setState(() {
      _pvStepIndex = next;
    });
  }

  void _startRetryMistake(Move move) {
    setState(() {
      _clearSpecialModes();
      _isRetryingMistake = true;
      _retryStatus = RetryFeedbackStatus.waiting;
      _retryBoardFen = move.fenBefore;
      _retryLastMoveUci = null;
    });
  }

  void _exitRetryMistake() {
    setState(() {
      _isRetryingMistake = false;
      _retryStatus = RetryFeedbackStatus.waiting;
      _retryBoardFen = null;
      _retryLastMoveUci = null;
    });
  }

  void _showRetrySolution(Move move) {
    final bestUci = move.bestMoveUci?.trim() ?? '';
    final solvedFen = bestUci.length >= 4
        ? applyUciMoveRules(move.fenBefore, bestUci)
        : null;
    setState(() {
      _retryStatus = RetryFeedbackStatus.revealed;
      _retryBoardFen = solvedFen ?? move.fenBefore;
      _retryLastMoveUci = bestUci.length >= 4 ? bestUci : null;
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
    final isMatch = expected.isNotEmpty &&
        (actual == expected ||
            (actual.length == 4 &&
                expected.length == 5 &&
                expected.startsWith(actual)) ||
            (expected.length == 4 &&
                actual.length == 5 &&
                actual.startsWith(expected)));

    if (isMatch) {
      final afterFen = applyUciMoveRules(move.fenBefore, expected) ??
          applyUciMoveRules(move.fenBefore, actual) ??
          move.fenBefore;
      setState(() {
        _retryStatus = RetryFeedbackStatus.correct;
        _retryBoardFen = afterFen;
        _retryLastMoveUci = actual;
      });
    } else {
      setState(() {
        _retryStatus = RetryFeedbackStatus.incorrect;
        _retryBoardFen = move.fenBefore;
        _retryLastMoveUci = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final movesAsync = ref.watch(gameMovesProvider(widget.game.id));
    final realizerAsync = ref.watch(templateRealizerProvider);
    final TemplateRealizer? realizer = realizerAsync.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Game Review',
          style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.3),
        ),
        actions: [
          IconButton(
            key: const Key('flip_board_button'),
            onPressed: _toggleFlip,
            tooltip: 'Flip board',
            icon: const Icon(Icons.swap_vert_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: movesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Failed to load analyzed moves: $err',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFFDA4AF)),
            ),
          ),
        ),
        data: (moves) {
          if (moves.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No analyzed moves found for this game.',
                  style: TextStyle(color: Color(0xFF94A3B8)),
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
              validMoves = legalMovesBySquareRules(displayFen);
            }
          } else if (_isShowingBestLine && _pvSteps.isNotEmpty) {
            final idx = _pvStepIndex.clamp(0, _pvSteps.length - 1);
            final step = _pvSteps[idx];
            displayFen = step.fen;
            lastMoveUci = step.uciMove;
            if (idx + 1 < _pvSteps.length) {
              bestMoveArrowUci = _pvSteps[idx + 1].uciMove;
            } else {
              bestMoveArrowUci = step.uciMove;
            }
          } else if (currentMove != null) {
            displayFen = currentMove.fenAfter;
            lastMoveUci = currentMove.uciMove;
            bestMoveArrowUci = currentMove.bestMoveUci;
            final cls =
                MoveClassification.fromDbValue(currentMove.classification);
            final style = ClassificationStyle.of(cls);
            annotationSymbol = style.symbol;
            annotationColor = style.color;
            if (currentMove.uciMove.length >= 4) {
              annotationSquare = currentMove.uciMove.substring(2, 4);
            }
          } else {
            displayFen =
                moves.isNotEmpty ? moves.first.fenBefore : _kInitialFen;
          }

          final int? evalCp = currentMove?.cpEvalAfter;
          final int? evalMate = currentMove?.mateEvalAfter;

          final pvTotalSteps =
              _pvSteps.isNotEmpty ? _pvSteps.length - 1 : 0;
          final String? pvCurrentSan =
              (_isShowingBestLine &&
                      _pvStepIndex >= 0 &&
                      _pvStepIndex < _pvSteps.length)
                  ? _pvSteps[_pvStepIndex].sanMove
                  : null;

          return LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 840;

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
                final availHeight = constraints.maxHeight - 108;
                final maxBoardWidth = constraints.maxWidth * 0.50 - 52;
                final boardSize = math
                    .min(maxBoardWidth, availHeight)
                    .clamp(280.0, 560.0)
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      height: boardSize,
                                      child: EvalBar(
                                        cpWhite: evalCp,
                                        mateWhite: evalMate,
                                        whiteAtBottom: _whiteAtBottom,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    ReviewBoard(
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
                padding: const EdgeInsets.fromLTRB(
                  horizontalPadding,
                  6,
                  horizontalPadding,
                  20,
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
                            whiteAtBottom: _whiteAtBottom,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ReviewBoard(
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
                    navBar,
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
  }
}

class _GameReviewHeader extends StatelessWidget {
  const _GameReviewHeader({required this.game});

  final Game game;

  @override
  Widget build(BuildContext context) {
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
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF334155)),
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
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFF8FAFC),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFF334155)),
                ),
                child: Text(
                  game.result,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFCBD5E1),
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
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF94A3B8),
                ),
              ),
              Text(
                'White Acc $whiteAcc · Black Acc $blackAcc',
                key: const Key('review_accuracy_summary'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF34D399),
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
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: isWhite ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: const Color(0xFF64748B)),
          ),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFFF8FAFC),
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          '($rating)',
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF94A3B8),
          ),
        ),
        const Spacer(),
        if (accuracy != null)
          Text(
            '${accuracy!.toStringAsFixed(1)}%',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF34D399),
            ),
          ),
      ],
    );
  }
}

class _MoveListStrip extends StatelessWidget {
  const _MoveListStrip({
    required this.moves,
    required this.currentPly,
    required this.onSelectPly,
  });

  final List<Move> moves;
  final int currentPly;
  final ValueChanged<int> onSelectPly;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const Key('move_list_strip'),
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: moves.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final move = moves[index];
          final isActive = move.ply == currentPly;
          final moveNum = (move.ply + 1) ~/ 2;
          final prefix = move.ply.isOdd ? '$moveNum. ' : '';
          final cls = MoveClassification.fromDbValue(move.classification);
          final style = ClassificationStyle.of(cls);

          return InkWell(
            key: Key('move_chip_${move.ply}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => onSelectPly(move.ply),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isActive
                    ? const Color(0xFF10B981).withOpacity(0.22)
                    : const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isActive
                      ? const Color(0xFF10B981)
                      : const Color(0xFF334155),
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
                          ? const Color(0xFFF8FAFC)
                          : const Color(0xFFCBD5E1),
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
    final canBack = currentPly > 0;
    final canForward = currentPly < maxPly;

    return Container(
      key: const Key('review_nav_controls'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            key: const Key('nav_first_button'),
            onPressed: canBack ? onFirst : null,
            tooltip: 'First move',
            icon: const Icon(Icons.first_page_rounded),
            color: const Color(0xFFF8FAFC),
            disabledColor: const Color(0xFF475569),
          ),
          IconButton(
            key: const Key('nav_prev_button'),
            onPressed: canBack ? onPrev : null,
            tooltip: 'Previous move',
            icon: const Icon(Icons.chevron_left_rounded),
            color: const Color(0xFFF8FAFC),
            disabledColor: const Color(0xFF475569),
          ),
          Text(
            'Ply $currentPly / $maxPly',
            key: const Key('nav_ply_counter'),
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFFCBD5E1),
            ),
          ),
          IconButton(
            key: const Key('nav_next_button'),
            onPressed: canForward ? onNext : null,
            tooltip: 'Next move',
            icon: const Icon(Icons.chevron_right_rounded),
            color: const Color(0xFFF8FAFC),
            disabledColor: const Color(0xFF475569),
          ),
          IconButton(
            key: const Key('nav_last_button'),
            onPressed: canForward ? onLast : null,
            tooltip: 'Last move',
            icon: const Icon(Icons.last_page_rounded),
            color: const Color(0xFFF8FAFC),
            disabledColor: const Color(0xFF475569),
          ),
        ],
      ),
    );
  }
}
