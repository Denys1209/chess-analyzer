import 'package:flutter/foundation.dart';

import '../../data/db/app_database.dart';
import 'insights_models.dart';
import 'move_classification.dart';

/// Game phase filter for personal mistake puzzles.
///
/// Ply boundaries match Insights phase analytics:
/// - [opening]: plies 1–20
/// - [middlegame]: plies 21–50
/// - [endgame]: plies 51+
enum PuzzlePhaseFilter {
  all('All'),
  opening('Opening'),
  middlegame('Middlegame'),
  endgame('Endgame');

  const PuzzlePhaseFilter(this.label);

  final String label;
}

/// Side (player color) filter matching `puzzle.userColor`.
enum PuzzleSideFilter {
  all('Both'),
  white('White'),
  black('Black');

  const PuzzleSideFilter(this.label);

  final String label;
}

/// Move severity and sorting filter for personal mistake puzzles.
enum PuzzleSeverityFilter {
  all('All'),
  blunders('Blunders'),
  misses('Misses'),
  biggestDrops('Biggest Drops');

  const PuzzleSeverityFilter(this.label);

  final String label;
}

/// Preset session length options (`null` = Unlimited / All).
const List<int?> kPuzzleSessionPresets = <int?>[null, 5, 10, 20];

/// Immutable multi-criteria filter configuration for the Learning puzzle trainer.
@immutable
class PuzzleFilterCriteria {
  const PuzzleFilterCriteria({
    this.motifs = const <String>{},
    this.phase = PuzzlePhaseFilter.all,
    this.side = PuzzleSideFilter.all,
    this.openingName,
    this.severity = PuzzleSeverityFilter.all,
    this.sessionLimit,
  });

  /// Selected tactical pattern keys (e.g. `hangs_piece`, `allows_fork`).
  /// Multiple selected motifs are combined with logical OR.
  final Set<String> motifs;

  /// Game phase ply range filter.
  final PuzzlePhaseFilter phase;

  /// Player color filter (`white` or `black`, or `all` for both).
  final PuzzleSideFilter side;

  /// Optional opening name or ECO code filter.
  final String? openingName;

  /// Move severity filter or sort order (`biggestDrops` sorts by `winPctDrop` desc).
  final PuzzleSeverityFilter severity;

  /// Optional maximum number of puzzles for a focused practice session (`5`, `10`, `20`).
  final int? sessionLimit;

  bool get _hasOpening =>
      openingName != null && openingName!.trim().isNotEmpty;

  /// Whether any non-default filter criterion is active.
  bool get hasCustomFilters =>
      motifs.isNotEmpty ||
      phase != PuzzlePhaseFilter.all ||
      side != PuzzleSideFilter.all ||
      _hasOpening ||
      severity != PuzzleSeverityFilter.all ||
      sessionLimit != null;

  /// Number of active filter selections (each selected motif counts as 1).
  int get activeFilterCount =>
      motifs.length +
      (phase != PuzzlePhaseFilter.all ? 1 : 0) +
      (side != PuzzleSideFilter.all ? 1 : 0) +
      (_hasOpening ? 1 : 0) +
      (severity != PuzzleSeverityFilter.all ? 1 : 0) +
      (sessionLimit != null ? 1 : 0);

  PuzzleFilterCriteria copyWith({
    Set<String>? motifs,
    PuzzlePhaseFilter? phase,
    PuzzleSideFilter? side,
    String? openingName,
    bool clearOpeningName = false,
    PuzzleSeverityFilter? severity,
    int? sessionLimit,
    bool clearSessionLimit = false,
  }) {
    return PuzzleFilterCriteria(
      motifs: motifs ?? this.motifs,
      phase: phase ?? this.phase,
      side: side ?? this.side,
      openingName: clearOpeningName ? null : (openingName ?? this.openingName),
      severity: severity ?? this.severity,
      sessionLimit:
          clearSessionLimit ? null : (sessionLimit ?? this.sessionLimit),
    );
  }

  /// Returns a fresh default [PuzzleFilterCriteria] with all filters cleared.
  PuzzleFilterCriteria clear() => const PuzzleFilterCriteria();

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PuzzleFilterCriteria &&
        setEquals(other.motifs, motifs) &&
        other.phase == phase &&
        other.side == side &&
        other.openingName == openingName &&
        other.severity == severity &&
        other.sessionLimit == sessionLimit;
  }

  @override
  int get hashCode => Object.hash(
        Object.hashAllUnordered(motifs),
        phase,
        side,
        openingName,
        severity,
        sessionLimit,
      );

  @override
  String toString() {
    return 'PuzzleFilterCriteria(motifs: $motifs, phase: $phase, side: $side, '
        'openingName: $openingName, severity: $severity, sessionLimit: $sessionLimit)';
  }
}

/// Formats a canonical snake_case motif key into a concise human-readable label.
String formatPuzzleMotifLabel(String motifKey) {
  return switch (motifKey.trim().toLowerCase()) {
    'hangs_piece' => 'Hanging Piece',
    'missed_free_piece' => 'Missed Free Piece',
    'allows_fork' => 'Allowed Fork',
    'missed_fork' => 'Missed Fork',
    'finds_fork' => 'Fork',
    'allows_skewer' => 'Allowed Skewer',
    'finds_skewer' => 'Skewer',
    'missed_skewer' => 'Missed Skewer',
    'allows_pin' => 'Allowed Pin',
    'creates_pin' => 'Pin',
    'missed_pin' => 'Missed Pin',
    'allows_mate' => 'Allowed Mate',
    'back_rank_mate' => 'Back-Rank Mate',
    'missed_mate' => 'Missed Mate',
    'allows_discovered_attack' => 'Allowed Discovered Attack',
    'missed_discovered_attack' => 'Missed Discovered Attack',
    'finds_discovered_attack' => 'Discovered Attack',
    'discovered_attack' => 'Discovered Attack',
    'trapped_piece' => 'Trapped Piece',
    'material_loss' => 'Material Loss',
    'missed_tactics' => 'Missed Tactics',
    'material_swing' => 'Material Swing',
    'positional_fallback' => 'Positional Error',
    _ => motifKey
        .split('_')
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' '),
  };
}

