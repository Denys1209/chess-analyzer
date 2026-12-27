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
    if (avg >= 90.0) return MoveClassification.best;
    if (avg >= 82.0) return MoveClassification.great;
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
}) {
  final palette = AppPalette.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: palette.background,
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
      );
    },
  );
}

/// Chess.com-inspired Game Review overview sheet showing per-classification
/// counts for White and Black, estimated Game Rating pills, phase badges
/// (Opening / Middlegame / Endgame), and a primary "Start Review" button.
class GameReviewOverviewSheet extends StatefulWidget {
  const GameReviewOverviewSheet({
    super.key,
    required this.game,
    required this.moves,
    required this.onStartReview,
  });

  final Game game;
  final List<Move> moves;
  final VoidCallback onStartReview;

  @override
  State<GameReviewOverviewSheet> createState() =>
      _GameReviewOverviewSheetState();
}

class _GameReviewOverviewSheetState extends State<GameReviewOverviewSheet> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final summary = GameReviewSummary.fromGameAndMoves(
      game: widget.game,
      moves: widget.moves,
    );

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

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.92,
      ),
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
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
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
                    icon: Icon(Icons.close_rounded, color: palette.textSecondary),
                  ),
                ],
              ),
            ),
            // Players & Accuracy header row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: _PlayerAccuracyPill(
                      name: widget.game.whitePlayer,
                      accuracy: summary.whiteAccuracy,
                      isWhite: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PlayerAccuracyPill(
                      name: widget.game.blackPlayer,
                      accuracy: summary.blackAccuracy,
                      isWhite: false,
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: palette.border, height: 16),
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
                      ),
                    // Expand / collapse chevron
                    SizedBox(
                      height: 36,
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
                          icon: Icon(
                            _expanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    Divider(color: palette.border, height: 16),
                    // Game Rating row (white pill vs dark pill)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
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
                            flex: 3,
                            child: Center(
                              child: _RatingBox(
                                key: const Key('overview_white_rating'),
                                rating: summary.whiteGameRating,
                                isWhite: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 3,
                            child: Center(
                              child: _RatingBox(
                                key: const Key('overview_black_rating'),
                                rating: summary.blackGameRating,
                                isWhite: false,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Phase performance rows (Opening / Middlegame / Endgame)
                    for (final phase in summary.phases)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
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
                              flex: 3,
                              child: Center(
                                child: phase.whiteRatingBadge != null
                                    ? _CircularClassificationBadge(
                                        classification: phase.whiteRatingBadge!,
                                        size: 30,
                                      )
                                    : Text(
                                        '—',
                                        style: TextStyle(
                                            color: palette.textMuted),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 3,
                              child: Center(
                                child: phase.blackRatingBadge != null
                                    ? _CircularClassificationBadge(
                                        classification: phase.blackRatingBadge!,
                                        size: 30,
                                      )
                                    : Text(
                                        '—',
                                        style: TextStyle(
                                            color: palette.textMuted),
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            // Primary "Start Review" CTA button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: SizedBox(
                width: double.infinity,
                height: 52,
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
    );
  }
}

class _PlayerAccuracyPill extends StatelessWidget {
  const _PlayerAccuracyPill({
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: isWhite ? Colors.white : const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(3),
              border: Border.all(
                color: isWhite ? palette.border : const Color(0xFF64748B),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${accuracy.toStringAsFixed(1)}%',
            style: TextStyle(
              color: palette.emeraldLight,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClassificationCountRow extends StatelessWidget {
  const _ClassificationCountRow({
    required this.classification,
    required this.whiteCount,
    required this.blackCount,
  });

  final MoveClassification classification;
  final int whiteCount;
  final int blackCount;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final style = ClassificationStyle.of(classification);
    final countColor = style.color;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              style.label,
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
              child: Text(
                '$whiteCount',
                key: Key('overview_white_${classification.dbValue}'),
                style: TextStyle(
                  color: countColor,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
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
            child: Center(
              child: Text(
                '$blackCount',
                key: Key('overview_black_${classification.dbValue}'),
                style: TextStyle(
                  color: countColor,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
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
                color: style.foregroundColor,
              )
            : Text(
                style.symbol,
                style: TextStyle(
                  color: style.foregroundColor,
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
      constraints: const BoxConstraints(minWidth: 86),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isWhite ? const Color(0xFFF8FAFC) : palette.surface,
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
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
