import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/opening_catalog.dart';
import '../../domain/engine/chess_rules.dart';
import '../../domain/models/opening_models.dart';
import '../providers/app_providers.dart';
import '../providers/opening_providers.dart';
import '../providers/voice_coach_provider.dart';
import '../theme/app_palette.dart';
import '../widgets/review_board.dart';

/// Operating mode of [OpeningTrainerScreen].
enum OpeningTrainerMode {
  learn,
  drill,
}

enum _DrillFeedback {
  prompt,
  correct,
  wrong,
  hint,
  completed,
}

/// Interactive offline Opening Trainer supporting both **Learn** (guided
/// move-by-move walkthrough with arrows, explanations, and Piper Voice Coach)
/// and **Drill** (auto-playing opponent replies + memory validation).
class OpeningTrainerScreen extends ConsumerStatefulWidget {
  const OpeningTrainerScreen({
    super.key,
    required this.course,
    this.initialMode = OpeningTrainerMode.learn,
    this.initialLineIndex = 0,
  });

  final OpeningCourse course;
  final OpeningTrainerMode initialMode;
  final int initialLineIndex;

  @override
  ConsumerState<OpeningTrainerScreen> createState() =>
      _OpeningTrainerScreenState();
}

class _OpeningTrainerScreenState extends ConsumerState<OpeningTrainerScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _opponentMoveDelay = Duration(milliseconds: 350);
  static const Duration _autoPlayInterval = Duration(milliseconds: 1400);

  late OpeningTrainerMode _mode;
  late int _lineIndex;

  // Learn mode state
  int _learnStepIndex = 0;
  bool _isAutoPlaying = false;
  Timer? _autoPlayTimer;
  final Set<String> _savedLearnedLineIds = <String>{};

  // Drill mode state
  int _drillStepIndex = 0;
  String _drillFen = OpeningCatalog.startingFen;
  String? _drillLastMoveUci;
  _DrillFeedback _drillFeedback = _DrillFeedback.prompt;
  String? _drillStatusMessage;
  int _drillCorrectMoves = 0;
  int _drillTotalAttempts = 0;
  bool _drillShowHint = false;
  Timer? _opponentTimer;
  bool _isDraggingBoard = false;

  late final AnimationController _shakeController;
  VoiceCoachController? _voiceController;
  String? _lastAutoSpokenKey;

  String? _cachedLegalMovesFen;
  Map<String, Set<String>> _cachedLegalMoves = const <String, Set<String>>{};

  OpeningLine get _activeLine =>
      widget.course.lines[_lineIndex.clamp(0, widget.course.lines.length - 1)];

  String get _progressUsername =>
      resolveOpeningProgressUsername(ref.read(activeUsernameProvider));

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
    _mode = widget.initialMode;
    _lineIndex =
        widget.initialLineIndex.clamp(0, math.max(0, widget.course.lines.length - 1));
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _voiceController = ref.read(voiceCoachProvider.notifier);

    if (_mode == OpeningTrainerMode.drill) {
      _resetDrillState(scheduleOpponent: true);
    } else {
      _checkAndSaveLearnCompletion();
    }
  }

  @override
  void dispose() {
    _cancelTimers();
    _shakeController.dispose();
    unawaited(_voiceController?.stop());
    super.dispose();
  }

  void _cancelTimers() {
    _autoPlayTimer?.cancel();
    _autoPlayTimer = null;
    _opponentTimer?.cancel();
    _opponentTimer = null;
  }

  void _selectLine(int index) {
    if (index == _lineIndex ||
        index < 0 ||
        index >= widget.course.lines.length) {
      return;
    }
    _cancelTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _lineIndex = index;
      _learnStepIndex = 0;
      _isAutoPlaying = false;
    });
    if (_mode == OpeningTrainerMode.drill) {
      _resetDrillState(scheduleOpponent: true);
    } else {
      _checkAndSaveLearnCompletion();
    }
  }

  void _setMode(OpeningTrainerMode nextMode) {
    if (nextMode == _mode) return;
    _cancelTimers();
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _mode = nextMode;
      _isAutoPlaying = false;
    });
    if (nextMode == OpeningTrainerMode.drill) {
      _resetDrillState(scheduleOpponent: true);
    } else {
      _checkAndSaveLearnCompletion();
    }
  }

  // ---------------------------------------------------------------------------
  // Learn Mode
  // ---------------------------------------------------------------------------

  void _goToLearnStep(int nextIndex) {
    final steps = _activeLine.steps;
    if (steps.isEmpty) return;
    final clamped = nextIndex.clamp(0, steps.length - 1);
    if (clamped == _learnStepIndex) return;
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    setState(() {
      _learnStepIndex = clamped;
    });
    _checkAndSaveLearnCompletion();
  }

  void _toggleAutoPlay() {
    unawaited(HapticFeedback.selectionClick());
    if (_isAutoPlaying) {
      _autoPlayTimer?.cancel();
      _autoPlayTimer = null;
      setState(() => _isAutoPlaying = false);
      return;
    }

    final steps = _activeLine.steps;
    if (steps.isEmpty) return;
    if (_learnStepIndex >= steps.length - 1) {
      setState(() => _learnStepIndex = 0);
    }

    setState(() => _isAutoPlaying = true);
    _autoPlayTimer = Timer.periodic(_autoPlayInterval, (timer) {
      if (!mounted || !_isAutoPlaying) {
        timer.cancel();
        return;
      }
      if (_learnStepIndex < _activeLine.steps.length - 1) {
        setState(() => _learnStepIndex++);
        _checkAndSaveLearnCompletion();
      } else {
        timer.cancel();
        setState(() => _isAutoPlaying = false);
      }
    });
  }

  void _checkAndSaveLearnCompletion() {
    final line = _activeLine;
    if (line.steps.isEmpty) return;
    if (_learnStepIndex >= line.steps.length - 1 &&
        !_savedLearnedLineIds.contains(line.id)) {
      _savedLearnedLineIds.add(line.id);
      unawaited(
        ref.read(appDatabaseProvider).recordOpeningPractice(
              username: _progressUsername,
              lineId: line.id,
              completedSteps: line.steps.length,
              totalSteps: line.steps.length,
              drillCleared: false,
              accuracy: 0.0,
            ),
      );
    }
  }

  void _handleSpeak(String text, VoiceCoachState voiceState) {
    final controller = ref.read(voiceCoachProvider.notifier);
    if (voiceState.isActiveSpeech) {
      unawaited(controller.stop());
    } else if (!voiceState.isInstalled && !voiceState.isBusyDownload) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text(
              'Download Piper Voice (~83 MB) to hear Coach explanations.',
            ),
            action: SnackBarAction(
              label: 'Download',
              onPressed: () => unawaited(controller.downloadVoice()),
            ),
          ),
        );
    } else {
      unawaited(controller.speak(text));
    }
  }

  // ---------------------------------------------------------------------------
  // Drill Mode
  // ---------------------------------------------------------------------------

  void _resetDrillState({required bool scheduleOpponent}) {
    _opponentTimer?.cancel();
    _opponentTimer = null;
    unawaited(_voiceController?.stop());
    _lastAutoSpokenKey = null;
    final steps = _activeLine.steps;
    _drillStepIndex = 0;
    _drillFen = OpeningCatalog.startingFen;
    _drillLastMoveUci = null;
    _drillFeedback = _DrillFeedback.prompt;
    _drillStatusMessage = null;
    _drillCorrectMoves = 0;
    _drillTotalAttempts = 0;
    _drillShowHint = false;
    _isDraggingBoard = false;

    if (scheduleOpponent && steps.isNotEmpty && !steps.first.isUserMove) {
      _scheduleOpponentAutoMove();
    }
  }

  void _scheduleOpponentAutoMove() {
    _opponentTimer?.cancel();
    _opponentTimer = Timer(_opponentMoveDelay, () {
      if (!mounted || _mode != OpeningTrainerMode.drill) return;
      final steps = _activeLine.steps;
      if (_drillStepIndex >= steps.length) {
        _completeDrill();
        return;
      }
      final oppStep = steps[_drillStepIndex];
      if (oppStep.isUserMove) return;

      final nextIndex = _drillStepIndex + 1;
      setState(() {
        _drillFen = oppStep.fenAfter;
        _drillLastMoveUci = oppStep.uci;
        _drillStepIndex = nextIndex;
        _drillShowHint = false;
        if (nextIndex < steps.length) {
          _drillFeedback = _DrillFeedback.prompt;
          _drillStatusMessage = null;
        }
      });

      if (nextIndex >= steps.length) {
        _completeDrill();
      } else if (!steps[nextIndex].isUserMove) {
        _scheduleOpponentAutoMove();
      }
    });
  }

  void _handleDrillMovePlayed(String playedUci) {
    if (_mode != OpeningTrainerMode.drill) return;
    final steps = _activeLine.steps;
    if (_drillStepIndex >= steps.length) return;

    final expected = steps[_drillStepIndex];
    if (!expected.isUserMove) return;

    final actual = playedUci.trim().toLowerCase();
    final target = expected.uci.trim().toLowerCase();

    if (actual == target) {
      unawaited(HapticFeedback.mediumImpact());
      final nextIndex = _drillStepIndex + 1;
      setState(() {
        _drillTotalAttempts++;
        _drillCorrectMoves++;
        _drillFen = expected.fenAfter;
        _drillLastMoveUci = expected.uci;
        _drillStepIndex = nextIndex;
        _drillShowHint = false;
        _drillFeedback = _DrillFeedback.correct;
        _drillStatusMessage = 'Spot on! ${expected.moveLabel} — ${expected.idea}';
        _isDraggingBoard = false;
      });

      if (nextIndex >= steps.length) {
        _completeDrill();
      } else if (!steps[nextIndex].isUserMove) {
        _scheduleOpponentAutoMove();
      }
    } else {
      unawaited(HapticFeedback.lightImpact());
      _shakeController.forward(from: 0.0);
      setState(() {
        _drillTotalAttempts++;
        _drillFeedback = _DrillFeedback.wrong;
        _drillStatusMessage =
            'Try again — find the ${widget.course.name} move for move ${expected.moveNumber}.';
        _isDraggingBoard = false;
      });
    }
  }

  void _triggerDrillHint() {
    if (_mode != OpeningTrainerMode.drill) return;
    final steps = _activeLine.steps;
    if (_drillStepIndex >= steps.length) return;
    final expected = steps[_drillStepIndex];
    if (!expected.isUserMove) return;

    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _drillShowHint = true;
      _drillFeedback = _DrillFeedback.hint;
      _drillStatusMessage =
          'Hint: Play ${expected.moveLabel} (${expected.fromSquare} → ${expected.toSquare}).';
    });
  }

  void _completeDrill() {
    final line = _activeLine;
    final accuracy = _drillTotalAttempts > 0
        ? (_drillCorrectMoves / _drillTotalAttempts) * 100.0
        : 100.0;
    final roundedAcc = accuracy.round();

    setState(() {
      _drillFeedback = _DrillFeedback.completed;
      _drillShowHint = false;
      _drillStatusMessage =
          'Line cleared with $roundedAcc% accuracy! Great recall.';
    });

    unawaited(
      ref.read(appDatabaseProvider).recordOpeningPractice(
            username: _progressUsername,
            lineId: line.id,
            completedSteps: line.steps.length,
            totalSteps: line.steps.length,
            drillCleared: true,
            accuracy: accuracy,
            isDrillAttempt: true,
          ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final voiceState = ref.watch(voiceCoachProvider);
    final voiceController = ref.read(voiceCoachProvider.notifier);
    _voiceController = voiceController;
    final progressMap =
        ref.watch(openingProgressProvider).valueOrNull ??
            const <String, OpeningProgressData>{};
    final line = _activeLine;
    final steps = line.steps;
    final isLearn = _mode == OpeningTrainerMode.learn;

    final OpeningStep? currentLearnStep =
        steps.isNotEmpty ? steps[_learnStepIndex.clamp(0, steps.length - 1)] : null;
    final OpeningStep? currentDrillStep =
        _drillStepIndex < steps.length ? steps[_drillStepIndex] : null;

    if (voiceState.autoSpeak && voiceState.isInstalled) {
      if (isLearn && currentLearnStep != null) {
        final textToSpeak = currentLearnStep.idea.trim();
        if (textToSpeak.isNotEmpty) {
          final autoSpeakKey = 'learn:${line.id}:$_learnStepIndex';
          if (_lastAutoSpokenKey != autoSpeakKey) {
            _lastAutoSpokenKey = autoSpeakKey;
            final nextStepIdea = (_learnStepIndex + 1 < steps.length)
                ? steps[_learnStepIndex + 1].idea.trim()
                : '';
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _mode != OpeningTrainerMode.learn) return;
              unawaited(
                voiceController.speak(textToSpeak, toggleIfSame: false),
              );
              if (nextStepIdea.isNotEmpty) {
                voiceController.prefetch(nextStepIdea);
              }
            });
          }
        }
      } else if (!isLearn &&
          (_drillFeedback == _DrillFeedback.hint ||
              _drillFeedback == _DrillFeedback.wrong ||
              _drillFeedback == _DrillFeedback.completed)) {
        final textToSpeak = _drillStatusMessage?.trim() ?? '';
        if (textToSpeak.isNotEmpty) {
          final autoSpeakKey =
              'drill:${line.id}:$_drillStepIndex:${_drillFeedback.name}:$_drillTotalAttempts:$textToSpeak';
          if (_lastAutoSpokenKey != autoSpeakKey) {
            _lastAutoSpokenKey = autoSpeakKey;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _mode != OpeningTrainerMode.drill) return;
              unawaited(
                voiceController.speak(textToSpeak, toggleIfSame: false),
              );
            });
          }
        }
      }
    }

    final boardFen = isLearn
        ? (currentLearnStep?.fenAfter ?? OpeningCatalog.startingFen)
        : _drillFen;
    final lastMoveUci = isLearn ? currentLearnStep?.uci : _drillLastMoveUci;
    final bestArrowUci = isLearn
        ? currentLearnStep?.uci
        : (_drillShowHint && currentDrillStep != null
            ? currentDrillStep.uci
            : null);
    final hintSquare = (!isLearn && _drillShowHint && currentDrillStep != null)
        ? currentDrillStep.fromSquare
        : null;
    final isDrillInteractive = !isLearn &&
        _drillFeedback != _DrillFeedback.completed &&
        currentDrillStep != null &&
        currentDrillStep.isUserMove;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.course.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
            Text(
              'Playing as ${widget.course.isWhite ? 'White' : 'Black'}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: palette.textMuted,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: _ModeSegmentedSwitch(
                mode: _mode,
                onSelect: _setMode,
              ),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1020),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 760;
              final isCompact = constraints.maxWidth < 600;
              final panelWidth = constraints.maxWidth >= 900 ? 360.0 : 320.0;
              final maxBoardByWidth = constraints.maxWidth - panelWidth - 56.0;
              final maxBoardByHeight = constraints.maxHeight - 110.0;
              final boardSize = isWide
                  ? math.min(
                      440.0,
                      math.max(260.0, math.min(maxBoardByWidth, maxBoardByHeight)),
                    )
                  : math.min(
                      constraints.maxWidth - 24,
                      math.max(260.0, constraints.maxHeight * 0.50),
                    );

              final lineSelector = _LineSelectorStrip(
                lines: widget.course.lines,
                activeIndex: _lineIndex,
                progressMap: progressMap,
                onSelect: _selectLine,
              );

              final movePills = _MovePillsStrip(
                steps: steps,
                isLearn: isLearn,
                activeStepIndex: isLearn
                    ? _learnStepIndex
                    : (_drillStepIndex - 1).clamp(-1, steps.length - 1),
                revealedUpTo: isLearn ? steps.length : _drillStepIndex,
                onTapStep: isLearn ? _goToLearnStep : null,
              );

              final boardWidget = Listener(
                onPointerDown: isDrillInteractive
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
                child: ReviewBoard(
                  key: const Key('opening_trainer_board'),
                  size: boardSize,
                  fen: boardFen,
                  whiteAtBottom: widget.course.isWhite,
                  lastMoveUci: lastMoveUci,
                  bestMoveUci: bestArrowUci,
                  hintSquare: hintSquare,
                  interactive: isDrillInteractive,
                  validMoves: isDrillInteractive
                      ? _legalMovesFor(boardFen)
                      : const <String, Set<String>>{},
                  onMovePlayed:
                      isDrillInteractive ? _handleDrillMovePlayed : null,
                ),
              );

              final panelWidget = isLearn
                  ? _LearnCoachPanel(
                      line: line,
                      stepIndex: _learnStepIndex,
                      step: currentLearnStep,
                      isAutoPlaying: _isAutoPlaying,
                      voiceState: voiceState,
                      onSpeak: currentLearnStep == null
                          ? null
                          : () => _handleSpeak(
                                '${currentLearnStep.moveLabel}. ${currentLearnStep.idea}',
                                voiceState,
                              ),
                      onPrev: _learnStepIndex > 0
                          ? () {
                              if (_isAutoPlaying) _toggleAutoPlay();
                              _goToLearnStep(_learnStepIndex - 1);
                            }
                          : null,
                      onNext: _learnStepIndex < steps.length - 1
                          ? () {
                              if (_isAutoPlaying) _toggleAutoPlay();
                              _goToLearnStep(_learnStepIndex + 1);
                            }
                          : null,
                      onToggleAutoPlay: _toggleAutoPlay,
                      onStartDrill: () => _setMode(OpeningTrainerMode.drill),
                    )
                  : AnimatedBuilder(
                      animation: _shakeController,
                      builder: (context, child) {
                        final offset = math.sin(_shakeController.value * math.pi * 4) *
                            (1.0 - _shakeController.value) *
                            8.0;
                        return Transform.translate(
                          offset: Offset(offset, 0),
                          child: child,
                        );
                      },
                      child: _DrillStatusPanel(
                        course: widget.course,
                        line: line,
                        stepIndex: _drillStepIndex,
                        currentStep: currentDrillStep,
                        feedback: _drillFeedback,
                        statusMessage: _drillStatusMessage,
                        correctMoves: _drillCorrectMoves,
                        totalAttempts: _drillTotalAttempts,
                        onHint: isDrillInteractive ? _triggerDrillHint : null,
                        onRestart: () {
                          unawaited(HapticFeedback.selectionClick());
                          setState(() => _resetDrillState(scheduleOpponent: true));
                        },
                        onSwitchToLearn: () =>
                            _setMode(OpeningTrainerMode.learn),
                      ),
                    );

              if (isWide) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      lineSelector,
                      const SizedBox(height: 14),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            boardWidget,
                            const SizedBox(width: 24),
                            SizedBox(
                              width: panelWidth,
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    movePills,
                                    const SizedBox(height: 12),
                                    panelWidget,
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView(
                physics: _isDraggingBoard
                    ? const NeverScrollableScrollPhysics()
                    : null,
                padding: EdgeInsets.fromLTRB(
                  isCompact ? 12 : 16,
                  10,
                  isCompact ? 12 : 16,
                  20,
                ),
                children: [
                  lineSelector,
                  const SizedBox(height: 8),
                  movePills,
                  const SizedBox(height: 10),
                  Center(child: boardWidget),
                  const SizedBox(height: 12),
                  panelWidget,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ModeSegmentedSwitch extends StatelessWidget {
  const _ModeSegmentedSwitch({
    required this.mode,
    required this.onSelect,
  });

  final OpeningTrainerMode mode;
  final ValueChanged<OpeningTrainerMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeChip(
            key: const Key('trainer_mode_learn'),
            label: 'Learn',
            selected: mode == OpeningTrainerMode.learn,
            onTap: () => onSelect(OpeningTrainerMode.learn),
          ),
          _ModeChip(
            key: const Key('trainer_mode_drill'),
            label: 'Drill',
            selected: mode == OpeningTrainerMode.drill,
            onTap: () => onSelect(OpeningTrainerMode.drill),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? palette.emerald.withValues(alpha: 0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: selected ? palette.emeraldLight : palette.textMuted,
          ),
        ),
      ),
    );
  }
}

