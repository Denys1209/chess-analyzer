import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/db/app_database.dart';
import '../../domain/models/move_classification.dart';
import '../theme/app_palette.dart';
import 'classification_style.dart';

/// Ordered list of active move classifications displayed in the overview table.
const List<MoveClassification> kOverviewClassifications = <MoveClassification>[
  MoveClassification.great,
  MoveClassification.best,
  MoveClassification.excellent,
  MoveClassification.good,
  MoveClassification.book,
  MoveClassification.inaccuracy,
  MoveClassification.mistake,
  MoveClassification.miss,
  MoveClassification.blunder,
];

/// Performance summary for a single game phase (Opening, Middlegame, Endgame).
class PhaseOverview {
  const PhaseOverview({
    required this.label,
    required this.whiteRatingBadge,
    required this.blackRatingBadge,
  });

  final String label;
  final MoveClassification? whiteRatingBadge;
  final MoveClassification? blackRatingBadge;
}

/// Aggregated statistics powering [GameReviewOverviewSheet].
class GameReviewSummary {
  const GameReviewSummary({
    required this.whiteCounts,
    required this.blackCounts,
    required this.whiteAccuracy,
    required this.blackAccuracy,
    required this.whiteGameRating,
    required this.blackGameRating,
    required this.phases,
  });

  final Map<MoveClassification, int> whiteCounts;
  final Map<MoveClassification, int> blackCounts;
  final double whiteAccuracy;
  final double blackAccuracy;
  final int whiteGameRating;
  final int blackGameRating;
  final List<PhaseOverview> phases;

  /// Computes a deterministic [GameReviewSummary] from [game] and its [moves].
  factory GameReviewSummary.fromGameAndMoves({
    required Game game,
    required List<Move> moves,
  }) {
    final whiteCounts = <MoveClassification, int>{
      for (final c in kOverviewClassifications) c: 0,
    };
    final blackCounts = <MoveClassification, int>{
      for (final c in kOverviewClassifications) c: 0,
    };

    final openingWhite = <double>[];
    final openingBlack = <double>[];
    final middlegameWhite = <double>[];
    final middlegameBlack = <double>[];
    final endgameWhite = <double>[];
    final endgameBlack = <double>[];

    for (final move in moves) {
      final cls = MoveClassification.fromDbValue(move.classification);
      final isWhite = move.ply.isOdd;
      if (isWhite) {
        whiteCounts[cls] = (whiteCounts[cls] ?? 0) + 1;
      } else {
        blackCounts[cls] = (blackCounts[cls] ?? 0) + 1;
      }

      if (move.ply <= 20) {
        (isWhite ? openingWhite : openingBlack).add(move.moveAccuracy);
      } else if (move.ply <= 50) {
        (isWhite ? middlegameWhite : middlegameBlack).add(move.moveAccuracy);
      } else {
        (isWhite ? endgameWhite : endgameBlack).add(move.moveAccuracy);
      }
    }

    final whiteAcc = (game.whiteAccuracy ?? _mean(openingWhite + middlegameWhite + endgameWhite))
        .clamp(0.0, 100.0)
        .toDouble();
    final blackAcc = (game.blackAccuracy ?? _mean(openingBlack + middlegameBlack + endgameBlack))
        .clamp(0.0, 100.0)
        .toDouble();

    final phases = <PhaseOverview>[
      if (openingWhite.isNotEmpty || openingBlack.isNotEmpty)
        PhaseOverview(
          label: 'Opening',
          whiteRatingBadge: _phaseBadge(openingWhite),
          blackRatingBadge: _phaseBadge(openingBlack),
        ),
      if (middlegameWhite.isNotEmpty || middlegameBlack.isNotEmpty)
        PhaseOverview(
          label: 'Middlegame',
          whiteRatingBadge: _phaseBadge(middlegameWhite),
          blackRatingBadge: _phaseBadge(middlegameBlack),
        ),
      if (endgameWhite.isNotEmpty || endgameBlack.isNotEmpty)
        PhaseOverview(
          label: 'Endgame',
          whiteRatingBadge: _phaseBadge(endgameWhite),
          blackRatingBadge: _phaseBadge(endgameBlack),
        ),
    ];

    return GameReviewSummary(
      whiteCounts: whiteCounts,
      blackCounts: blackCounts,
      whiteAccuracy: whiteAcc,
      blackAccuracy: blackAcc,
      whiteGameRating: estimateGameRating(
        baseRating: game.whiteRating,
        accuracy: whiteAcc,
      ),
      blackGameRating: estimateGameRating(
        baseRating: game.blackRating,
        accuracy: blackAcc,
      ),
      phases: phases,
    );
  }

