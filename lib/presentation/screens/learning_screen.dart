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
import '../../domain/models/puzzle_filter.dart';
import '../providers/app_providers.dart';
import '../providers/voice_coach_provider.dart';
import '../theme/app_palette.dart';
import '../widgets/account_sheet.dart';
import '../widgets/classification_style.dart';
import '../widgets/coach_card.dart';
import '../widgets/openings_hub_view.dart';
import '../widgets/puzzle_filter_sheet.dart';
import '../widgets/review_board.dart';
import 'review_screen.dart';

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
  openings,
  solved,
}

enum _ReplayPhase {
  none,
  blunder,
  punishment,
}

enum _PvLineMode {
  none,
  bestLine,
  refutation,
}

class _PuzzlePvStep {
  const _PuzzlePvStep({
    required this.fen,
    this.uciMove,
    this.sanMove,
  });

  final String fen;
  final String? uciMove;
  final String? sanMove;
}

String? _conceptualHintForPuzzle(MistakePuzzle puzzle) {
  final rawJson = puzzle.move.motifFactsJson;
  if (rawJson == null || rawJson.trim().isEmpty) return null;
  try {
    final fact = MotifFact.fromJsonString(rawJson);
    return switch (fact.motif) {
      MotifType.allowsMate => 'Prevent an immediate checkmate threat.',
      MotifType.missedMate => 'Look for a forcing checkmate.',
      MotifType.backRankMate => 'Watch the back rank for a checkmate threat.',
      MotifType.hangsPiece => 'Protect your undefended piece.',
      MotifType.missedFreePiece => 'Look for an undefended piece you can win.',
      MotifType.allowsFork => 'Watch out for a fork.',
      MotifType.missedFork ||
      MotifType.findsFork =>
        'Look for a double attack (fork).',
      MotifType.allowsPin => 'Avoid stepping into a pin.',
      MotifType.createsPin || MotifType.missedPin => 'Look for a strong pin.',
      MotifType.allowsSkewer => 'Watch out for a skewer along a file, rank, or diagonal.',
      MotifType.findsSkewer ||
      MotifType.missedSkewer =>
        'Look for a skewer winning material behind a key piece.',
      MotifType.allowsDiscoveredAttack => 'Watch out for a discovered attack.',
      MotifType.missedDiscoveredAttack ||
      MotifType.findsDiscoveredAttack ||
      MotifType.discoveredAttack =>
        'Look for a discovered attack.',
      MotifType.trappedPiece => 'Keep your piece from getting trapped.',
      MotifType.materialSwing =>
        'Find the tactical sequence that wins or saves material.',
      MotifType.book || MotifType.positionalFallback => null,
    };
  } catch (_) {
    return null;
  }
}

List<String> _parsePvTokens(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return const <String>[];
  return trimmed
      .split(RegExp(r'\s+'))
      .where((token) => token.length >= 4)
      .toList();
}

final RegExp _kSquarePattern = RegExp(r'^[a-h][1-8]$');

Set<String>? _motifHighlightSquares(MistakePuzzle puzzle) {
  final rawJson = puzzle.move.motifFactsJson;
  if (rawJson == null || rawJson.trim().isEmpty) return null;
  try {
    final fact = MotifFact.fromJsonString(rawJson);
    final squares = <String>{};
    for (final candidate in [
      fact.square,
      fact.targetSquare,
      fact.secondaryTargetSquare,
    ]) {
      final normalized = candidate?.trim().toLowerCase();
      if (normalized != null && _kSquarePattern.hasMatch(normalized)) {
        squares.add(normalized);
      }
    }
    return squares.isEmpty ? null : squares;
  } catch (_) {
    return null;
  }
}

bool _isDueReviewPuzzle(MistakePuzzle puzzle) {
  final nextReview = puzzle.nextReviewAt;
  if (puzzle.streak <= 0 || nextReview == null) return false;
  final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return nextReview <= nowSec;
}

String _formatSolvedSpacedRepStatus(MistakePuzzle puzzle) {
  final nextReview = puzzle.nextReviewAt;
  final streakPrefix = puzzle.streak > 0 ? 'Streak ${puzzle.streak}' : null;
  if (nextReview == null) {
    return streakPrefix ?? 'Mastered';
  }
  final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final diffSec = nextReview - nowSec;
  final String schedule;
  if (diffSec <= 0) {
    schedule = 'Due now';
  } else {
    final days = math.max(1, (diffSec / 86400).ceil());
    schedule = 'Next review in ${days}d';
  }
  return streakPrefix != null ? '$streakPrefix · $schedule' : schedule;
}

/// Dedicated Learning screen hosting the Personal Mistake Puzzle Trainer with
/// persistent SQLite-backed **To Solve** and **Solved** queues, animated game
/// mistake replays, 2-step hints, refutation feedback, and post-solve PV lines.
class LearningScreen extends ConsumerStatefulWidget {
  const LearningScreen({
    super.key,
    this.isActiveTab = true,
  });

  /// Whether this screen is currently the active tab (e.g. inside an
  /// [IndexedStack]). Auto-replaying mistake animations only fire when `true`.
  final bool isActiveTab;

  @override
  ConsumerState<LearningScreen> createState() => _LearningScreenState();
}

class _LearningScreenState extends ConsumerState<LearningScreen> {
  static const PuzzleMoveEvaluator _evaluator = PuzzleMoveEvaluator();
  static const Duration _mistakePreviewDuration = Duration(milliseconds: 850);
  static const Duration _punishmentPreviewDuration =
      Duration(milliseconds: 750);
  static const int _dailyGoal = 5;

  _LearningTab _activeTab = _LearningTab.unsolved;
  int _sessionSolvedCount = 0;
  bool _sessionCompleted = false;
  int _currentPuzzleIndex = 0;
  int? _pinnedPuzzleMoveId;
  int? _activePuzzleMoveId;
  int? _autoReplayedMoveId;
  MistakePuzzle? _justSolvedPuzzle;
  _PuzzleStatus _puzzleStatus = _PuzzleStatus.waiting;
  String? _acceptedAlternateSan;
  bool _lastAttemptWasGameBlunder = false;
  bool _lastAttemptEngineBusy = false;
  String? _lastRefutationSan;
  String? _lastRefutationUci;
  int _hintStep = 0;
  int _attemptCount = 0;
  int _hintsUsedCount = 0;
  _ReplayPhase _replayPhase = _ReplayPhase.none;
  String? _replayPunishmentSan;
  String? _puzzleBoardFen;
  String? _puzzleLastMoveUci;
  _PvLineMode _pvMode = _PvLineMode.none;
  List<_PuzzlePvStep> _pvSteps = const <_PuzzlePvStep>[];
  int _pvStepIndex = 0;
  bool _isDraggingBoard = false;
  Timer? _replayTimer;
  Timer? _replayDelayTimer;
  Timer? _replayPunishmentTimer;
  int _evalAttemptGeneration = 0;
  VoiceCoachController? _voiceController;
  String? _lastAutoSpokenKey;

  String? _cachedLegalMovesFen;
  Map<String, Set<String>> _cachedLegalMoves = const <String, Set<String>>{};

  String _userKey(String username) => username.trim().toLowerCase();

  Map<String, Set<String>> _legalMovesFor(String fen) {
    if (_cachedLegalMovesFen != fen) {
      _cachedLegalMovesFen = fen;
      _cachedLegalMoves = legalMovesBySquareRules(fen);
    }
    return _cachedLegalMoves;
  }

  @override
  void initState() {
    super.initState();
    _voiceController = ref.read(voiceCoachProvider.notifier);
  }