class _LineSelectorStrip extends StatelessWidget {
  const _LineSelectorStrip({
    required this.lines,
    required this.activeIndex,
    required this.progressMap,
    required this.onSelect,
  });

  final List<OpeningLine> lines;
  final int activeIndex;
  final Map<String, OpeningProgressData> progressMap;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Builder(
              builder: (context) {
                final line = lines[i];
                final isSelected = i == activeIndex;
                final isCleared = (progressMap[line.id]?.drillClears ?? 0) > 0;
                return Material(
                  color: isSelected
                      ? palette.emerald.withValues(alpha: 0.18)
                      : palette.surface,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    key: Key('trainer_line_chip_${line.id}'),
                    onTap: () => onSelect(i),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isSelected
                              ? palette.emerald.withValues(alpha: 0.6)
                              : palette.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isCleared) ...[
                            Icon(
                              Icons.check_circle_rounded,
                              size: 14,
                              color: palette.emeraldLight,
                            ),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            line.name,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isSelected
                                  ? palette.emeraldLight
                                  : palette.textSubtle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _MovePillsStrip extends StatelessWidget {
  const _MovePillsStrip({
    required this.steps,
    required this.isLearn,
    required this.activeStepIndex,
    required this.revealedUpTo,
    this.onTapStep,
  });

  final List<OpeningStep> steps;
  final bool isLearn;
  final int activeStepIndex;
  final int revealedUpTo;
  final ValueChanged<int>? onTapStep;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            Builder(
              builder: (context) {
                final step = steps[i];
                final isActive = i == activeStepIndex;
                final isHidden = !isLearn && i >= revealedUpTo;
                return InkWell(
                  onTap: onTapStep != null ? () => onTapStep!(i) : null,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 32),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: isActive
                          ? palette.emerald.withValues(alpha: 0.2)
                          : palette.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isActive ? palette.emerald : palette.border,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      isHidden ? '?' : step.moveLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        color: isActive
                            ? palette.emeraldLight
                            : (isHidden
                                ? palette.textMuted
                                : palette.textSubtle),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _LearnCoachPanel extends StatelessWidget {
  const _LearnCoachPanel({
    required this.line,
    required this.stepIndex,
    required this.step,
    required this.isAutoPlaying,
    required this.voiceState,
    required this.onSpeak,
    required this.onPrev,
    required this.onNext,
    required this.onToggleAutoPlay,
    required this.onStartDrill,
  });

  final OpeningLine line;
  final int stepIndex;
  final OpeningStep? step;
  final bool isAutoPlaying;
  final VoiceCoachState voiceState;
  final VoidCallback? onSpeak;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback onToggleAutoPlay;
  final VoidCallback onStartDrill;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final total = line.steps.length;
    final isAtEnd = total > 0 && stepIndex >= total - 1;
    final isSpeaking = voiceState.isActiveSpeech;

    return Container(
      key: const Key('trainer_learn_panel'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (step != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: palette.emerald.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: palette.emerald.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    step!.moveLabel,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w800,
                      color: palette.emeraldLight,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Step ${stepIndex + 1} / $total',
                  key: const Key('trainer_step_counter'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (onSpeak != null)
                Material(
                  color: isSpeaking
                      ? palette.emerald.withValues(alpha: 0.2)
                      : palette.surfaceDeep,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    key: const Key('trainer_voice_btn'),
                    onTap: onSpeak,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSpeaking ? palette.emerald : palette.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isSpeaking
                                ? Icons.stop_rounded
                                : Icons.volume_up_rounded,
                            size: 16,
                            color: isSpeaking
                                ? palette.emeraldLight
                                : palette.textSubtle,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isSpeaking ? 'Stop' : 'Listen',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isSpeaking
                                  ? palette.emeraldLight
                                  : palette.textSubtle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            step?.idea ?? line.description,
            key: const Key('trainer_coach_idea'),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('trainer_prev_btn'),
                  onPressed: onPrev,
                  icon: const Icon(Icons.chevron_left_rounded, size: 18),
                  label: const Text('Prev'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: palette.textSubtle,
                    side: BorderSide(color: palette.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('trainer_autoplay_btn'),
                  onPressed: onToggleAutoPlay,
                  icon: Icon(
                    isAutoPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 18,
                  ),
                  label: Text(isAutoPlaying ? 'Pause' : 'Play'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: isAutoPlaying
                        ? palette.emeraldLight
                        : palette.textSubtle,
                    side: BorderSide(
                      color: isAutoPlaying ? palette.emerald : palette.border,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: isAtEnd
                    ? FilledButton.icon(
                        key: const Key('trainer_start_drill_btn'),
                        onPressed: onStartDrill,
                        icon: const Icon(Icons.track_changes_rounded, size: 16),
                        label: const Text('Drill'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          backgroundColor: palette.amber,
                          foregroundColor: palette.background,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                      )
                    : FilledButton.icon(
                        key: const Key('trainer_next_btn'),
                        onPressed: onNext,
                        icon: const Icon(Icons.chevron_right_rounded, size: 18),
                        label: const Text('Next'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          backgroundColor: palette.emerald,
                          foregroundColor: const Color(0xFF022C22),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DrillStatusPanel extends StatelessWidget {
  const _DrillStatusPanel({
    required this.course,
    required this.line,
    required this.stepIndex,
    required this.currentStep,
    required this.feedback,
    required this.statusMessage,
    required this.correctMoves,
    required this.totalAttempts,
    required this.onHint,
    required this.onRestart,
    required this.onSwitchToLearn,
  });

  final OpeningCourse course;
  final OpeningLine line;
  final int stepIndex;
  final OpeningStep? currentStep;
  final _DrillFeedback feedback;
  final String? statusMessage;
  final int correctMoves;
  final int totalAttempts;
  final VoidCallback? onHint;
  final VoidCallback onRestart;
  final VoidCallback onSwitchToLearn;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final sideLabel = course.isWhite ? 'White' : 'Black';

    final Color bannerBg;
    final Color bannerBorder;
    final Color bannerFg;
    final IconData bannerIcon;
    final String bannerText;

    switch (feedback) {
      case _DrillFeedback.completed:
        bannerBg = palette.emerald.withValues(alpha: 0.18);
        bannerBorder = palette.emerald.withValues(alpha: 0.55);
        bannerFg = palette.emeraldLight;
        bannerIcon = Icons.check_circle_rounded;
        bannerText = statusMessage ?? 'Line cleared! Great memory.';
      case _DrillFeedback.correct:
        bannerBg = palette.emerald.withValues(alpha: 0.16);
        bannerBorder = palette.emerald.withValues(alpha: 0.5);
        bannerFg = palette.emeraldLight;
        bannerIcon = Icons.check_rounded;
        bannerText = statusMessage ?? 'Spot on!';
      case _DrillFeedback.wrong:
        bannerBg = palette.errorRose.withValues(alpha: 0.16);
        bannerBorder = palette.errorRose.withValues(alpha: 0.5);
        bannerFg = palette.errorText;
        bannerIcon = Icons.close_rounded;
        bannerText = statusMessage ?? 'Try again!';
      case _DrillFeedback.hint:
        bannerBg = palette.amber.withValues(alpha: 0.16);
        bannerBorder = palette.amber.withValues(alpha: 0.5);
        bannerFg = palette.amberText;
        bannerIcon = Icons.lightbulb_outline_rounded;
        bannerText = statusMessage ?? 'Follow the green arrow on the board.';
      case _DrillFeedback.prompt:
        bannerBg = palette.amber.withValues(alpha: 0.14);
        bannerBorder = palette.amber.withValues(alpha: 0.45);
        bannerFg = palette.amberText;
        bannerIcon = Icons.track_changes_rounded;
        if (currentStep != null && !currentStep!.isUserMove) {
          bannerText = 'Opponent is replying...';
        } else {
          final moveNum = currentStep?.moveNumber ?? 1;
          bannerText =
              'Your turn as $sideLabel — play move $moveNum from memory!';
        }
    }

    final accuracyPct = totalAttempts > 0
        ? ((correctMoves / totalAttempts) * 100).round()
        : 100;

    return Container(
      key: const Key('trainer_drill_panel'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Memory Drill · ${math.min(stepIndex, line.steps.length)} / ${line.steps.length}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (totalAttempts > 0) ...[
                const SizedBox(width: 8),
                Text(
                  'Acc: $accuracyPct%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: palette.emeraldLight,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Container(
            key: const Key('trainer_drill_banner'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: bannerBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: bannerBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(bannerIcon, size: 17, color: bannerFg),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bannerText,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                      color: bannerFg,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (feedback != _DrillFeedback.completed) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('trainer_drill_hint_btn'),
                    onPressed: onHint,
                    icon: Icon(
                      Icons.lightbulb_outline_rounded,
                      size: 16,
                      color: palette.amberLight,
                    ),
                    label: Text(
                      'Hint',
                      style: TextStyle(color: palette.amberText),
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      side: BorderSide(
                        color: palette.amber.withValues(alpha: 0.45),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('trainer_drill_restart_btn'),
                  onPressed: onRestart,
                  icon: const Icon(Icons.replay_rounded, size: 16),
                  label: Text(
                    feedback == _DrillFeedback.completed
                        ? 'Drill Again'
                        : 'Restart',
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: palette.textSubtle,
                    side: BorderSide(color: palette.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                ),
              ),
              if (feedback == _DrillFeedback.completed) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onSwitchToLearn,
                    icon: const Icon(Icons.menu_book_rounded, size: 16),
                    label: const Text('Review'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: palette.emerald,
                      foregroundColor: const Color(0xFF022C22),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