  /// Estimates a Chess.com-style performance rating rounded to the nearest 50
  /// from the player's rating and accuracy percentage.
  static int estimateGameRating({
    required int baseRating,
    required double accuracy,
  }) {
    final anchor = baseRating > 0 ? baseRating : 1200;
    final raw = anchor + ((accuracy - 75.0) * 14.0);
    final rounded = (raw / 50.0).round() * 50;
    return rounded.clamp(400, 3200);
  }

  static double _mean(List<double> values) {
    if (values.isEmpty) return 100.0;
    final sum = values.fold<double>(0.0, (a, b) => a + b);
    return sum / values.length;
  }

  static MoveClassification? _phaseBadge(List<double> accuracies) {
    if (accuracies.isEmpty) return null;
    final avg = _mean(accuracies);
    if (avg >= 92.0) return MoveClassification.great;
    if (avg >= 84.0) return MoveClassification.best;
    if (avg >= 72.0) return MoveClassification.excellent;
    if (avg >= 62.0) return MoveClassification.good;
    if (avg >= 50.0) return MoveClassification.inaccuracy;
    if (avg >= 38.0) return MoveClassification.mistake;
    return MoveClassification.blunder;
  }
}

/// Presents the full [GameReviewOverviewSheet] as a modal bottom sheet.
Future<void> showGameReviewOverviewSheet(
  BuildContext context, {
  required Game game,
  required List<Move> moves,
  VoidCallback? onStartReview,
  ValueChanged<int>? onJumpToPly,
}) {
  final palette = AppPalette.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      return GameReviewOverviewSheet(
        game: game,
        moves: moves,
        onStartReview: () {
          Navigator.of(sheetContext).pop();
          onStartReview?.call();
        },
        onJumpToPly: onJumpToPly == null
            ? null
            : (ply) {
                Navigator.of(sheetContext).pop();
                onJumpToPly(ply);
              },
      );
    },
  );
}

/// Chess.com-inspired Game Review overview sheet showing per-classification
/// counts for White and Black, estimated Game Rating pills, phase badges
/// (Opening / Middlegame / Endgame), interactive jump targets, and primary
/// "Start Review" / "Review Key Moments" actions.
class GameReviewOverviewSheet extends StatefulWidget {
  const GameReviewOverviewSheet({
    super.key,
    required this.game,
    required this.moves,
    required this.onStartReview,
    this.onJumpToPly,
  });

  final Game game;
  final List<Move> moves;
  final VoidCallback onStartReview;

  /// Optional callback invoked when the user taps a classification row, phase
  /// row, or the "Review Key Moments" CTA to jump directly to a target ply.
  final ValueChanged<int>? onJumpToPly;

  @override
  State<GameReviewOverviewSheet> createState() =>
      _GameReviewOverviewSheetState();
}

class _GameReviewOverviewSheetState extends State<GameReviewOverviewSheet> {
  bool _expanded = true;

  int? _firstPlyForClassification(
    MoveClassification cls, {
    bool? isWhite,
  }) {
    for (final move in widget.moves) {
      if (isWhite != null && move.ply.isOdd != isWhite) continue;
      if (MoveClassification.fromDbValue(move.classification) == cls) {
        return move.ply;
      }
    }
    return null;
  }

  int? _firstPlyForPhase(String label) {
    for (final move in widget.moves) {
      final matches = switch (label) {
        'Opening' => move.ply <= 20,
        'Middlegame' => move.ply > 20 && move.ply <= 50,
        'Endgame' => move.ply > 50,
        _ => false,
      };
      if (matches) return move.ply;
    }
    return null;
  }

