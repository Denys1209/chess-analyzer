import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/opening_catalog.dart';
import '../../domain/models/opening_models.dart';
import '../providers/opening_providers.dart';
import '../screens/opening_trainer_screen.dart';
import '../theme/app_palette.dart';

enum _SideFilter {
  all('All'),
  white('As White'),
  black('As Black');

  const _SideFilter(this.label);
  final String label;
}

/// Strips any parenthetical ECO code like `(C50)` from a displayed opening name.
String _cleanOpeningDisplayName(String raw) {
  return raw
      .replaceAll(RegExp(r'\s*\([A-E]\d{2}\)\s*'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Offline Openings Hub rendered inside the `Learning -> Openings` tab.
///
/// Surfaces the user's top opening leak from analyzed games alongside a
/// filterable catalog of classic White and Black opening courses with mastery
/// progress bars and direct `Learn` / `Drill` actions.
class OpeningsHubView extends ConsumerStatefulWidget {
  const OpeningsHubView({super.key});

  @override
  ConsumerState<OpeningsHubView> createState() => _OpeningsHubViewState();
}

class _OpeningsHubViewState extends ConsumerState<OpeningsHubView> {
  _SideFilter _sideFilter = _SideFilter.all;

  void _openTrainer(OpeningCourse course, OpeningTrainerMode mode) {
    unawaited(HapticFeedback.selectionClick());
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OpeningTrainerScreen(
          course: course,
          initialMode: mode,
        ),
      ),
    );
  }

  void _handleFixLeak(OpeningCatalog catalog, OpeningLeakSummary leak) {
    unawaited(HapticFeedback.selectionClick());
    final matched = catalog.findMatchingCourse(leak.ecoCode, leak.openingName);
    if (matched != null) {
      _openTrainer(matched, OpeningTrainerMode.drill);
      return;
    }

    final cleanName = _cleanOpeningDisplayName(leak.openingName);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '$cleanName is not in the offline catalog yet — pick a classic line below to sharpen your opening play.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final catalogAsync = ref.watch(openingCatalogProvider);
    final progressMap =
        ref.watch(openingProgressProvider).valueOrNull ??
            const <String, OpeningProgressData>{};
    final leakAsync = ref.watch(topOpeningLeakProvider);
    final leak = leakAsync.valueOrNull;

    return catalogAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Could not load offline openings catalog: $error',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.errorText),
          ),
        ),
      ),
      data: (catalog) {
        final filteredCourses = switch (_sideFilter) {
          _SideFilter.all => catalog.courses,
          _SideFilter.white => catalog.coursesForSide('white'),
          _SideFilter.black => catalog.coursesForSide('black'),
        };

        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 700;
            final horizontalPad = constraints.maxWidth < 600 ? 12.0 : 0.0;

            return Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalPad),
              child: Column(
                key: const Key('openings_hub_view'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (leak != null) ...[
                    _OpeningLeakCard(
                      leak: leak,
                      matchedCourse: catalog.findMatchingCourse(
                        leak.ecoCode,
                        leak.openingName,
                      ),
                      onFixTap: () => _handleFixLeak(catalog, leak),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Classic Opening Lines',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: palette.textPrimary,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      Text(
                        '${filteredCourses.length} openings',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _SideFilterBar(
                    selected: _sideFilter,
                    onSelect: (next) {
                      if (next == _sideFilter) return;
                      unawaited(HapticFeedback.selectionClick());
                      setState(() => _sideFilter = next);
                    },
                  ),
                  const SizedBox(height: 12),
                  if (isWide)
                    _WideCourseGrid(
                      courses: filteredCourses,
                      progressMap: progressMap,
                      onOpen: _openTrainer,
                    )
                  else
                    Column(
                      children: [
                        for (var i = 0; i < filteredCourses.length; i++) ...[
                          _OpeningCourseCard(
                            course: filteredCourses[i],
                            progressMap: progressMap,
                            onLearn: () => _openTrainer(
                              filteredCourses[i],
                              OpeningTrainerMode.learn,
                            ),
                            onDrill: () => _openTrainer(
                              filteredCourses[i],
                              OpeningTrainerMode.drill,
                            ),
                          ),
                          if (i < filteredCourses.length - 1)
                            const SizedBox(height: 10),
                        ],
                      ],
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _OpeningLeakCard extends StatelessWidget {
  const _OpeningLeakCard({
    required this.leak,
    required this.matchedCourse,
    required this.onFixTap,
  });

  final OpeningLeakSummary leak;
  final OpeningCourse? matchedCourse;
  final VoidCallback onFixTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final cleanName = _cleanOpeningDisplayName(leak.openingName);
    final sideSuffix = leak.userColor == 'white'
        ? ' (as White)'
        : leak.userColor == 'black'
            ? ' (as Black)'
            : '';
    final accPct = leak.avgOpeningAccuracy.round();
    final gameLabel = leak.gameCount == 1 ? '1 game' : '${leak.gameCount} games';
    final blunderLabel =
        leak.blunderCount == 1 ? '1 blunder' : '${leak.blunderCount} blunders';

    return Container(
      key: const Key('opening_leak_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: palette.amber.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.bolt_rounded,
                size: 16,
                color: palette.amberLight,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Your Top Opening Leak',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: palette.amberText,
                  ),
                ),
              ),
              Text(
                'From $gameLabel',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$cleanName$sideSuffix',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$accPct% opening acc · $blunderLabel in first 10 moves',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Material(
                color: palette.amber.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  key: const Key('fix_opening_leak_btn'),
                  onTap: onFixTap,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 42),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: palette.amber.withValues(alpha: 0.5),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      matchedCourse != null ? 'Fix This Opening' : 'View Tip',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: palette.amberText,
                      ),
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

class _SideFilterBar extends StatelessWidget {
  const _SideFilterBar({
    required this.selected,
    required this.onSelect,
  });

  final _SideFilter selected;
  final ValueChanged<_SideFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _SideFilter.values.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: _SideFilterPill(
                key: Key('opening_side_filter_${_SideFilter.values[i].name}'),
                filter: _SideFilter.values[i],
                selected: selected == _SideFilter.values[i],
                onTap: () => onSelect(_SideFilter.values[i]),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SideFilterPill extends StatelessWidget {
  const _SideFilterPill({
    super.key,
    required this.filter,
    required this.selected,
    required this.onTap,
  });

  final _SideFilter filter;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final Color bgColor;
    final Color fgColor;
    final Border? border;

    if (selected && filter == _SideFilter.white) {
      bgColor = palette.textPrimary;
      fgColor = palette.background;
      border = null;
    } else if (selected && filter == _SideFilter.black) {
      bgColor = palette.surfaceDeep;
      fgColor = palette.textPrimary;
      border = Border.all(color: palette.border);
    } else if (selected) {
      bgColor = palette.emerald.withValues(alpha: 0.2);
      fgColor = palette.emeraldLight;
      border = Border.all(color: palette.emerald.withValues(alpha: 0.45));
    } else {
      bgColor = Colors.transparent;
      fgColor = palette.textMuted;
      border = null;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          height: 38,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(9),
            border: border,
          ),
          alignment: Alignment.center,
          child: Text(
            filter.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: fgColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _WideCourseGrid extends StatelessWidget {
  const _WideCourseGrid({
    required this.courses,
    required this.progressMap,
    required this.onOpen,
  });

  final List<OpeningCourse> courses;
  final Map<String, OpeningProgressData> progressMap;
  final void Function(OpeningCourse course, OpeningTrainerMode mode) onOpen;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < courses.length; i += 2) {
      final left = courses[i];
      final right = i + 1 < courses.length ? courses[i + 1] : null;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _OpeningCourseCard(
                  course: left,
                  progressMap: progressMap,
                  onLearn: () => onOpen(left, OpeningTrainerMode.learn),
                  onDrill: () => onOpen(left, OpeningTrainerMode.drill),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: right != null
                    ? _OpeningCourseCard(
                        course: right,
                        progressMap: progressMap,
                        onLearn: () => onOpen(right, OpeningTrainerMode.learn),
                        onDrill: () => onOpen(right, OpeningTrainerMode.drill),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
      if (i + 2 < courses.length) {
        rows.add(const SizedBox(height: 10));
      }
    }
    return Column(children: rows);
  }
}

class _OpeningCourseCard extends StatelessWidget {
  const _OpeningCourseCard({
    required this.course,
    required this.progressMap,
    required this.onLearn,
    required this.onDrill,
  });

  final OpeningCourse course;
  final Map<String, OpeningProgressData> progressMap;
  final VoidCallback onLearn;
  final VoidCallback onDrill;

  double _computeMastery() {
    if (course.lines.isEmpty) return 0.0;
    var sum = 0.0;
    for (final line in course.lines) {
      final row = progressMap[line.id];
      if (row == null) continue;
      if (row.drillClears > 0) {
        sum += 1.0;
      } else if (line.totalSteps > 0) {
        sum += (row.completedSteps / line.totalSteps).clamp(0.0, 1.0) * 0.5;
      }
    }
    return (sum / course.lines.length).clamp(0.0, 1.0);
  }

  int _clearedLinesCount() {
    var count = 0;
    for (final line in course.lines) {
      final row = progressMap[line.id];
      if (row != null && row.drillClears > 0) {
        count++;
      }
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final mastery = _computeMastery();
    final masteryPct = (mastery * 100).round();
    final clearedCount = _clearedLinesCount();
    final lineCountLabel =
        course.lines.length == 1 ? '1 line' : '${course.lines.length} lines';

    return Container(
      key: Key('opening_course_card_${course.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          course.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: palette.textPrimary,
                          ),
                        ),
                        _SideBadge(isWhite: course.isWhite),
                        _DifficultyBadge(label: course.difficulty),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      course.firstLinePreview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$clearedCount/${course.lines.length}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: palette.emeraldLight,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            course.tagline,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: palette.textSubtle,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: mastery,
              minHeight: 6,
              backgroundColor: palette.surfaceDeep,
              valueColor: AlwaysStoppedAnimation<Color>(palette.emerald),
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                lineCountLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  color: palette.textMuted,
                ),
              ),
              Text(
                '$masteryPct% mastered',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: masteryPct > 0
                      ? palette.emeraldLight
                      : palette.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Material(
                  color: palette.surfaceDeep,
                  borderRadius: BorderRadius.circular(11),
                  child: InkWell(
                    key: Key('opening_learn_btn_${course.id}'),
                    onTap: onLearn,
                    borderRadius: BorderRadius.circular(11),
                    child: Container(
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: palette.border),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.menu_book_rounded,
                            size: 15,
                            color: palette.textSubtle,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Learn',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: palette.textSubtle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: palette.emerald.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(11),
                  child: InkWell(
                    key: Key('opening_drill_btn_${course.id}'),
                    onTap: onDrill,
                    borderRadius: BorderRadius.circular(11),
                    child: Container(
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: palette.emerald.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.track_changes_rounded,
                            size: 15,
                            color: palette.emeraldLight,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Drill',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: palette.emeraldLight,
                            ),
                          ),
                        ],
                      ),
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

class _SideBadge extends StatelessWidget {
  const _SideBadge({required this.isWhite});

  final bool isWhite;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isWhite ? palette.textPrimary : palette.surfaceDeep,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isWhite ? palette.textPrimary : palette.border,
        ),
      ),
      child: Text(
        isWhite ? 'White' : 'Black',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: isWhite ? palette.background : palette.textPrimary,
        ),
      ),
    );
  }
}

class _DifficultyBadge extends StatelessWidget {
  const _DifficultyBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: palette.surfaceDeep,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: palette.textMuted,
        ),
      ),
    );
  }
}
