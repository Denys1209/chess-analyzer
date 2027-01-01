import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/models/insights_models.dart';
import '../../domain/models/puzzle_filter.dart';
import '../theme/app_palette.dart';

/// Opens the Custom Puzzle Practice filter bottom sheet and returns the updated
/// [PuzzleFilterCriteria] when the user taps the Practice CTA, or `null` if dismissed.
Future<PuzzleFilterCriteria?> showPuzzleFilterSheet(
  BuildContext context, {
  required List<MistakePuzzle> puzzles,
  required PuzzleFilterCriteria initialCriteria,
}) {
  return showModalBottomSheet<PuzzleFilterCriteria>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
          maxWidth: 560,
        ),
        child: PuzzleFilterSheet(
          puzzles: puzzles,
          initialCriteria: initialCriteria,
        ),
      );
    },
  );
}

/// Modal bottom sheet allowing users to filter their personal mistake puzzles
/// by tactical pattern, game phase, color, opening, severity, and session length.
class PuzzleFilterSheet extends StatefulWidget {
  const PuzzleFilterSheet({
    super.key,
    required this.puzzles,
    required this.initialCriteria,
  });

  final List<MistakePuzzle> puzzles;
  final PuzzleFilterCriteria initialCriteria;

  @override
  State<PuzzleFilterSheet> createState() => _PuzzleFilterSheetState();
}

class _PuzzleFilterSheetState extends State<PuzzleFilterSheet> {
  late PuzzleFilterCriteria _draft;
  late Map<String, int> _motifCounts;
  late List<String> _openings;

  @override
  void initState() {
    super.initState();
    _draft = widget.initialCriteria;
    _motifCounts = countPuzzlesByMotif(widget.puzzles);
    _openings = extractDistinctOpenings(widget.puzzles);
  }