  @override
  void didUpdateWidget(covariant LearningScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActiveTab && !widget.isActiveTab) {
      _cancelReplayTimers();
      unawaited(_voiceController?.stop());
      _lastAutoSpokenKey = null;
      if (_replayPhase != _ReplayPhase.none) {
        _replayPhase = _ReplayPhase.none;
        _replayPunishmentSan = null;
      }
    }
  }

  @override
  void dispose() {
    _cancelReplayTimers();
    unawaited(_voiceController?.stop());
    super.dispose();
  }

  void _cancelReplayTimers() {
    _replayDelayTimer?.cancel();
    _replayDelayTimer = null;
    _replayTimer?.cancel();
    _replayTimer = null;
    _replayPunishmentTimer?.cancel();
    _replayPunishmentTimer = null;
  }

  void _clearPvState() {
    _pvMode = _PvLineMode.none;
    _pvSteps = const <_PuzzlePvStep>[];
    _pvStepIndex = 0;
  }

  void _resetPuzzleState() {
    _cancelReplayTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    _evalAttemptGeneration++;
    _sessionSolvedCount = 0;
    _sessionCompleted = false;
    _currentPuzzleIndex = 0;
    _pinnedPuzzleMoveId = null;
    _activePuzzleMoveId = null;
    _autoReplayedMoveId = null;
    _justSolvedPuzzle = null;
    _puzzleStatus = _PuzzleStatus.waiting;
    _acceptedAlternateSan = null;
    _lastAttemptWasGameBlunder = false;
    _lastAttemptEngineBusy = false;
    _lastRefutationSan = null;
    _lastRefutationUci = null;
    _hintStep = 0;
    _attemptCount = 0;
    _hintsUsedCount = 0;
    _replayPhase = _ReplayPhase.none;
    _replayPunishmentSan = null;
    _puzzleBoardFen = null;
    _puzzleLastMoveUci = null;
    _clearPvState();
    _isDraggingBoard = false;
  }

  void _resetForExternalDrillChange() {
    _cancelReplayTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    _evalAttemptGeneration++;
    setState(() {
      _activeTab = _LearningTab.unsolved;
      _sessionSolvedCount = 0;
      _sessionCompleted = false;
      _currentPuzzleIndex = 0;
      _pinnedPuzzleMoveId = null;
      _justSolvedPuzzle = null;
      _activePuzzleMoveId = null;
      _autoReplayedMoveId = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _acceptedAlternateSan = null;
      _lastAttemptWasGameBlunder = false;
      _lastAttemptEngineBusy = false;
      _lastRefutationSan = null;
      _lastRefutationUci = null;
      _hintStep = 0;
      _attemptCount = 0;
      _hintsUsedCount = 0;
      _replayPhase = _ReplayPhase.none;
      _replayPunishmentSan = null;
      _puzzleBoardFen = null;
      _puzzleLastMoveUci = null;
      _clearPvState();
      _isDraggingBoard = false;
    });
  }

  List<MistakePuzzle> _applyDrillFilters(
    List<MistakePuzzle> puzzles, {
    String? motifFilter,
    String? ecoFilter,
  }) {
    var filtered = puzzles;
    final normalizedMotif = motifFilter?.trim().toLowerCase();
    if (normalizedMotif != null && normalizedMotif.isNotEmpty) {
      filtered = filtered.where((p) {
        final raw = p.move.motifFactsJson;
        if (raw == null || raw.trim().isEmpty) return false;
        final keys = AppDatabase.extractMotifKeys(raw);
        if (normalizedMotif == 'material_swing') {
          return keys.contains('material_loss') ||
              keys.contains('missed_tactics') ||
              keys.contains('material_swing');
        }
        return keys.contains(normalizedMotif);
      }).toList();
    }

    final normalizedEco = ecoFilter?.trim().toUpperCase();
    if (normalizedEco != null && normalizedEco.isNotEmpty) {
      filtered = filtered.where((p) {
        final puzzleEco = (p.ecoCode != null && p.ecoCode!.trim().isNotEmpty)
            ? p.ecoCode!.trim().toUpperCase()
            : 'UNKNOWN';
        return puzzleEco == normalizedEco;
      }).toList();
    }

    return filtered;
  }

  void _resetForFilterCriteriaChange() {
    _cancelReplayTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    _evalAttemptGeneration++;
    setState(() {
      _sessionSolvedCount = 0;
      _sessionCompleted = false;
      _currentPuzzleIndex = 0;
      _pinnedPuzzleMoveId = null;
      _justSolvedPuzzle = null;
      _activePuzzleMoveId = null;
      _autoReplayedMoveId = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _acceptedAlternateSan = null;
      _lastAttemptWasGameBlunder = false;
      _lastAttemptEngineBusy = false;
      _lastRefutationSan = null;
      _lastRefutationUci = null;
      _hintStep = 0;
      _attemptCount = 0;
      _hintsUsedCount = 0;
      _replayPhase = _ReplayPhase.none;
      _replayPunishmentSan = null;
      _puzzleBoardFen = null;
      _puzzleLastMoveUci = null;
      _clearPvState();
      _isDraggingBoard = false;
    });
  }

  void _selectSeverity(PuzzleSeverityFilter severity) {
    final current = ref.read(puzzleFilterProvider);
    if (severity == current.severity) return;
    unawaited(HapticFeedback.selectionClick());
    ref.read(puzzleFilterProvider.notifier).state =
        current.copyWith(severity: severity);
  }

  Future<void> _openFilterSheet(List<MistakePuzzle> unsolvedPuzzles) async {
    unawaited(HapticFeedback.selectionClick());
    final current = ref.read(puzzleFilterProvider);
    final updated = await showPuzzleFilterSheet(
      context,
      puzzles: unsolvedPuzzles,
      initialCriteria: current,
    );
    if (!mounted || updated == null) return;
    if (!updated.hasCustomFilters) {
      ref.read(learningMotifFilterProvider.notifier).state = null;
      ref.read(learningEcoFilterProvider.notifier).state = null;
    }
    ref.read(puzzleFilterProvider.notifier).state = updated;
  }

  void _updateFilterCriteria(PuzzleFilterCriteria next) {
    unawaited(HapticFeedback.selectionClick());
    ref.read(puzzleFilterProvider.notifier).state = next;
  }

  void _restartSession() {
    _cancelReplayTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    _evalAttemptGeneration++;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _sessionSolvedCount = 0;
      _sessionCompleted = false;
      _currentPuzzleIndex = 0;
      _pinnedPuzzleMoveId = null;
      _justSolvedPuzzle = null;
      _activePuzzleMoveId = null;
      _autoReplayedMoveId = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _acceptedAlternateSan = null;
      _lastAttemptWasGameBlunder = false;
      _lastAttemptEngineBusy = false;
      _lastRefutationSan = null;
      _lastRefutationUci = null;
      _hintStep = 0;
      _attemptCount = 0;
      _hintsUsedCount = 0;
      _replayPhase = _ReplayPhase.none;
      _replayPunishmentSan = null;
      _puzzleBoardFen = null;
      _puzzleLastMoveUci = null;
      _clearPvState();
      _isDraggingBoard = false;
    });
  }

  void _clearDrillFilters() {
    unawaited(HapticFeedback.selectionClick());
    ref.read(learningMotifFilterProvider.notifier).state = null;
    ref.read(learningEcoFilterProvider.notifier).state = null;
    _resetForExternalDrillChange();
  }

  void _clearAllFilters() {
    unawaited(HapticFeedback.selectionClick());
    ref.read(learningMotifFilterProvider.notifier).state = null;
    ref.read(learningEcoFilterProvider.notifier).state = null;
    ref.read(puzzleFilterProvider.notifier).state =
        const PuzzleFilterCriteria();
    _resetForExternalDrillChange();
  }

  /// Briefly animates the move the user actually played in the game
  /// (`fenBefore` -> `fenAfter` with mistake badge -> optional opponent
  /// punishment move -> `fenBefore`) so they immediately see what went wrong.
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

    final refTokens = _parsePvTokens(puzzle.move.refutationPvUci);
    final refUci = refTokens.isNotEmpty ? refTokens.first.toLowerCase() : null;
    final refAfterFen =
        refUci != null ? applyUciMoveRules(puzzle.move.fenAfter, refUci) : null;
    final refSan =
        refUci != null ? uciToSanRules(puzzle.move.fenAfter, refUci) : null;

    void rewindToStart() {
      if (!mounted || _activePuzzleMoveId != puzzle.move.id) return;
      setState(() {
        _replayPhase = _ReplayPhase.none;
        _replayPunishmentSan = null;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
      });
    }

    void showMistakeFrame() {
      if (!mounted) return;
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _replayPhase = _ReplayPhase.blunder;
        _replayPunishmentSan = null;
        _hintStep = 0;
        _lastAttemptWasGameBlunder = false;
        _lastAttemptEngineBusy = false;
        _lastRefutationSan = null;
        _lastRefutationUci = null;
        _puzzleStatus = _PuzzleStatus.waiting;
        _puzzleBoardFen = puzzle.move.fenAfter;
        _puzzleLastMoveUci = moveUci;
        _clearPvState();
      });
      _replayTimer = Timer(_mistakePreviewDuration, () {
        if (!mounted || _activePuzzleMoveId != puzzle.move.id) return;
        if (refUci != null && refAfterFen != null) {
          setState(() {
            _replayPhase = _ReplayPhase.punishment;
            _replayPunishmentSan = refSan ?? refUci;
            _puzzleBoardFen = refAfterFen;
            _puzzleLastMoveUci = refUci;
          });
          _replayPunishmentTimer =
              Timer(_punishmentPreviewDuration, rewindToStart);
        } else {
          rewindToStart();
        }
      });
    }

    if (immediate) {
      // Brief pause at fenBefore so chessground visibly slides the piece to fenAfter.
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _replayPhase = _ReplayPhase.blunder;
        _replayPunishmentSan = null;
        _hintStep = 0;
        _lastAttemptWasGameBlunder = false;
        _lastAttemptEngineBusy = false;
        _lastRefutationSan = null;
        _lastRefutationUci = null;
        _puzzleStatus = _PuzzleStatus.waiting;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
        _clearPvState();
      });
      _replayDelayTimer =
          Timer(const Duration(milliseconds: 120), showMistakeFrame);
    } else {
      _replayDelayTimer =
          Timer(const Duration(milliseconds: 180), showMistakeFrame);
    }
  }

  Future<void> _handlePuzzleMovePlayed(
    String activeUsername,
    MistakePuzzle puzzle,
    String playedUci,
  ) async {
    if (_replayPhase != _ReplayPhase.none) return;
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
    final attemptsForSolve = (isSame ? _attemptCount : 0) + 1;
    final hintsForSolve = isSame ? _hintsUsedCount : 0;

    final actual = playedUci.trim().toLowerCase();
    final expected = (puzzle.move.bestMoveUci ?? '').trim().toLowerCase();
    final gameBlunder = puzzle.move.uciMove.trim().toLowerCase();
    final engineBusy = ref.read(analysisControllerProvider).isBusy;
    final wantsAsyncEngineCheck = actual.isNotEmpty &&
        actual != expected &&
        actual != gameBlunder &&
        (puzzle.move.cpEvalBefore != null ||
            puzzle.move.mateEvalBefore != null);
    final needsAsyncEngineCheck = wantsAsyncEngineCheck && !engineBusy;

    if (needsAsyncEngineCheck && mounted) {
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _attemptCount = attemptsForSolve;
        _hintsUsedCount = hintsForSolve;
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
        ref.read(appDatabaseProvider).recordPuzzleSolve(
              moveId: puzzle.move.id,
              attempts: attemptsForSolve,
              hintsUsed: hintsForSolve,
              username: activeUsername,
            ),
      );
      final hasSessionGoal =
          ref.read(puzzleFilterProvider).sessionLimit != null;
      setState(() {
        if (hasSessionGoal) {
          _sessionSolvedCount++;
        }
        _activePuzzleMoveId = puzzle.move.id;
        _pinnedPuzzleMoveId = null;
        _justSolvedPuzzle = puzzle;
        _puzzleStatus = result.verdict == PuzzleMoveVerdict.alternateExcellent
            ? _PuzzleStatus.correctAlternate
            : _PuzzleStatus.correct;
        _acceptedAlternateSan = result.playedSan;
        _lastAttemptWasGameBlunder = false;
        _lastAttemptEngineBusy = false;
        _lastRefutationSan = null;
        _lastRefutationUci = null;
        _hintStep = 0;
        _attemptCount = 0;
        _hintsUsedCount = 0;
        _replayPhase = _ReplayPhase.none;
        _replayPunishmentSan = null;
        _puzzleBoardFen = result.afterFen ?? puzzle.move.fenBefore;
        _puzzleLastMoveUci = result.playedUci;
        _clearPvState();
        _isDraggingBoard = false;
      });
    } else if (result.verdict == PuzzleMoveVerdict.playableButWeaker) {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _attemptCount = attemptsForSolve;
        _hintsUsedCount = hintsForSolve;
        _puzzleStatus = _PuzzleStatus.playable;
        _lastAttemptWasGameBlunder = false;
        _lastAttemptEngineBusy = false;
        _lastRefutationSan = result.refutationSan;
        _lastRefutationUci = result.refutationUci;
        _puzzleBoardFen = puzzle.move.fenBefore;
        _puzzleLastMoveUci = null;
        _isDraggingBoard = false;
      });
    } else {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _activePuzzleMoveId = puzzle.move.id;
        _attemptCount = attemptsForSolve;
        _hintsUsedCount = hintsForSolve;
        _puzzleStatus = _PuzzleStatus.incorrect;
        _lastAttemptWasGameBlunder = result.isGameBlunder;
        _lastAttemptEngineBusy = wantsAsyncEngineCheck && engineBusy;
        _lastRefutationSan = result.refutationSan;
        _lastRefutationUci = result.refutationUci;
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
    final hasConceptualHint = _conceptualHintForPuzzle(puzzle) != null;
    final currentHintStep = isSame ? _hintStep : 0;
    final nextHintStep =
        (hasConceptualHint && currentHintStep == 0) ? 1 : 2;
    setState(() {
      _activePuzzleMoveId = puzzle.move.id;
      _attemptCount = isSame ? _attemptCount : 0;
      _hintsUsedCount = (isSame ? _hintsUsedCount : 0) + 1;
      _replayPhase = _ReplayPhase.none;
      _replayPunishmentSan = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _lastAttemptWasGameBlunder = false;
      _lastAttemptEngineBusy = false;
      _lastRefutationSan = null;
      _lastRefutationUci = null;
      _puzzleBoardFen = puzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
      _hintStep = nextHintStep;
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
      _replayPhase = _ReplayPhase.none;
      _replayPunishmentSan = null;
      _puzzleStatus = _PuzzleStatus.revealed;
      _lastAttemptWasGameBlunder = false;
      _lastAttemptEngineBusy = false;
      _lastRefutationSan = null;
      _lastRefutationUci = null;
      _hintStep = 0;
      _puzzleBoardFen = solvedFen ?? puzzle.move.fenBefore;
      _puzzleLastMoveUci = bestUci.length >= 4 ? bestUci : null;
      _clearPvState();
      _isDraggingBoard = false;
    });
  }

  void _retryCurrentPuzzle(MistakePuzzle puzzle) {
    _cancelReplayTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    _evalAttemptGeneration++;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _activePuzzleMoveId = puzzle.move.id;
      _autoReplayedMoveId = puzzle.move.id;
      _justSolvedPuzzle = null;
      _replayPhase = _ReplayPhase.none;
      _replayPunishmentSan = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _acceptedAlternateSan = null;
      _lastAttemptWasGameBlunder = false;
      _lastAttemptEngineBusy = false;
      _lastRefutationSan = null;
      _lastRefutationUci = null;
      _hintStep = 0;
      _attemptCount = 0;
      _hintsUsedCount = 0;
      _puzzleBoardFen = puzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
      _clearPvState();
      _isDraggingBoard = false;
    });
  }

  Future<void> _openGameAtMove(MistakePuzzle puzzle) async {
    final db = ref.read(appDatabaseProvider);
    final game = await db.getGameById(puzzle.gameId);
    if (game != null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ReviewScreen(
            game: game,
            initialPly: puzzle.move.ply,
          ),
        ),
      );
    }
  }

  void _togglePvLine(MistakePuzzle puzzle, _PvLineMode mode) {
    unawaited(HapticFeedback.selectionClick());
    if (_pvMode == mode) {
      setState(_clearPvState);
      return;
    }

    final steps = <_PuzzlePvStep>[_PuzzlePvStep(fen: puzzle.move.fenBefore)];
    if (mode == _PvLineMode.bestLine) {
      var tokens = _parsePvTokens(puzzle.move.bestPvUci);
      if (tokens.isEmpty) {
        final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
        if (bestUci.length >= 4) {
          tokens = <String>[bestUci];
        }
      }
      var currentFen = puzzle.move.fenBefore;
      for (final uci in tokens) {
        final san = uciToSanRules(currentFen, uci) ?? uci;
        final nextFen = applyUciMoveRules(currentFen, uci);
        if (nextFen == null) break;
        steps.add(_PuzzlePvStep(fen: nextFen, uciMove: uci, sanMove: san));
        currentFen = nextFen;
      }
    } else if (mode == _PvLineMode.refutation) {
      // Step 1 is the user's blunder; subsequent steps are the opponent's refutation PV.
      final blunderUci = puzzle.move.uciMove.trim();
      if (blunderUci.length >= 4) {
        steps.add(
          _PuzzlePvStep(
            fen: puzzle.move.fenAfter,
            uciMove: blunderUci,
            sanMove: puzzle.move.sanMove,
          ),
        );
      }
      final refTokens = _parsePvTokens(puzzle.move.refutationPvUci);
      var currentFen = puzzle.move.fenAfter;
      for (final uci in refTokens) {
        final san = uciToSanRules(currentFen, uci) ?? uci;
        final nextFen = applyUciMoveRules(currentFen, uci);
        if (nextFen == null) break;
        steps.add(_PuzzlePvStep(fen: nextFen, uciMove: uci, sanMove: san));
        currentFen = nextFen;
      }
    }

    if (steps.length <= 1) return;
    final initialIndex = mode == _PvLineMode.refutation && steps.length > 2
        ? 2
        : 1;
    setState(() {
      _pvMode = mode;
      _pvSteps = steps;
      _pvStepIndex = initialIndex;
    });
  }

  void _stepPv(int delta) {
    if (_pvMode == _PvLineMode.none || _pvSteps.isEmpty) return;
    final next = (_pvStepIndex + delta).clamp(0, _pvSteps.length - 1);
    if (next == _pvStepIndex) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _pvStepIndex = next;
    });
  }

  void _advancePuzzle(List<MistakePuzzle> filteredPuzzles, int safeIndex) {
    _cancelReplayTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    _evalAttemptGeneration++;
    unawaited(HapticFeedback.selectionClick());
    if (_justSolvedPuzzle != null) {
      final sessionLimit = ref.read(puzzleFilterProvider).sessionLimit;
      if (sessionLimit != null &&
          (_sessionSolvedCount >= sessionLimit || filteredPuzzles.isEmpty)) {
        setState(() {
          _sessionCompleted = true;
          _justSolvedPuzzle = null;
          _pinnedPuzzleMoveId = null;
          _activePuzzleMoveId = null;
          _autoReplayedMoveId = null;
          _puzzleStatus = _PuzzleStatus.waiting;
          _acceptedAlternateSan = null;
          _lastAttemptWasGameBlunder = false;
          _lastAttemptEngineBusy = false;
          _lastRefutationSan = null;
          _lastRefutationUci = null;
          _hintStep = 0;
          _attemptCount = 0;
          _hintsUsedCount = 0;
          _replayPhase = _ReplayPhase.none;
          _replayPunishmentSan = null;
          _puzzleBoardFen = null;
          _puzzleLastMoveUci = null;
          _clearPvState();
          _isDraggingBoard = false;
        });
        return;
      }
      final nextIndex = filteredPuzzles.isEmpty
          ? 0
          : safeIndex.clamp(0, filteredPuzzles.length - 1);
      final nextPuzzle =
          filteredPuzzles.isEmpty ? null : filteredPuzzles[nextIndex];
      setState(() {
        _justSolvedPuzzle = null;
        _pinnedPuzzleMoveId = null;
        _currentPuzzleIndex = nextIndex;
        _activePuzzleMoveId = nextPuzzle?.move.id;
        _autoReplayedMoveId = null;
        _puzzleStatus = _PuzzleStatus.waiting;
        _acceptedAlternateSan = null;
        _lastAttemptWasGameBlunder = false;
        _lastAttemptEngineBusy = false;
        _lastRefutationSan = null;
        _lastRefutationUci = null;
        _hintStep = 0;
        _attemptCount = 0;
        _hintsUsedCount = 0;
        _replayPhase = _ReplayPhase.none;
        _replayPunishmentSan = null;
        _puzzleBoardFen = nextPuzzle?.move.fenBefore;
        _puzzleLastMoveUci = null;
        _clearPvState();
        _isDraggingBoard = false;
      });
      return;
    }

    if (filteredPuzzles.isEmpty) return;
    final nextIndex = (safeIndex + 1) % filteredPuzzles.length;
    final nextPuzzle = filteredPuzzles[nextIndex];
    setState(() {
      _pinnedPuzzleMoveId = null;
      _currentPuzzleIndex = nextIndex;
      _activePuzzleMoveId = nextPuzzle.move.id;
      _autoReplayedMoveId = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _acceptedAlternateSan = null;
      _lastAttemptWasGameBlunder = false;
      _lastAttemptEngineBusy = false;
      _lastRefutationSan = null;
      _lastRefutationUci = null;
      _hintStep = 0;
      _attemptCount = 0;
      _hintsUsedCount = 0;
      _replayPhase = _ReplayPhase.none;
      _replayPunishmentSan = null;
      _puzzleBoardFen = nextPuzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
      _clearPvState();
      _isDraggingBoard = false;
    });
  }

  Future<void> _practiceAgain(MistakePuzzle puzzle) async {
    _cancelReplayTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    _evalAttemptGeneration++;
    unawaited(HapticFeedback.selectionClick());
    ref.read(learningMotifFilterProvider.notifier).state = null;
    ref.read(learningEcoFilterProvider.notifier).state = null;
    ref.read(puzzleFilterProvider.notifier).state =
        const PuzzleFilterCriteria();
    await ref.read(appDatabaseProvider).requeuePuzzleKeepStreak(puzzle.move.id);
    if (!mounted) return;
    setState(() {
      _activeTab = _LearningTab.unsolved;
      _sessionSolvedCount = 0;
      _sessionCompleted = false;
      _pinnedPuzzleMoveId = puzzle.move.id;
      _justSolvedPuzzle = null;
      _activePuzzleMoveId = puzzle.move.id;
      _autoReplayedMoveId = null;
      _puzzleStatus = _PuzzleStatus.waiting;
      _acceptedAlternateSan = null;
      _lastAttemptWasGameBlunder = false;
      _lastAttemptEngineBusy = false;
      _lastRefutationSan = null;
      _lastRefutationUci = null;
      _hintStep = 0;
      _attemptCount = 0;
      _hintsUsedCount = 0;
      _replayPhase = _ReplayPhase.none;
      _replayPunishmentSan = null;
      _puzzleBoardFen = puzzle.move.fenBefore;
      _puzzleLastMoveUci = null;
      _clearPvState();
      _isDraggingBoard = false;
    });
  }

  String? _autoSpeakCommentForPuzzle({
    required MistakePuzzle puzzle,
    required _PuzzleStatus status,
    required int hintStep,
    required bool isSamePuzzle,
    required TemplateRealizer? realizer,
  }) {
    switch (status) {
      case _PuzzleStatus.waiting:
        if (hintStep == 1) {
          final conceptualHint = _conceptualHintForPuzzle(puzzle);
          if (conceptualHint != null && conceptualHint.trim().isNotEmpty) {
            return conceptualHint;
          }
        }
        if (hintStep >= 2) {
          final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
          if (bestUci.length >= 4) {
            final sq = bestUci.substring(0, 2).toUpperCase();
            return 'Move the piece on $sq.';
          }
        }
        return null;
      case _PuzzleStatus.incorrect:
        if (isSamePuzzle && _lastAttemptWasGameBlunder) {
          if (_lastRefutationSan != null && _lastRefutationSan!.isNotEmpty) {
            return "That's the blunder you played (${puzzle.move.sanMove}) — $_lastRefutationSan punishes it. Try a different idea.";
          }
          return "That's the blunder you played (${puzzle.move.sanMove}) — try a different idea.";
        }
        if (isSamePuzzle && _lastAttemptEngineBusy) {
          return 'Stockfish busy with background review — only the top move can be checked right now.';
        }
        if (isSamePuzzle &&
            _lastRefutationSan != null &&
            _lastRefutationSan!.isNotEmpty) {
          return 'Not quite — $_lastRefutationSan punishes that. Try again!';
        }
        return 'Not quite — try again!';
      case _PuzzleStatus.playable:
        return 'Playable, but there is an even stronger move — try again!';
      case _PuzzleStatus.correct:
        final explanation = CoachCard.renderExplanation(
          move: puzzle.move,
          gameId: puzzle.gameId,
          templateRealizer: realizer,
        );
        return 'Correct! $explanation';
      case _PuzzleStatus.correctAlternate:
        final explanation = CoachCard.renderExplanation(
          move: puzzle.move,
          gameId: puzzle.gameId,
          templateRealizer: realizer,
        );
        return 'Great find! $explanation';
      case _PuzzleStatus.revealed:
        return CoachCard.renderExplanation(
          move: puzzle.move,
          gameId: puzzle.gameId,
          templateRealizer: realizer,
        );
      case _PuzzleStatus.checking:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    ref.listen<String>(activeUsernameProvider, (previous, next) {
      if (previous != null && _userKey(previous) != _userKey(next)) {
        setState(_resetPuzzleState);
      }
    });
    ref.listen<String?>(learningMotifFilterProvider, (previous, next) {
      if (previous != next) {
        _resetForExternalDrillChange();
      }
    });
    ref.listen<String?>(learningEcoFilterProvider, (previous, next) {
      if (previous != next) {
        _resetForExternalDrillChange();
      }
    });
    ref.listen<PuzzleFilterCriteria>(puzzleFilterProvider, (previous, next) {
      if (previous != next) {
        _resetForFilterCriteriaChange();
      }
    });

    final activeUsername = ref.watch(activeUsernameProvider);
    final summaryAsync = ref.watch(insightsSummaryProvider);
    final motifFilter = ref.watch(learningMotifFilterProvider);
    final ecoFilter = ref.watch(learningEcoFilterProvider);
    final filterCriteria = ref.watch(puzzleFilterProvider);
    final realizer = ref.watch(templateRealizerProvider).valueOrNull;
    final voiceState = ref.watch(voiceCoachProvider);
    final voiceController = ref.read(voiceCoachProvider.notifier);
    _voiceController = voiceController;
    final loadedSummary = summaryAsync.valueOrNull;
    final hasLoadedData = loadedSummary != null && !loadedSummary.isEmpty;
    final solvedTodayCount = loadedSummary?.solvedTodayCount ?? 0;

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
          if (activeUsername.isNotEmpty && hasLoadedData)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: Container(
                  key: const Key('daily_progress_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: palette.emeraldDarkBg.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: palette.emerald.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    'Today: $solvedTodayCount / $_dailyGoal',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: palette.emeraldText,
                    ),
                  ),
                ),
              ),
            ),
          if (activeUsername.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Material(
                  color: palette.surface,
                  shape: StadiumBorder(
                    side: BorderSide(color: palette.border),
                  ),
                  child: InkWell(
                    key: const Key('learning_account_pill'),
                    customBorder: const StadiumBorder(),
                    onTap: () async {
                      final next = await showAccountSheet(
                        context,
                        currentUsername: activeUsername,
                      );
                      if (next == null || next.isEmpty) return;
                      ref.read(activeUsernameProvider.notifier).state = next;
                      await ref
                          .read(syncControllerProvider.notifier)
                          .syncLatest(next);
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              activeUsername,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.emeraldLight,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: palette.textMuted,
                            ),
                          ],
                        ),
                      ),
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
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 600;
                    final horizontalInset = isCompact ? 12.0 : 0.0;
                    return ListView(
                      padding: isCompact
                          ? const EdgeInsets.fromLTRB(0, 8, 0, 24)
                          : const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      children: [
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalInset,
                          ),
                          child: _LearningTabToggle(
                            activeTab: _activeTab,
                            unsolvedCount: 0,
                            solvedCount: 0,
                            onSelect: (tab) {
                              if (tab == _activeTab) return;
                              unawaited(HapticFeedback.selectionClick());
                              setState(() => _activeTab = tab);
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_activeTab == _LearningTab.openings)
                          const OpeningsHubView()
                        else
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: _EmptyLearningState(
                              activeUsername: activeUsername,
                            ),
                          ),
                      ],
                    );
                  },
                );
              }

              final unsolvedPuzzles = summary.puzzles;
              final drillFiltered = _applyDrillFilters(
                unsolvedPuzzles,
                motifFilter: motifFilter,
                ecoFilter: ecoFilter,
              );
              final unboundedMatches = applyPuzzleFilter(
                drillFiltered,
                filterCriteria.copyWith(clearSessionLimit: true),
              );
              final sessionLimit = filterCriteria.sessionLimit;
              final List<MistakePuzzle> filteredPuzzles;
              final int sessionTotal;
              final int sessionDisplayIndex;
              if (sessionLimit != null && sessionLimit > 0) {
                final remainingSlots =
                    math.max(0, sessionLimit - _sessionSolvedCount);
                filteredPuzzles = remainingSlots > 0
                    ? unboundedMatches.take(remainingSlots).toList()
                    : const <MistakePuzzle>[];
                sessionTotal = math.min(
                  sessionLimit,
                  unboundedMatches.length + _sessionSolvedCount,
                );
                sessionDisplayIndex = sessionTotal == 0
                    ? 0
                    : (_justSolvedPuzzle != null
                        ? math.min(_sessionSolvedCount, sessionTotal)
                        : math.min(_sessionSolvedCount + 1, sessionTotal));
              } else {
                filteredPuzzles = unboundedMatches;
                sessionTotal = 0;
                sessionDisplayIndex = 0;
              }
              final solvedPuzzles = summary.solvedPuzzles;
              final hasActiveDrillFilter =
                  (motifFilter != null && motifFilter.trim().isNotEmpty) ||
                      (ecoFilter != null && ecoFilter.trim().isNotEmpty);
              final isSessionCompleted = _sessionCompleted ||
                  (sessionLimit != null &&
                      _justSolvedPuzzle == null &&
                      _sessionSolvedCount > 0 &&
                      filteredPuzzles.isEmpty);

              int safeIndex = filteredPuzzles.isEmpty
                  ? 0
                  : _currentPuzzleIndex.clamp(0, filteredPuzzles.length - 1);
              if (_pinnedPuzzleMoveId != null) {
                final pinnedIdx = filteredPuzzles
                    .indexWhere((p) => p.move.id == _pinnedPuzzleMoveId);
                if (pinnedIdx != -1) {
                  safeIndex = pinnedIdx;
                }
              }

              final MistakePuzzle? currentPuzzle = isSessionCompleted
                  ? null
                  : (_justSolvedPuzzle ??
                      (filteredPuzzles.isEmpty
                          ? null
                          : filteredPuzzles[safeIndex]));
              final bool isSamePuzzle = currentPuzzle != null &&
                  _activePuzzleMoveId == currentPuzzle.move.id;
              final _PuzzleStatus effectiveStatus = _justSolvedPuzzle != null
                  ? (_puzzleStatus == _PuzzleStatus.correctAlternate
                      ? _PuzzleStatus.correctAlternate
                      : _PuzzleStatus.correct)
                  : (isSamePuzzle ? _puzzleStatus : _PuzzleStatus.waiting);
              final int effectiveHintStep =
                  _justSolvedPuzzle == null && isSamePuzzle ? _hintStep : 0;
              final _ReplayPhase effectiveReplayPhase =
                  _justSolvedPuzzle == null && isSamePuzzle
                      ? _replayPhase
                      : _ReplayPhase.none;
              final String? effectivePunishmentSan =
                  effectiveReplayPhase == _ReplayPhase.punishment
                      ? _replayPunishmentSan
                      : null;
              final bool isPvActive = isSamePuzzle &&
                  _pvMode != _PvLineMode.none &&
                  _pvSteps.isNotEmpty;
              final _PuzzlePvStep? activePvStep = isPvActive
                  ? _pvSteps[_pvStepIndex.clamp(0, _pvSteps.length - 1)]
                  : null;
              final String? effectiveBoardFen = activePvStep?.fen ??
                  (isSamePuzzle
                      ? (_puzzleBoardFen ?? currentPuzzle.move.fenBefore)
                      : currentPuzzle?.move.fenBefore);
              final String? restingLastMoveUci = (currentPuzzle != null &&
                      (effectiveBoardFen == null ||
                          effectiveBoardFen == currentPuzzle.move.fenBefore))
                  ? currentPuzzle.prevMoveUci
                  : null;
              final String? effectiveLastMoveUci = activePvStep != null
                  ? (activePvStep.uciMove ?? restingLastMoveUci)
                  : (isSamePuzzle
                      ? (_puzzleLastMoveUci ?? restingLastMoveUci)
                      : restingLastMoveUci);

              final isSolvedOrRevealed =
                  effectiveStatus == _PuzzleStatus.correct ||
                      effectiveStatus == _PuzzleStatus.correctAlternate ||
                      effectiveStatus == _PuzzleStatus.revealed;

              String? effectiveThreatArrowUci;
              if (isPvActive && _pvMode == _PvLineMode.refutation) {
                if (_pvStepIndex == 1 && _pvSteps.length > 2) {
                  effectiveThreatArrowUci = _pvSteps[2].uciMove;
                } else if (_pvStepIndex >= 2) {
                  effectiveThreatArrowUci = activePvStep?.uciMove;
                }
              } else if (!isSolvedOrRevealed &&
                  effectiveReplayPhase == _ReplayPhase.none &&
                  isSamePuzzle &&
                  (effectiveStatus == _PuzzleStatus.incorrect ||
                      effectiveStatus == _PuzzleStatus.playable) &&
                  _lastRefutationUci != null &&
                  _lastRefutationUci!.length >= 4) {
                effectiveThreatArrowUci = _lastRefutationUci;
              }

              final isInteractive = currentPuzzle != null &&
                  !isSolvedOrRevealed &&
                  effectiveReplayPhase == _ReplayPhase.none &&
                  effectiveStatus != _PuzzleStatus.checking;
              final validMoves = isInteractive
                  ? _legalMovesFor(currentPuzzle.move.fenBefore)
                  : const <String, Set<String>>{};

              // Auto-play the game mistake animation once whenever a fresh
              // unsolved puzzle appears in waiting state with no hint active.
              if (widget.isActiveTab &&
                  _activeTab == _LearningTab.unsolved &&
                  _justSolvedPuzzle == null &&
                  currentPuzzle != null &&
                  _autoReplayedMoveId != currentPuzzle.move.id &&
                  effectiveStatus == _PuzzleStatus.waiting &&
                  effectiveHintStep == 0) {
                final puzzleToAnimate = currentPuzzle;
                _autoReplayedMoveId = puzzleToAnimate.move.id;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted ||
                      !widget.isActiveTab ||
                      _justSolvedPuzzle != null) {
                    return;
                  }
                  final stillSame =
                      _activePuzzleMoveId == null ||
                          _activePuzzleMoveId == puzzleToAnimate.move.id;
                  if (stillSame &&
                      (_puzzleStatus != _PuzzleStatus.waiting ||
                          _hintStep != 0)) {
                    return;
                  }
                  _triggerMistakeReplay(puzzleToAnimate);
                });
              }

              // Auto-speak Coach comments on puzzle feedback (Hint, Incorrect,
              // Playable, Solved, Revealed) when Voice Coach auto-speak is ON.
              if (widget.isActiveTab &&
                  _activeTab == _LearningTab.unsolved &&
                  currentPuzzle != null &&
                  effectiveReplayPhase == _ReplayPhase.none &&
                  voiceState.autoSpeak &&
                  voiceState.isInstalled) {
                final commentText = _autoSpeakCommentForPuzzle(
                  puzzle: currentPuzzle,
                  status: effectiveStatus,
                  hintStep: effectiveHintStep,
                  isSamePuzzle: isSamePuzzle,
                  realizer: realizer,
                );
                if (commentText != null && commentText.trim().isNotEmpty) {
                  final autoSpeakKey =
                      '${currentPuzzle.move.id}:${effectiveStatus.name}:hint=$effectiveHintStep:$commentText';
                  if (_lastAutoSpokenKey != autoSpeakKey) {
                    _lastAutoSpokenKey = autoSpeakKey;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted ||
                          !widget.isActiveTab ||
                          _activeTab != _LearningTab.unsolved) {
                        return;
                      }
                      unawaited(
                        voiceController.speak(
                          commentText,
                          toggleIfSame: false,
                        ),
                      );
                    });
                  }
                }
              }

              return LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 600;
                  final isWide = constraints.maxWidth >= 760;
                  final horizontalInset = isCompact ? 12.0 : 0.0;

                  return ListView(
                    key: const Key('learning_list_view'),
                    physics: _isDraggingBoard
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    padding: isCompact
                        ? const EdgeInsets.fromLTRB(0, 8, 0, 16)
                        : const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: horizontalInset),
                        child: _LearningTabToggle(
                          activeTab: _activeTab,
                          unsolvedCount: summary.puzzlesCount,
                          solvedCount: summary.solvedPuzzlesCount,
                          onSelect: (tab) {
                            if (tab == _activeTab) return;
                            _cancelReplayTimers();
                            unawaited(_voiceController?.stop());
                            _lastAutoSpokenKey = null;
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _activeTab = tab;
                              _justSolvedPuzzle = null;
                              _replayPhase = _ReplayPhase.none;
                              _replayPunishmentSan = null;
                              _clearPvState();
                            });
                          },
                        ),
                      ),
                      if (_activeTab == _LearningTab.unsolved &&
                          (unsolvedPuzzles.isNotEmpty ||
                              hasActiveDrillFilter ||
                              filterCriteria.hasCustomFilters)) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: horizontalInset),
                          child: _PuzzleFilterStrip(
                            criteria: filterCriteria,
                            sessionCurrent: sessionDisplayIndex,
                            sessionTotal: sessionTotal,
                            onOpenFilterSheet: () =>
                                unawaited(_openFilterSheet(unsolvedPuzzles)),
                            onUpdateCriteria: _updateFilterCriteria,
                            onSelectSeverity: _selectSeverity,
                            leadingChip: hasActiveDrillFilter
                                ? _ActiveDrillFilterBar(
                                    motifFilter: motifFilter,
                                    ecoFilter: ecoFilter,
                                    matchCount: filteredPuzzles.length,
                                    onClear: _clearDrillFilters,
                                  )
                                : null,
                          ),
                        ),
                      ],
                      SizedBox(height: isCompact ? 10 : 12),
                      if (_activeTab == _LearningTab.unsolved)
                        _PersonalPuzzleTrainerSection(
                          puzzles: filteredPuzzles,
                          currentPuzzle: currentPuzzle,
                          isJustSolved: _justSolvedPuzzle != null,
                          isLastInSession: _justSolvedPuzzle != null &&
                              (filteredPuzzles.isEmpty ||
                                  (sessionLimit != null &&
                                      _sessionSolvedCount >= sessionLimit)),
                          sessionCompleted: isSessionCompleted,
                          sessionSolvedCount: _sessionSolvedCount,
                          replayPhase: effectiveReplayPhase,
                          replayPunishmentSan: effectivePunishmentSan,
                          status: effectiveStatus,
                          acceptedAlternateSan: _acceptedAlternateSan,
                          lastAttemptWasGameBlunder:
                              isSamePuzzle && _lastAttemptWasGameBlunder,
                          lastAttemptEngineBusy:
                              isSamePuzzle && _lastAttemptEngineBusy,
                          lastRefutationSan:
                              isSamePuzzle ? _lastRefutationSan : null,
                          threatArrowUci: effectiveThreatArrowUci,
                          hintStep: effectiveHintStep,
                          boardFen: effectiveBoardFen,
                          lastMoveUci: effectiveLastMoveUci,
                          validMoves: validMoves,
                          pvMode: isPvActive ? _pvMode : _PvLineMode.none,
                          pvStepIndex: isPvActive ? _pvStepIndex : 0,
                          pvTotalSteps: isPvActive ? _pvSteps.length : 0,
                          pvCurrentSan: activePvStep?.sanMove,
                          unsolvedCount: summary.puzzlesCount,
                          solvedCount: summary.solvedPuzzlesCount,
                          isFilteredEmpty: currentPuzzle == null &&
                              unsolvedPuzzles.isNotEmpty,
                          hasActiveDrillFilter: hasActiveDrillFilter,
                          availableHeight: constraints.maxHeight,
                          isCompact: isCompact,
                          isWide: isWide,
                          realizer: realizer,
                          voiceStatus: voiceState.status,
                          onSpeakExplanation: (text) {
                            if (voiceState.isActiveSpeech) {
                              unawaited(voiceController.stop());
                            } else if (!voiceState.isInstalled &&
                                !voiceState.isBusyDownload) {
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: const Text(
                                      'Download Piper Voice (~83 MB) to hear Coach explanations.',
                                    ),
                                    action: SnackBarAction(
                                      label: 'Download',
                                      onPressed: () => unawaited(
                                        voiceController.downloadVoice(),
                                      ),
                                    ),
                                  ),
                                );
                            } else {
                              unawaited(voiceController.speak(text));
                            }
                          },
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
                          onTryAgain: currentPuzzle == null
                              ? null
                              : () => _retryCurrentPuzzle(currentPuzzle),
                          onOpenGame: currentPuzzle == null
                              ? null
                              : () => unawaited(_openGameAtMove(currentPuzzle)),
                          onToggleBestLine: currentPuzzle == null
                              ? null
                              : () => _togglePvLine(
                                    currentPuzzle,
                                    _PvLineMode.bestLine,
                                  ),
                          onToggleRefutationLine: currentPuzzle == null
                              ? null
                              : () => _togglePvLine(
                                    currentPuzzle,
                                    _PvLineMode.refutation,
                                  ),
                          onPvPrev: () => _stepPv(-1),
                          onPvNext: () => _stepPv(1),
                          onNextPuzzle: () =>
                              _advancePuzzle(filteredPuzzles, safeIndex),
                          onRestartSession: _restartSession,
                          onClearFilter: _clearAllFilters,
                          onViewSolved: () {
                            _cancelReplayTimers();
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _activeTab = _LearningTab.solved;
                              _justSolvedPuzzle = null;
                              _replayPhase = _ReplayPhase.none;
                              _replayPunishmentSan = null;
                              _clearPvState();
                            });
                          },
                        )
                      else if (_activeTab == _LearningTab.openings)
                        const OpeningsHubView()
                      else
                        Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: horizontalInset),
                          child: _SolvedPuzzlesList(
                            solvedPuzzles: solvedPuzzles,
                            realizer: realizer,
                            onPracticeAgain: _practiceAgain,
                            onOpenGame: (p) => unawaited(_openGameAtMove(p)),
                          ),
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