/// Extracts normalized tactical motif keys from a puzzle's `motifFactsJson`.
List<String> extractPuzzleMotifKeys(MistakePuzzle puzzle) {
  final raw = puzzle.move.motifFactsJson;
  if (raw == null || raw.trim().isEmpty) return const <String>[];
  return AppDatabase.extractMotifKeys(raw);
}

/// Counts puzzles by motif key, sorted by descending count then alphabetically.
///
/// Each puzzle contributes at most 1 to any given motif key. `'book'` motifs are
/// excluded since book moves are not tactical puzzle patterns.
Map<String, int> countPuzzlesByMotif(List<MistakePuzzle> puzzles) {
  final counts = <String, int>{};
  for (final puzzle in puzzles) {
    final keys = extractPuzzleMotifKeys(puzzle).toSet();
    for (final key in keys) {
      if (key.isEmpty || key == 'book') continue;
      counts[key] = (counts[key] ?? 0) + 1;
    }
  }
  final sortedEntries = counts.entries.toList()
    ..sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
  return Map<String, int>.fromEntries(sortedEntries);
}

/// Extracts distinct non-empty opening names from [puzzles], sorted by
/// descending frequency (alphabetical tie-breaker).
List<String> extractDistinctOpenings(List<MistakePuzzle> puzzles) {
  final counts = <String, int>{};
  for (final puzzle in puzzles) {
    final name = puzzle.openingName?.trim();
    if (name == null || name.isEmpty) continue;
    counts[name] = (counts[name] ?? 0) + 1;
  }
  final sorted = counts.entries.toList()
    ..sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
  return sorted.map((e) => e.key).toList(growable: false);
}

bool _matchesPhase(int ply, PuzzlePhaseFilter phase) {
  return switch (phase) {
    PuzzlePhaseFilter.all => true,
    PuzzlePhaseFilter.opening => ply >= 1 && ply <= 20,
    PuzzlePhaseFilter.middlegame => ply >= 21 && ply <= 50,
    PuzzlePhaseFilter.endgame => ply >= 51,
  };
}

bool _matchesSide(String userColor, PuzzleSideFilter side) {
  return switch (side) {
    PuzzleSideFilter.all => true,
    PuzzleSideFilter.white => userColor.trim().toLowerCase() == 'white',
    PuzzleSideFilter.black => userColor.trim().toLowerCase() == 'black',
  };
}

/// Applies [criteria] to [puzzles] purely and returns the matching subset.
///
/// - Multiple selected [PuzzleFilterCriteria.motifs] use OR matching.
/// - [PuzzleSeverityFilter.biggestDrops] sorts matches by `winPctDrop` descending.
/// - [PuzzleFilterCriteria.sessionLimit] caps the returned list length if set.
List<MistakePuzzle> applyPuzzleFilter(
  List<MistakePuzzle> puzzles,
  PuzzleFilterCriteria criteria,
) {
  final normalizedMotifs = criteria.motifs
      .map((m) => m.trim().toLowerCase())
      .where((m) => m.isNotEmpty)
      .toSet();
  final normalizedOpening = criteria.openingName?.trim().toLowerCase();
  final filterByOpening =
      normalizedOpening != null && normalizedOpening.isNotEmpty;

  var filtered = puzzles.where((puzzle) {
    if (normalizedMotifs.isNotEmpty) {
      final keys = extractPuzzleMotifKeys(puzzle);
      final matchesMotif = normalizedMotifs.any((selected) {
        if (selected == 'material_swing') {
          return keys.contains('material_loss') ||
              keys.contains('missed_tactics') ||
              keys.contains('material_swing');
        }
        return keys.contains(selected);
      });
      if (!matchesMotif) return false;
    }

    if (!_matchesPhase(puzzle.move.ply, criteria.phase)) {
      return false;
    }

    if (!_matchesSide(puzzle.userColor, criteria.side)) {
      return false;
    }

    if (filterByOpening) {
      final name = puzzle.openingName?.trim().toLowerCase() ?? '';
      final eco = puzzle.ecoCode?.trim().toLowerCase() ?? '';
      if (name != normalizedOpening && eco != normalizedOpening) {
        return false;
      }
    }

    if (criteria.severity == PuzzleSeverityFilter.blunders) {
      return MoveClassification.fromDbValue(puzzle.move.classification) ==
          MoveClassification.blunder;
    }
    if (criteria.severity == PuzzleSeverityFilter.misses) {
      return MoveClassification.fromDbValue(puzzle.move.classification) ==
          MoveClassification.miss;
    }

    return true;
  }).toList();

  if (criteria.severity == PuzzleSeverityFilter.biggestDrops) {
    filtered.sort((a, b) => b.move.winPctDrop.compareTo(a.move.winPctDrop));
  }

  final limit = criteria.sessionLimit;
  if (limit != null && limit > 0 && filtered.length > limit) {
    filtered = filtered.sublist(0, limit);
  }

  return filtered;
}