  @override
  void didUpdateWidget(covariant PuzzleFilterSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.puzzles, widget.puzzles)) {
      _motifCounts = countPuzzlesByMotif(widget.puzzles);
      _openings = extractDistinctOpenings(widget.puzzles);
    }
  }

  void _toggleMotif(String key) {
    HapticFeedback.selectionClick();
    final next = Set<String>.of(_draft.motifs);
    if (!next.add(key)) {
      next.remove(key);
    }
    setState(() {
      _draft = _draft.copyWith(motifs: next);
    });
  }

  void _resetAll() {
    HapticFeedback.selectionClick();
    setState(() {
      _draft = _draft.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final matchCount = applyPuzzleFilter(widget.puzzles, _draft).length;
    final ctaLabel = matchCount == 0
        ? 'No Matching Puzzles'
        : 'Practice $matchCount ${matchCount == 1 ? 'Puzzle' : 'Puzzles'}';

    return Container(
      key: const Key('puzzle_filter_sheet'),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: palette.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Custom Puzzle Practice',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: palette.textPrimary,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Filter your real game mistakes offline',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  key: const Key('puzzle_filter_reset_button'),
                  onPressed: _draft.hasCustomFilters ? _resetAll : null,
                  style: TextButton.styleFrom(
                    foregroundColor: palette.emeraldLight,
                    disabledForegroundColor: palette.disabled,
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text(
                    'Reset',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  key: const Key('puzzle_filter_close_button'),
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Close',
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: palette.border),

          // Scrollable filter sections
          Flexible(
            child: SingleChildScrollView(
              key: const Key('puzzle_filter_sheet_scroll'),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Tactical Patterns
                  _SectionHeader(
                    title: 'Tactical Patterns',
                    trailing: _draft.motifs.isNotEmpty
                        ? GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _draft = _draft.copyWith(
                                  motifs: const <String>{},
                                );
                              });
                            },
                            child: Text(
                              'Clear',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: palette.emeraldLight,
                              ),
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 8),
                  if (_motifCounts.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surfaceDeep,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: palette.border),
                      ),
                      child: Text(
                        'No tactical patterns tagged in your unsolved puzzles yet.',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textMuted,
                        ),
                      ),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in _motifCounts.entries)
                          _SelectablePill(
                            key: Key('filter_motif_${entry.key}'),
                            label:
                                '${formatPuzzleMotifLabel(entry.key)} (${entry.value})',
                            selected: _draft.motifs.contains(entry.key),
                            onTap: () => _toggleMotif(entry.key),
                          ),
                      ],
                    ),

                  const SizedBox(height: 16),

                  // 2. Game Phase
                  const _SectionHeader(title: 'Game Phase'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (var i = 0; i < PuzzlePhaseFilter.values.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: _ChoiceTile(
                            key: Key(
                              'filter_phase_${PuzzlePhaseFilter.values[i].name}',
                            ),
                            label: PuzzlePhaseFilter.values[i].label,
                            selected: _draft.phase == PuzzlePhaseFilter.values[i],
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _draft = _draft.copyWith(
                                  phase: PuzzlePhaseFilter.values[i],
                                );
                              });
                            },
                          ),
                        ),
                      ],
                    ],
                  ),

                  const SizedBox(height: 16),

                  // 3. Your Color
                  const _SectionHeader(title: 'Your Color'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (var i = 0; i < PuzzleSideFilter.values.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: _ChoiceTile(
                            key: Key(
                              'filter_side_${PuzzleSideFilter.values[i].name}',
                            ),
                            label: PuzzleSideFilter.values[i].label,
                            selected: _draft.side == PuzzleSideFilter.values[i],
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _draft = _draft.copyWith(
                                  side: PuzzleSideFilter.values[i],
                                );
                              });
                            },
                          ),
                        ),
                      ],
                    ],
                  ),

                  // 4. Opening (horizontal scrollable chips)
                  if (_openings.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const _SectionHeader(title: 'Opening'),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _SelectablePill(
                            key: const Key('filter_opening_all'),
                            label: 'All Openings',
                            selected: _draft.openingName == null ||
                                _draft.openingName!.trim().isEmpty,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _draft = _draft.copyWith(clearOpeningName: true);
                              });
                            },
                          ),
                          for (final opening in _openings.take(12)) ...[
                            const SizedBox(width: 6),
                            _SelectablePill(
                              key: Key('filter_opening_$opening'),
                              label: opening,
                              selected: _draft.openingName == opening,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _draft = _draft.copyWith(openingName: opening);
                                });
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  // 5. Move Severity
                  const _SectionHeader(title: 'Move Severity'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sev in PuzzleSeverityFilter.values)
                        _SelectablePill(
                          key: Key('filter_severity_${sev.name}'),
                          label: sev.label,
                          selected: _draft.severity == sev,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _draft = _draft.copyWith(severity: sev);
                            });
                          },
                        ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // 6. Session Length
                  const _SectionHeader(title: 'Session Length'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (var i = 0; i < kPuzzleSessionPresets.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: _ChoiceTile(
                            key: Key(
                              'filter_session_${kPuzzleSessionPresets[i] ?? 'all'}',
                            ),
                            label: kPuzzleSessionPresets[i] == null
                                ? 'All'
                                : '${kPuzzleSessionPresets[i]} Puzzles',
                            selected:
                                _draft.sessionLimit == kPuzzleSessionPresets[i],
                            onTap: () {
                              HapticFeedback.selectionClick();
                              final preset = kPuzzleSessionPresets[i];
                              setState(() {
                                _draft = preset == null
                                    ? _draft.copyWith(clearSessionLimit: true)
                                    : _draft.copyWith(sessionLimit: preset);
                              });
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Sticky bottom CTA bar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            decoration: BoxDecoration(
              color: palette.background,
              border: Border(top: BorderSide(color: palette.border)),
            ),
            child: FilledButton(
              key: const Key('puzzle_filter_apply_button'),
              onPressed: matchCount > 0
                  ? () {
                      HapticFeedback.mediumImpact();
                      Navigator.of(context).pop(_draft);
                    }
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: palette.emerald,
                foregroundColor: const Color(0xFF022C22),
                disabledBackgroundColor: palette.surfaceElevated,
                disabledForegroundColor: palette.disabled,
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                ctaLabel,
                style: const TextStyle(
                  fontSize: 13.5,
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: palette.textSubtle,
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class _SelectablePill extends StatelessWidget {
  const _SelectablePill({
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
      borderRadius: BorderRadius.circular(999),
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? palette.emerald.withValues(alpha: 0.2)
              : palette.surfaceDeep,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? palette.emerald : palette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? palette.emeraldLight : palette.textSubtle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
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
      borderRadius: BorderRadius.circular(11),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? palette.emerald.withValues(alpha: 0.2)
              : palette.surfaceDeep,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? palette.emerald : palette.border,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? palette.emeraldLight : palette.textSubtle,
          ),
        ),
      ),
    );
  }
}