class _ActiveDrillFilterBar extends StatelessWidget {
  const _ActiveDrillFilterBar({
    required this.motifFilter,
    required this.ecoFilter,
    required this.matchCount,
    required this.onClear,
  });

  final String? motifFilter;
  final String? ecoFilter;
  final int matchCount;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final label = (motifFilter != null && motifFilter!.trim().isNotEmpty)
        ? 'Pattern: ${AppDatabase.formatMotifLabel(motifFilter!)}'
        : 'Opening: ${ecoFilter!.trim()}';

    return Material(
      color: palette.emerald.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        key: const Key('learning_active_drill_chip'),
        onTap: onClear,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: palette.emerald.withValues(alpha: 0.55),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.filter_alt_rounded,
                size: 16,
                color: palette.emeraldLight,
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Text(
                  '$label ($matchCount)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: palette.emeraldText,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.close_rounded,
                size: 16,
                color: palette.emeraldLight,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PuzzleFilterStrip extends StatelessWidget {
  const _PuzzleFilterStrip({
    required this.criteria,
    required this.sessionCurrent,
    required this.sessionTotal,
    required this.onOpenFilterSheet,
    required this.onUpdateCriteria,
    required this.onSelectSeverity,
    this.leadingChip,
  });

  final PuzzleFilterCriteria criteria;
  final int sessionCurrent;
  final int sessionTotal;
  final VoidCallback onOpenFilterSheet;
  final ValueChanged<PuzzleFilterCriteria> onUpdateCriteria;
  final ValueChanged<PuzzleSeverityFilter> onSelectSeverity;
  final Widget? leadingChip;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final activeCount = criteria.activeFilterCount;
    final hasOpening =
        criteria.openingName != null && criteria.openingName!.trim().isNotEmpty;

    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0.0, 0.9, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        key: const Key('puzzle_filter_strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(right: 16),
        child: Row(
          children: [
            _CustomFilterButton(
              activeCount: activeCount,
              palette: palette,
              onTap: onOpenFilterSheet,
            ),
            const SizedBox(width: 6),
            for (final motif in criteria.motifs) ...[
              _RemovableFilterPill(
                key: Key('active_motif_pill_$motif'),
                label: formatPuzzleMotifLabel(motif),
                palette: palette,
                accentColor: palette.emerald,
                textColor: palette.emeraldLight,
                onRemove: () {
                  final nextMotifs = Set<String>.of(criteria.motifs)
                    ..remove(motif);
                  onUpdateCriteria(criteria.copyWith(motifs: nextMotifs));
                },
              ),
              const SizedBox(width: 6),
            ],
            if (criteria.phase != PuzzlePhaseFilter.all) ...[
              _RemovableFilterPill(
                key: const Key('active_phase_pill'),
                label: criteria.phase.label,
                palette: palette,
                onRemove: () => onUpdateCriteria(
                  criteria.copyWith(phase: PuzzlePhaseFilter.all),
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (criteria.side != PuzzleSideFilter.all) ...[
              _RemovableFilterPill(
                key: const Key('active_side_pill'),
                label: criteria.side.label,
                palette: palette,
                onRemove: () => onUpdateCriteria(
                  criteria.copyWith(side: PuzzleSideFilter.all),
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (hasOpening) ...[
              _RemovableFilterPill(
                key: const Key('active_opening_pill'),
                label: criteria.openingName!.trim(),
                palette: palette,
                onRemove: () => onUpdateCriteria(
                  criteria.copyWith(clearOpeningName: true),
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (criteria.sessionLimit != null && sessionTotal > 0) ...[
              _RemovableFilterPill(
                key: const Key('puzzle_session_progress_badge'),
                label: 'Session $sessionCurrent / $sessionTotal',
                palette: palette,
                accentColor: palette.sky,
                textColor: palette.sky,
                onRemove: () => onUpdateCriteria(
                  criteria.copyWith(clearSessionLimit: true),
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (leadingChip != null) ...[
              leadingChip!,
              const SizedBox(width: 6),
            ],
            for (var i = 0; i < PuzzleSeverityFilter.values.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _FilterChipPill(
                key: Key(
                  'puzzle_filter_${PuzzleSeverityFilter.values[i].name}',
                ),
                label: PuzzleSeverityFilter.values[i].label,
                selected: criteria.severity == PuzzleSeverityFilter.values[i],
                palette: palette,
                onTap: () => onSelectSeverity(PuzzleSeverityFilter.values[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CustomFilterButton extends StatelessWidget {
  const _CustomFilterButton({
    required this.activeCount,
    required this.palette,
    required this.onTap,
  });

  final int activeCount;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isActive = activeCount > 0;
    return InkWell(
      key: const Key('puzzle_custom_filter_button'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isActive
              ? palette.emerald.withValues(alpha: 0.2)
              : palette.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isActive ? palette.emerald : palette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.tune_rounded,
              size: 15,
              color: isActive ? palette.emeraldLight : palette.textSubtle,
            ),
            const SizedBox(width: 6),
            Text(
              isActive ? 'Filter · $activeCount' : 'Filter',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isActive ? palette.emeraldLight : palette.textSubtle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RemovableFilterPill extends StatelessWidget {
  const _RemovableFilterPill({
    super.key,
    required this.label,
    required this.palette,
    required this.onRemove,
    this.accentColor,
    this.textColor,
  });

  final String label;
  final AppPalette palette;
  final VoidCallback onRemove;
  final Color? accentColor;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final bg = accentColor != null
        ? accentColor!.withValues(alpha: 0.16)
        : palette.surface;
    final border = accentColor != null
        ? accentColor!.withValues(alpha: 0.5)
        : palette.border;
    final fg = textColor ?? palette.textSubtle;

    return InkWell(
      onTap: onRemove,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Icon(
              Icons.close_rounded,
              size: 14,
              color: fg,
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    super.key,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? palette.emerald.withValues(alpha: 0.18)
              : palette.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? palette.emerald.withValues(alpha: 0.55)
                : palette.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? palette.emeraldLight : palette.textSubtle,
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
              label: 'Puzzles ($unsolvedCount)',
              icon: Icons.extension_rounded,
              selected: activeTab == _LearningTab.unsolved,
              onTap: () => onSelect(_LearningTab.unsolved),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabPill(
              key: const Key('learning_tab_openings'),
              label: 'Openings',
              icon: Icons.menu_book_rounded,
              selected: activeTab == _LearningTab.openings,
              onTap: () => onSelect(_LearningTab.openings),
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
    required this.onOpenGame,
  });

  final List<MistakePuzzle> solvedPuzzles;
  final TemplateRealizer? realizer;
  final ValueChanged<MistakePuzzle> onPracticeAgain;
  final ValueChanged<MistakePuzzle> onOpenGame;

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
            onOpenGame: () => onOpenGame(puzzle),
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
    required this.onOpenGame,
  });

  final MistakePuzzle puzzle;
  final TemplateRealizer? realizer;
  final VoidCallback onPracticeAgain;
  final VoidCallback onOpenGame;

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
    final reviewStatus = _formatSolvedSpacedRepStatus(puzzle);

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
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Played ${puzzle.move.sanMove} → Best move: $bestLabel',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.emeraldLight,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                key: Key('solved_review_status_${puzzle.move.id}'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: palette.background,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: palette.border),
                ),
                child: Text(
                  reviewStatus,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: palette.textSubtle,
                  ),
                ),
              ),
            ],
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
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                key: Key('solved_open_game_${puzzle.move.id}'),
                onPressed: onOpenGame,
                style: TextButton.styleFrom(
                  foregroundColor: palette.emeraldLight,
                  minimumSize: const Size(48, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text(
                  'Open Game →',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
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
            ],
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
    required this.currentPuzzle,
    required this.isJustSolved,
    required this.isLastInSession,
    required this.sessionCompleted,
    required this.sessionSolvedCount,
    required this.replayPhase,
    required this.replayPunishmentSan,
    required this.status,
    required this.acceptedAlternateSan,
    required this.lastAttemptWasGameBlunder,
    required this.lastAttemptEngineBusy,
    required this.lastRefutationSan,
    required this.threatArrowUci,
    required this.hintStep,
    required this.boardFen,
    required this.lastMoveUci,
    required this.validMoves,
    required this.pvMode,
    required this.pvStepIndex,
    required this.pvTotalSteps,
    required this.pvCurrentSan,
    required this.unsolvedCount,
    required this.solvedCount,
    required this.isFilteredEmpty,
    required this.hasActiveDrillFilter,
    required this.availableHeight,
    required this.isCompact,
    required this.isWide,
    required this.realizer,
    required this.voiceStatus,
    required this.onSpeakExplanation,
    required this.onBoardPointerDown,
    required this.onBoardPointerEnd,
    required this.onMovePlayed,
    required this.onReplayMistake,
    required this.onHint,
    required this.onShowSolution,
    required this.onTryAgain,
    required this.onOpenGame,
    required this.onToggleBestLine,
    required this.onToggleRefutationLine,
    required this.onPvPrev,
    required this.onPvNext,
    required this.onNextPuzzle,
    required this.onRestartSession,
    required this.onClearFilter,
    required this.onViewSolved,
  });

  final List<MistakePuzzle> puzzles;
  final MistakePuzzle? currentPuzzle;
  final bool isJustSolved;
  final bool isLastInSession;
  final bool sessionCompleted;
  final int sessionSolvedCount;
  final _ReplayPhase replayPhase;
  final String? replayPunishmentSan;
  final _PuzzleStatus status;
  final String? acceptedAlternateSan;
  final bool lastAttemptWasGameBlunder;
  final bool lastAttemptEngineBusy;
  final String? lastRefutationSan;
  final String? threatArrowUci;
  final int hintStep;
  final String? boardFen;
  final String? lastMoveUci;
  final Map<String, Set<String>> validMoves;
  final _PvLineMode pvMode;
  final int pvStepIndex;
  final int pvTotalSteps;
  final String? pvCurrentSan;
  final int unsolvedCount;
  final int solvedCount;
  final bool isFilteredEmpty;
  final bool hasActiveDrillFilter;
  final double availableHeight;
  final bool isCompact;
  final bool isWide;
  final TemplateRealizer? realizer;
  final VoiceCoachStatus voiceStatus;
  final ValueChanged<String> onSpeakExplanation;
  final VoidCallback onBoardPointerDown;
  final VoidCallback onBoardPointerEnd;
  final ValueChanged<String>? onMovePlayed;
  final VoidCallback? onReplayMistake;
  final VoidCallback? onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback? onTryAgain;
  final VoidCallback? onOpenGame;
  final VoidCallback? onToggleBestLine;
  final VoidCallback? onToggleRefutationLine;
  final VoidCallback onPvPrev;
  final VoidCallback onPvNext;
  final VoidCallback onNextPuzzle;
  final VoidCallback onRestartSession;
  final VoidCallback onClearFilter;
  final VoidCallback onViewSolved;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    Widget content;
    if (sessionCompleted) {
      content = Padding(
        padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 0),
        child: Container(
          key: const Key('puzzle_session_complete_banner'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          decoration: BoxDecoration(
            color: palette.emeraldDarkBg.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.emerald.withValues(alpha: 0.55)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: palette.emerald.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.emoji_events_rounded,
                  size: 26,
                  color: palette.emeraldLight,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Session Complete!',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'You solved $sessionSolvedCount ${sessionSolvedCount == 1 ? 'puzzle' : 'puzzles'} in this focused practice session.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: palette.emeraldText,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    key: const Key('session_restart_button'),
                    onPressed: onRestartSession,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.emerald,
                      foregroundColor: const Color(0xFF022C22),
                      minimumSize: const Size(48, 44),
                    ),
                    icon: const Icon(Icons.replay_rounded, size: 17),
                    label: const Text(
                      'Start Another Session',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  OutlinedButton(
                    key: const Key('session_clear_filters_button'),
                    onPressed: onClearFilter,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.textSubtle,
                      side: BorderSide(color: palette.border),
                      minimumSize: const Size(48, 44),
                    ),
                    child: const Text(
                      'Clear Filters',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    } else if (currentPuzzle == null) {
      content = Padding(
        padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 0),
        child: Container(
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
                isFilteredEmpty
                    ? 'No puzzles match this filter.'
                    : solvedCount > 0
                        ? 'All puzzles solved! Great work — analyze more games to generate fresh puzzles.'
                        : 'No blunder or miss puzzles queued yet — clean play! Analyze more games to build your personal puzzle deck.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: palette.textSecondary),
              ),
              if (isFilteredEmpty) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('clear_puzzle_filter_button'),
                  onPressed: onClearFilter,
                  child: const Text('Show All Puzzles'),
                ),
              ] else if (solvedCount > 0) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const Key('view_solved_puzzles_button'),
                  onPressed: onViewSolved,
                  icon: const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 16,
                  ),
                  label: Text('View Solved ($solvedCount)'),
                ),
              ],
            ],
          ),
        ),
      );
    } else {
      content = LayoutBuilder(
        builder: (context, constraints) {
          final puzzle = currentPuzzle!;
          final double maxBoardWidth = isWide
              ? math.min(460.0, constraints.maxWidth * 0.48)
              : math.min(
                  480.0,
                  isCompact ? constraints.maxWidth - 24.0 : constraints.maxWidth,
                );
          final double maxBoardHeight;
          if (isWide) {
            maxBoardHeight = availableHeight.isFinite
                ? math.max(220.0, availableHeight - 160.0)
                : 460.0;
          } else {
            // Keep the board full-width on portrait phones even when a pattern
            // or opening drill filter is active (chip is inline in the filter strip).
            maxBoardHeight = availableHeight.isFinite
                ? math.max(280.0, availableHeight - 230.0)
                : maxBoardWidth;
          }
          final boardSize =
              math.max(220.0, math.min(maxBoardWidth, maxBoardHeight));

          final isReplayingMistake = replayPhase != _ReplayPhase.none;
          final isSolvedOrRevealed = status == _PuzzleStatus.correct ||
              status == _PuzzleStatus.correctAlternate ||
              status == _PuzzleStatus.revealed;
          final isInteractive = !isSolvedOrRevealed &&
              !isReplayingMistake &&
              status != _PuzzleStatus.checking;
          final bestUci = puzzle.move.bestMoveUci?.trim() ?? '';
          final hintSq = (hintStep >= 2 &&
                  !isSolvedOrRevealed &&
                  !isReplayingMistake &&
                  bestUci.length >= 2)
              ? bestUci.substring(0, 2)
              : null;
          final motifSquares = isSolvedOrRevealed && pvMode == _PvLineMode.none
              ? _motifHighlightSquares(puzzle)
              : null;

          // Show the mistake badge on destination square during blunder frame.
          final bool showBlunderBadge = replayPhase == _ReplayPhase.blunder;
          final MoveClassification? replayBadgeCls = showBlunderBadge
              ? MoveClassification.fromDbValue(puzzle.move.classification)
              : null;
          final String? replayBadgeSquare =
              (showBlunderBadge && puzzle.move.uciMove.length >= 4)
                  ? puzzle.move.uciMove.substring(2, 4)
                  : null;
          final Color? replayBadgeColor = replayBadgeCls == null
              ? null
              : ClassificationStyle.of(replayBadgeCls).color;

          final boardWidget = Padding(
            padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 0),
            child: Center(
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
                  bestMoveUci: isSolvedOrRevealed &&
                          pvMode == _PvLineMode.none &&
                          bestUci.length >= 4
                      ? bestUci
                      : null,
                  threatArrowUci: threatArrowUci,
                  highlightSquares: motifSquares,
                  highlightSquaresColor: MoveClassification.fromDbValue(
                            puzzle.move.classification,
                          ) ==
                          MoveClassification.blunder
                      ? const Color(0xCCEF4444)
                      : const Color(0xCCF97316),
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
            ),
          );

          final detailsPanel = Padding(
            padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 0),
            child: _PuzzleDetailsPanel(
              puzzle: puzzle,
              status: status,
              acceptedAlternateSan: acceptedAlternateSan,
              lastAttemptWasGameBlunder: lastAttemptWasGameBlunder,
              lastAttemptEngineBusy: lastAttemptEngineBusy,
              lastRefutationSan: lastRefutationSan,
              replayPhase: replayPhase,
              replayPunishmentSan: replayPunishmentSan,
              hintStep: hintStep,
              hintSquare: hintSq,
              pvMode: pvMode,
              pvStepIndex: pvStepIndex,
              pvTotalSteps: pvTotalSteps,
              pvCurrentSan: pvCurrentSan,
              hasMorePuzzles: isJustSolved ? true : puzzles.length > 1,
              isLastSolved: isLastInSession,
              realizer: realizer,
              voiceStatus: voiceStatus,
              onSpeakExplanation: onSpeakExplanation,
              onReplayMistake: onReplayMistake,
              onHint: onHint,
              onShowSolution: onShowSolution,
              onTryAgain: onTryAgain,
              onOpenGame: onOpenGame,
              onToggleBestLine: onToggleBestLine,
              onToggleRefutationLine: onToggleRefutationLine,
              onPvPrev: onPvPrev,
              onPvNext: onPvNext,
              onNextPuzzle: onNextPuzzle,
            ),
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
              const SizedBox(height: 10),
              detailsPanel,
            ],
          );
        },
      );
    }

    if (isCompact) {
      return Container(
        key: const Key('mistake_puzzle_section'),
        child: content,
      );
    }

    return Container(
      key: const Key('mistake_puzzle_section'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: content,
    );
  }
}

class _PuzzleDetailsPanel extends StatelessWidget {
  const _PuzzleDetailsPanel({
    required this.puzzle,
    required this.status,
    required this.acceptedAlternateSan,
    required this.lastAttemptWasGameBlunder,
    required this.lastAttemptEngineBusy,
    required this.lastRefutationSan,
    required this.replayPhase,
    required this.replayPunishmentSan,
    required this.hintStep,
    required this.hintSquare,
    required this.pvMode,
    required this.pvStepIndex,
    required this.pvTotalSteps,
    required this.pvCurrentSan,
    required this.hasMorePuzzles,
    required this.isLastSolved,
    required this.realizer,
    required this.voiceStatus,
    required this.onSpeakExplanation,
    required this.onReplayMistake,
    required this.onHint,
    required this.onShowSolution,
    required this.onTryAgain,
    required this.onOpenGame,
    required this.onToggleBestLine,
    required this.onToggleRefutationLine,
    required this.onPvPrev,
    required this.onPvNext,
    required this.onNextPuzzle,
  });

  final MistakePuzzle puzzle;
  final _PuzzleStatus status;
  final String? acceptedAlternateSan;
  final bool lastAttemptWasGameBlunder;
  final bool lastAttemptEngineBusy;
  final String? lastRefutationSan;
  final _ReplayPhase replayPhase;
  final String? replayPunishmentSan;
  final int hintStep;
  final String? hintSquare;
  final _PvLineMode pvMode;
  final int pvStepIndex;
  final int pvTotalSteps;
  final String? pvCurrentSan;
  final bool hasMorePuzzles;
  final bool isLastSolved;
  final TemplateRealizer? realizer;
  final VoiceCoachStatus voiceStatus;
  final ValueChanged<String> onSpeakExplanation;
  final VoidCallback? onReplayMistake;
  final VoidCallback? onHint;
  final VoidCallback? onShowSolution;
  final VoidCallback? onTryAgain;
  final VoidCallback? onOpenGame;
  final VoidCallback? onToggleBestLine;
  final VoidCallback? onToggleRefutationLine;
  final VoidCallback onPvPrev;
  final VoidCallback onPvNext;
  final VoidCallback onNextPuzzle;

  String _incorrectBannerText() {
    if (lastAttemptWasGameBlunder) {
      if (lastRefutationSan != null && lastRefutationSan!.isNotEmpty) {
        return "That's the blunder you played (${puzzle.move.sanMove}) — $lastRefutationSan punishes it. Try a different idea.";
      }
      return "That's the blunder you played (${puzzle.move.sanMove}) — try a different idea.";
    }
    if (lastAttemptEngineBusy) {
      return 'Stockfish busy with background review — only the top move can be checked right now.';
    }
    if (lastRefutationSan != null && lastRefutationSan!.isNotEmpty) {
      return 'Not quite — $lastRefutationSan punishes that. Try again!';
    }
    return 'Not quite — try again!';
  }

  String _waitingBannerText(String? conceptualHint) {
    if (hintStep == 1 && conceptualHint != null) {
      return 'Hint 1/2: $conceptualHint';
    }
    if (hintStep >= 2 && hintSquare != null) {
      if (conceptualHint != null) {
        return 'Hint 2/2: Move the piece on ${hintSquare!.toUpperCase()}.';
      }
      return 'Hint: Move the piece on ${hintSquare!.toUpperCase()}.';
    }
    final side = puzzle.userColor.toLowerCase() == 'black' ? 'Black' : 'White';
    return 'Your turn as $side — find a better move than ${puzzle.move.sanMove}.';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final cls = MoveClassification.fromDbValue(puzzle.move.classification);
    final style = ClassificationStyle.of(cls);
    final moveNumber = (puzzle.move.ply + 1) ~/ 2;
    final sideToMoveLabel =
        puzzle.userColor.toLowerCase() == 'black' ? 'Black' : 'White';
    final openingPart = (puzzle.openingName != null &&
            puzzle.openingName!.trim().isNotEmpty)
        ? ' · ${puzzle.openingName!.trim()}'
        : '';
    final isSolvedOrRevealed = status == _PuzzleStatus.correct ||
        status == _PuzzleStatus.correctAlternate ||
        status == _PuzzleStatus.revealed;
    final bestLabel =
        puzzle.move.bestMoveSan ?? puzzle.move.bestMoveUci ?? 'best move';
    final conceptualHint = _conceptualHintForPuzzle(puzzle);
    final hasBestPv = _parsePvTokens(puzzle.move.bestPvUci).isNotEmpty ||
        (puzzle.move.bestMoveUci?.trim().length ?? 0) >= 4;
    final hasRefutationPv =
        _parsePvTokens(puzzle.move.refutationPvUci).isNotEmpty;

    final (bannerText, bgColor, borderColor, textColor, icon) =
        switch (replayPhase) {
      _ReplayPhase.blunder => (
          'In the game, you played ${puzzle.move.sanMove}...',
          palette.errorDarkBg.withValues(alpha: 0.65),
          style.color,
          palette.textPrimary,
          Icons.history_rounded,
        ),
      _ReplayPhase.punishment => (
          'Opponent punishes with ${replayPunishmentSan ?? 'best reply'}...',
          palette.errorDarkBg.withValues(alpha: 0.72),
          palette.errorRose,
          palette.errorText,
          Icons.bolt_rounded,
        ),
      _ReplayPhase.none => switch (status) {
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
              _incorrectBannerText(),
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
              _waitingBannerText(conceptualHint),
              palette.amberDarkBg.withValues(alpha: 0.5),
              palette.amber,
              palette.amberText,
              hintStep > 0
                  ? Icons.lightbulb_outline_rounded
                  : Icons.touch_app_rounded,
            ),
        },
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
        // Persistent 2-line header so side-to-move & played move never vanish.
        Column(
          key: const Key('puzzle_context_header'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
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
                    if (_isDueReviewPuzzle(puzzle)) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: const Key('puzzle_due_review_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: palette.sky.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: palette.sky.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          'Due Review · Streak ${puzzle.streak}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: palette.sky,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Move $moveNumber · $sideToMoveLabel to move',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'vs ${puzzle.opponentName}$openingPart',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: palette.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Played: ${puzzle.move.sanMove}',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: palette.errorText,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          label: bannerText,
          child: Container(
            key: const Key('puzzle_feedback_banner'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
        if (isSolvedOrRevealed && (hasBestPv || hasRefutationPv)) ...[
          const SizedBox(height: 8),
          _PostSolvePvBar(
            hasBestPv: hasBestPv,
            hasRefutationPv: hasRefutationPv,
            pvMode: pvMode,
            pvStepIndex: pvStepIndex,
            pvTotalSteps: pvTotalSteps,
            pvCurrentSan: pvCurrentSan,
            onToggleBestLine: onToggleBestLine,
            onToggleRefutationLine: onToggleRefutationLine,
            onPvPrev: onPvPrev,
            onPvNext: onPvNext,
          ),
        ],
        if (explanation != null) ...[
          const SizedBox(height: 8),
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
                    Expanded(
                      child: Text(
                        'Coach Explanation',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: palette.emeraldLight,
                        ),
                      ),
                    ),
                    Tooltip(
                      message: voiceStatus == VoiceCoachStatus.speaking
                          ? 'Stop Coach voice'
                          : 'Read Coach explanation aloud',
                      child: IconButton(
                        key: const Key('puzzle_speak_button'),
                        onPressed: () => onSpeakExplanation(explanation),
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        icon: (voiceStatus == VoiceCoachStatus.synthesizing ||
                                voiceStatus == VoiceCoachStatus.downloading ||
                                voiceStatus == VoiceCoachStatus.extracting)
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: palette.emeraldLight,
                                ),
                              )
                            : Icon(
                                voiceStatus == VoiceCoachStatus.speaking
                                    ? Icons.stop_circle_rounded
                                    : Icons.volume_up_rounded,
                                size: 19,
                                color: voiceStatus == VoiceCoachStatus.speaking
                                    ? palette.emeraldLight
                                    : palette.textMuted,
                              ),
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
        const SizedBox(height: 10),
        if (!isSolvedOrRevealed)
          Row(
            key: const Key('puzzle_action_dock'),
            children: [
              Expanded(
                child: _DockActionButton(
                  key: const Key('puzzle_replay_mistake_button'),
                  icon: Icons.history_rounded,
                  label: 'Replay',
                  foregroundColor: palette.textSecondary,
                  borderColor: palette.border,
                  onTap: status == _PuzzleStatus.checking
                      ? null
                      : onReplayMistake,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _DockActionButton(
                  key: const Key('puzzle_hint_button'),
                  icon: Icons.lightbulb_outline_rounded,
                  label: 'Hint',
                  foregroundColor: palette.amberLight,
                  borderColor: palette.amber.withValues(alpha: 0.5),
                  onTap: status == _PuzzleStatus.checking ? null : onHint,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _DockActionButton(
                  key: const Key('puzzle_show_solution_button'),
                  icon: Icons.visibility_outlined,
                  label: 'Solution',
                  foregroundColor: palette.textSecondary,
                  borderColor: palette.border,
                  onTap: status == _PuzzleStatus.checking
                      ? null
                      : onShowSolution,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _DockActionButton(
                  key: const Key('puzzle_next_button'),
                  icon: Icons.skip_next_rounded,
                  label: 'Skip',
                  foregroundColor: palette.textSubtle,
                  borderColor: palette.border,
                  onTap: hasMorePuzzles ? onNextPuzzle : null,
                ),
              ),
            ],
          )
        else
          Column(
            children: [
              Row(
                children: [
                  if (status == _PuzzleStatus.revealed) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('puzzle_try_again_button'),
                        onPressed: onTryAgain,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: palette.amberLight,
                          side: BorderSide(
                            color: palette.amber.withValues(alpha: 0.55),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text(
                          'Try Again',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('puzzle_next_button'),
                      onPressed: hasMorePuzzles ? onNextPuzzle : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.emerald,
                        foregroundColor: palette.background,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: Icon(
                        isLastSolved
                            ? Icons.done_all_rounded
                            : Icons.arrow_forward_rounded,
                        size: 18,
                      ),
                      label: Text(
                        isLastSolved ? 'Finish' : 'Next Puzzle',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('puzzle_open_game_button'),
                  onPressed: onOpenGame,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.emeraldLight,
                    side: BorderSide(
                      color: palette.emerald.withValues(alpha: 0.45),
                    ),
                    minimumSize: const Size(48, 44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text(
                    'Open Game →',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _DockActionButton extends StatelessWidget {
  const _DockActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.foregroundColor,
    required this.borderColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color foregroundColor;
  final Color borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final enabled = onTap != null;
    final effectiveFg = enabled ? foregroundColor : palette.disabled;
    final effectiveBorder =
        enabled ? borderColor : palette.border.withValues(alpha: 0.45);

    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: effectiveBorder),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: effectiveFg),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: effectiveFg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PostSolvePvBar extends StatelessWidget {
  const _PostSolvePvBar({
    required this.hasBestPv,
    required this.hasRefutationPv,
    required this.pvMode,
    required this.pvStepIndex,
    required this.pvTotalSteps,
    required this.pvCurrentSan,
    required this.onToggleBestLine,
    required this.onToggleRefutationLine,
    required this.onPvPrev,
    required this.onPvNext,
  });

  final bool hasBestPv;
  final bool hasRefutationPv;
  final _PvLineMode pvMode;
  final int pvStepIndex;
  final int pvTotalSteps;
  final String? pvCurrentSan;
  final VoidCallback? onToggleBestLine;
  final VoidCallback? onToggleRefutationLine;
  final VoidCallback onPvPrev;
  final VoidCallback onPvNext;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final maxStep = math.max(0, pvTotalSteps - 1);
    final isStepping = pvMode != _PvLineMode.none && maxStep > 0;

    return Container(
      key: const Key('puzzle_pv_controls'),
      padding: const EdgeInsets.all(8),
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
              if (hasBestPv)
                Expanded(
                  child: _PvModePill(
                    key: const Key('puzzle_pv_best_button'),
                    label: 'Best Line',
                    icon: Icons.auto_awesome_rounded,
                    selected: pvMode == _PvLineMode.bestLine,
                    accentColor: palette.emeraldLight,
                    onTap: onToggleBestLine,
                  ),
                ),
              if (hasBestPv && hasRefutationPv) const SizedBox(width: 6),
              if (hasRefutationPv)
                Expanded(
                  child: _PvModePill(
                    key: const Key('puzzle_pv_refutation_button'),
                    label: 'Why It Failed',
                    icon: Icons.warning_amber_rounded,
                    selected: pvMode == _PvLineMode.refutation,
                    accentColor: palette.errorRose,
                    onTap: onToggleRefutationLine,
                  ),
                ),
            ],
          ),
          if (isStepping) ...[
            const SizedBox(height: 6),
            Row(
              key: const Key('puzzle_pv_stepper'),
              children: [
                IconButton(
                  key: const Key('puzzle_pv_prev_button'),
                  onPressed: pvStepIndex > 0 ? onPvPrev : null,
                  icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Previous move',
                ),
                Expanded(
                  child: Text(
                    pvCurrentSan != null
                        ? 'Step $pvStepIndex/$maxStep · $pvCurrentSan'
                        : 'Start ($pvStepIndex/$maxStep)',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('puzzle_pv_next_button'),
                  onPressed: pvStepIndex < maxStep ? onPvNext : null,
                  icon: const Icon(Icons.chevron_right_rounded, size: 20),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Next move',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PvModePill extends StatelessWidget {
  const _PvModePill({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.16)
              : palette.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color:
                selected ? accentColor.withValues(alpha: 0.6) : palette.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? accentColor : palette.textSubtle,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? accentColor : palette.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