  List<int> _keyMomentPlies() {
    final plies = <int>[];
    for (final move in widget.moves) {
      final cls = MoveClassification.fromDbValue(move.classification);
      if (cls == MoveClassification.blunder ||
          cls == MoveClassification.miss ||
          cls == MoveClassification.mistake) {
        plies.add(move.ply);
      }
    }
    return plies;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final summary = GameReviewSummary.fromGameAndMoves(
      game: widget.game,
      moves: widget.moves,
    );
    final keyMoments = _keyMomentPlies();

    final visibleRows = _expanded
        ? kOverviewClassifications
        : const <MoveClassification>[
            MoveClassification.great,
            MoveClassification.best,
            MoveClassification.inaccuracy,
            MoveClassification.mistake,
            MoveClassification.miss,
            MoveClassification.blunder,
          ];

    final screenSize = MediaQuery.sizeOf(context);
    final isWideTablet = screenSize.width >= 600;
    final rowVerticalPadding = isWideTablet ? 4.0 : 6.0;
    final hasJumpCallback = widget.onJumpToPly != null;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: screenSize.height * 0.92,
      ),
      child: Material(
        color: palette.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  isWideTablet ? 8 : 12,
                  12,
                  isWideTablet ? 4 : 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Game Overview',
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          if (widget.game.openingName != null &&
                              widget.game.openingName!.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                widget.game.ecoCode != null &&
                                        widget.game.ecoCode!.isNotEmpty
                                    ? '${widget.game.ecoCode} · ${widget.game.openingName}'
                                    : widget.game.openingName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('overview_close_button'),
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Close overview',
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                      icon:
                          Icon(Icons.close_rounded, color: palette.textSecondary),
                    ),
                  ],
                ),
              ),
              // Compact Metric | White | Black column headers above Accuracy
              Padding(
                key: const Key('overview_column_headers'),
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                child: Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: Text(
                        'Metric',
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Center(
                        child: Text(
                          'White',
                          style: TextStyle(
                            color: palette.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 44),
                    Expanded(
                      flex: 2,
                      child: Center(
                        child: Text(
                          'Black',
                          style: TextStyle(
                            color: palette.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                    if (hasJumpCallback) const SizedBox(width: 20),
                  ],
                ),
              ),
              // Unified column header row (flex 4 | flex 2 White | 44 center | flex 2 Black)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: isWideTablet ? 4 : 6,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: Text(
                        'Accuracy',
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: _PlayerColumnHeader(
                        name: widget.game.whitePlayer,
                        accuracy: summary.whiteAccuracy,
                        isWhite: true,
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Center(
                        child: Text(
                          'vs',
                          style: TextStyle(
                            color: palette.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: _PlayerColumnHeader(
                        name: widget.game.blackPlayer,
                        accuracy: summary.blackAccuracy,
                        isWhite: false,
                      ),
                    ),
                    if (hasJumpCallback) const SizedBox(width: 20),
                  ],
                ),
              ),
              Divider(color: palette.border, height: isWideTablet ? 10 : 14),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Move classification breakdown rows
                      for (final cls in visibleRows)
                        _ClassificationCountRow(
                          classification: cls,
                          whiteCount: summary.whiteCounts[cls] ?? 0,
                          blackCount: summary.blackCounts[cls] ?? 0,
                          verticalPadding: rowVerticalPadding,
                          reserveChevronSlot: hasJumpCallback,
                          onTapRow: widget.onJumpToPly == null
                              ? null
                              : () {
                                  final ply = _firstPlyForClassification(cls);
                                  if (ply != null) {
                                    HapticFeedback.selectionClick();
                                    widget.onJumpToPly!(ply);
                                  }
                                },
                          onTapWhite: widget.onJumpToPly == null
                              ? null
                              : () {
                                  final ply = _firstPlyForClassification(
                                    cls,
                                    isWhite: true,
                                  );
                                  if (ply != null) {
                                    HapticFeedback.selectionClick();
                                    widget.onJumpToPly!(ply);
                                  }
                                },
                          onTapBlack: widget.onJumpToPly == null
                              ? null
                              : () {
                                  final ply = _firstPlyForClassification(
                                    cls,
                                    isWhite: false,
                                  );
                                  if (ply != null) {
                                    HapticFeedback.selectionClick();
                                    widget.onJumpToPly!(ply);
                                  }
                                },
                        ),
                      // Expand / collapse chevron (full 44-48px touch target)
                      SizedBox(
                        height: isWideTablet ? 44 : 48,
                        child: Center(
                          child: IconButton(
                            key: const Key('overview_toggle_rows_button'),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              setState(() => _expanded = !_expanded);
                            },
                            tooltip: _expanded
                                ? 'Show fewer categories'
                                : 'Show all categories',
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: Icon(
                              _expanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      Divider(
                        color: palette.border,
                        height: isWideTablet ? 10 : 14,
                      ),
                      // Game Rating row (unified flex 4 | flex 2 | 44 | flex 2)
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: isWideTablet ? 6 : 8,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: Text(
                                'Game Rating',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Center(
                                child: _RatingBox(
                                  key: const Key('overview_white_rating'),
                                  rating: summary.whiteGameRating,
                                  isWhite: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 44),
                            Expanded(
                              flex: 2,
                              child: Center(
                                child: _RatingBox(
                                  key: const Key('overview_black_rating'),
                                  rating: summary.blackGameRating,
                                  isWhite: false,
                                ),
                              ),
                            ),
                            if (hasJumpCallback) const SizedBox(width: 20),
                          ],
                        ),
                      ),
                      // Phase performance rows (Opening / Middlegame / Endgame)
                      for (final phase in summary.phases)
                        _PhaseOverviewRow(
                          phase: phase,
                          verticalPadding: isWideTablet ? 6 : 8,
                          reserveChevronSlot: hasJumpCallback,
                          onTap: widget.onJumpToPly == null
                              ? null
                              : () {
                                  final ply = _firstPlyForPhase(phase.label);
                                  if (ply != null) {
                                    HapticFeedback.selectionClick();
                                    widget.onJumpToPly!(ply);
                                  }
                                },
                        ),
                      SizedBox(height: isWideTablet ? 6 : 12),
                    ],
                  ),
                ),
              ),
              // Primary CTAs: "Key Moments (N)" + "Start Review"
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  isWideTablet ? 6 : 8,
                  16,
                  isWideTablet ? 10 : 14,
                ),
                child: Row(
                  children: [
                    if (keyMoments.isNotEmpty && widget.onJumpToPly != null) ...[
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            key: const Key('review_key_moments_button'),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              widget.onJumpToPly!(keyMoments.first);
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: palette.amberLight,
                              side: BorderSide(
                                color: palette.amber.withValues(alpha: 0.6),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            child: Text(
                              'Key Moments (${keyMoments.length})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: FilledButton(
                          key: const Key('start_review_button'),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.onStartReview();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.emerald,
                            foregroundColor: const Color(0xFF022C22),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          child: const Text('Start Review'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerColumnHeader extends StatelessWidget {
  const _PlayerColumnHeader({
    required this.name,
    required this.accuracy,
    required this.isWhite,
  });

  final String name;
  final double accuracy;
  final bool isWhite;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: isWhite ? Colors.white : const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(2.5),
                  border: Border.all(
                    color: isWhite ? palette.border : const Color(0xFF64748B),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${accuracy.toStringAsFixed(1)}%',
            style: TextStyle(
              color: palette.emeraldLight,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhaseOverviewRow extends StatelessWidget {
  const _PhaseOverviewRow({
    required this.phase,
    this.verticalPadding = 8,
    this.reserveChevronSlot = false,
    this.onTap,
  });

  final PhaseOverview phase;
  final double verticalPadding;
  final bool reserveChevronSlot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: verticalPadding),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Text(
                phase.label,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Center(
                child: phase.whiteRatingBadge != null
                    ? _CircularClassificationBadge(
                        classification: phase.whiteRatingBadge!,
                        size: 30,
                      )
                    : Text(
                        '—',
                        style: TextStyle(color: palette.textMuted),
                      ),
              ),
            ),
            const SizedBox(width: 44),
            Expanded(
              flex: 2,
              child: Center(
                child: phase.blackRatingBadge != null
                    ? _CircularClassificationBadge(
                        classification: phase.blackRatingBadge!,
                        size: 30,
                      )
                    : Text(
                        '—',
                        style: TextStyle(color: palette.textMuted),
                      ),
              ),
            ),
            if (reserveChevronSlot)
              SizedBox(
                width: 20,
                child: onTap != null
                    ? Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: palette.textMuted,
                      )
                    : null,
              ),
          ],
        ),
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      key: Key('overview_phase_${phase.label.toLowerCase()}'),
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: content,
    );
  }
}

class _ClassificationCountRow extends StatelessWidget {
  const _ClassificationCountRow({
    required this.classification,
    required this.whiteCount,
    required this.blackCount,
    this.verticalPadding = 6,
    this.reserveChevronSlot = false,
    this.onTapRow,
    this.onTapWhite,
    this.onTapBlack,
  });

  final MoveClassification classification;
  final int whiteCount;
  final int blackCount;
  final double verticalPadding;
  final bool reserveChevronSlot;
  final VoidCallback? onTapRow;
  final VoidCallback? onTapWhite;
  final VoidCallback? onTapBlack;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final style = ClassificationStyle.of(classification);
    final activeCountColor = style.textColor;
    final hasAny = whiteCount > 0 || blackCount > 0;
    final isTappable = onTapRow != null && hasAny;

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: verticalPadding),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Text(
                style.label,
                style: TextStyle(
                  color: hasAny ? style.textColor : palette.textMuted,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: whiteCount > 0 ? onTapWhite : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Center(
                    child: Text(
                      '$whiteCount',
                      key: Key('overview_white_${classification.dbValue}'),
                      style: TextStyle(
                        color: whiteCount == 0
                            ? palette.textMuted
                            : activeCountColor,
                        fontSize: 16,
                        fontWeight: whiteCount == 0
                            ? FontWeight.w400
                            : FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: Center(
                child: _CircularClassificationBadge(
                  classification: classification,
                  size: 28,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: blackCount > 0 ? onTapBlack : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Center(
                    child: Text(
                      '$blackCount',
                      key: Key('overview_black_${classification.dbValue}'),
                      style: TextStyle(
                        color: blackCount == 0
                            ? palette.textMuted
                            : activeCountColor,
                        fontSize: 16,
                        fontWeight: blackCount == 0
                            ? FontWeight.w400
                            : FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (reserveChevronSlot)
              SizedBox(
                width: 20,
                child: isTappable
                    ? Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: palette.textMuted,
                      )
                    : null,
              ),
          ],
        ),
      ),
    );

    if (!isTappable) return row;
    return InkWell(
      key: Key('overview_row_${classification.dbValue}'),
      borderRadius: BorderRadius.circular(10),
      onTap: onTapRow,
      child: row,
    );
  }
}

class _CircularClassificationBadge extends StatelessWidget {
  const _CircularClassificationBadge({
    required this.classification,
    this.size = 28,
  });

  final MoveClassification classification;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = ClassificationStyle.of(classification);
    // Guarantee >= 7:1 contrast on bright yellow/green/orange/amber circles.
    final glyphColor = switch (classification) {
      MoveClassification.best ||
      MoveClassification.excellent =>
        const Color(0xFF022C22),
      MoveClassification.inaccuracy ||
      MoveClassification.mistake ||
      MoveClassification.miss ||
      MoveClassification.book =>
        const Color(0xFF0F172A),
      _ => style.foregroundColor,
    };
    return Semantics(
      label: style.label,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: style.color,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: style.icon != null
            ? Icon(
                style.icon,
                size: size * 0.56,
                color: glyphColor,
              )
            : Text(
                style.symbol,
                style: TextStyle(
                  color: glyphColor,
                  fontSize: size * 0.46,
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
      ),
    );
  }
}

class _RatingBox extends StatelessWidget {
  const _RatingBox({
    super.key,
    required this.rating,
    required this.isWhite,
  });

  final int rating;
  final bool isWhite;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 64),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: isWhite ? const Color(0xFFF8FAFC) : palette.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isWhite ? const Color(0xFFE2E8F0) : palette.border,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        '$rating',
        style: TextStyle(
          color: isWhite ? const Color(0xFF0F172A) : palette.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
