import 'dart:convert';

import 'package:flutter/services.dart';

import '../engine/chess_rules.dart';
import '../models/opening_models.dart';

/// Offline catalog of classic opening courses and lines, with board FENs
/// computed dynamically from the standard starting position via [chess_rules].
class OpeningCatalog {
  OpeningCatalog._(this._courses);

  /// Standard chess starting FEN.
  static const String startingFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  /// Default Flutter asset path for the bundled repertoire JSON.
  static const String defaultAssetPath = 'lib/data/assets/opening_lines.json';

  /// Empty catalog (useful in fallback/error states).
  factory OpeningCatalog.empty() => OpeningCatalog._(const <OpeningCourse>[]);

  /// Parses [jsonStr] and replays every line's UCI moves via `chess_rules` to
  /// guarantee every position and FEN is 100% legal and synchronized.
  ///
  /// Throws a [FormatException] if the JSON is malformed or any move is illegal.
  factory OpeningCatalog.fromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('opening_lines.json root must be an object.');
    }

    final rawCourses = decoded['courses'];
    if (rawCourses is! List) {
      throw const FormatException('opening_lines.json missing "courses" list.');
    }

    final courses = <OpeningCourse>[];
    for (final rawCourse in rawCourses) {
      if (rawCourse is! Map<String, dynamic>) continue;
      final courseId = (rawCourse['id'] as String? ?? '').trim();
      final name = (rawCourse['name'] as String? ?? '').trim();
      final eco = (rawCourse['eco'] as String? ?? '').trim().toUpperCase();
      final side = (rawCourse['side'] as String? ?? 'white').trim().toLowerCase();
      final difficulty =
          (rawCourse['difficulty'] as String? ?? 'Beginner').trim();
      final tagline = (rawCourse['tagline'] as String? ?? '').trim();
      final isWhiteCourse = side == 'white';

      final rawLines = rawCourse['lines'];
      if (rawLines is! List || rawLines.isEmpty) {
        throw FormatException('Course "$courseId" has no lines.');
      }

      final lines = <OpeningLine>[];
      for (final rawLine in rawLines) {
        if (rawLine is! Map<String, dynamic>) continue;
        final lineId = (rawLine['id'] as String? ?? '').trim();
        final lineName = (rawLine['name'] as String? ?? '').trim();
        final description = (rawLine['description'] as String? ?? '').trim();
        final rawMoves = rawLine['moves'];
        if (rawMoves is! List || rawMoves.isEmpty) {
          throw FormatException('Line "$lineId" in "$courseId" has no moves.');
        }

        final steps = <OpeningStep>[];
        var currentFen = startingFen;
        for (var i = 0; i < rawMoves.length; i++) {
          final rawMove = rawMoves[i];
          if (rawMove is! Map<String, dynamic>) {
            throw FormatException(
              'Invalid move entry at index $i in line "$lineId".',
            );
          }
          final ply = i + 1;
          final uci = (rawMove['uci'] as String? ?? '').trim().toLowerCase();
          final jsonSan = (rawMove['san'] as String? ?? '').trim();
          final idea = (rawMove['idea'] as String? ?? '').trim();

          final nextFen = applyUciMoveRules(currentFen, uci);
          if (nextFen == null) {
            throw FormatException(
              'Illegal UCI move "$uci" at ply $ply in line "$lineId" '
              '(FEN: $currentFen).',
            );
          }
          final computedSan = uciToSanRules(currentFen, uci) ?? jsonSan;
          final isWhiteMove = ply.isOdd;
          final isUserMove = isWhiteCourse ? isWhiteMove : !isWhiteMove;

          steps.add(
            OpeningStep(
              ply: ply,
              uci: uci,
              san: jsonSan.isNotEmpty ? jsonSan : computedSan,
              fenBefore: currentFen,
              fenAfter: nextFen,
              idea: idea,
              isUserMove: isUserMove,
            ),
          );
          currentFen = nextFen;
        }

        lines.add(
          OpeningLine(
            id: lineId,
            name: lineName,
            description: description,
            steps: List<OpeningStep>.unmodifiable(steps),
          ),
        );
      }

      courses.add(
        OpeningCourse(
          id: courseId,
          name: name,
          eco: eco,
          side: side,
          difficulty: difficulty,
          tagline: tagline,
          lines: List<OpeningLine>.unmodifiable(lines),
        ),
      );
    }

    return OpeningCatalog._(List<OpeningCourse>.unmodifiable(courses));
  }

  /// Loads and parses the bundled offline opening repertoire from Flutter assets.
  static Future<OpeningCatalog> loadFromAssets({
    String assetPath = defaultAssetPath,
    AssetBundle? bundle,
  }) async {
    final source = bundle ?? rootBundle;
    final raw = await source.loadString(assetPath);
    return OpeningCatalog.fromJsonString(raw);
  }

  final List<OpeningCourse> _courses;

  /// All curated opening courses.
  List<OpeningCourse> get courses => _courses;

  /// Returns courses filtered by [side] (`'white'`, `'black'`, or `null`/`'all'`).
  List<OpeningCourse> coursesForSide(String? side) {
    final normalized = side?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty || normalized == 'all') {
      return _courses;
    }
    return _courses
        .where((c) => c.side.toLowerCase() == normalized)
        .toList(growable: false);
  }

  /// Finds a course by exact [id], or `null` if not present.
  OpeningCourse? findById(String id) {
    final target = id.trim().toLowerCase();
    for (final course in _courses) {
      if (course.id.toLowerCase() == target) return course;
    }
    return null;
  }

  /// Matches a user's analyzed game opening ([ecoCode] and/or [openingName])
  /// to a bundled trainable [OpeningCourse], or returns `null` if no course
  /// corresponds to that opening.
  OpeningCourse? findMatchingCourse(String? ecoCode, String? openingName) {
    if (_courses.isEmpty) return null;

    final normalizedName = (openingName ?? '').trim().toLowerCase();
    final normalizedEco = (ecoCode ?? '').trim().toUpperCase();

    // 1. Direct or keyword match on opening name (most accurate).
    if (normalizedName.isNotEmpty) {
      for (final course in _courses) {
        final courseName = course.name.toLowerCase();
        if (normalizedName.contains(courseName) ||
            courseName.contains(normalizedName)) {
          return course;
        }
      }

      const keywordToCourseId = <String, String>{
        'italian': 'italian_game',
        'giuoco': 'italian_game',
        'two knights': 'italian_game',
        'evans gambit': 'italian_game',
        'london': 'london_system',
        'queen\'s gambit declined': 'qgd_black',
        'queens gambit declined': 'qgd_black',
        'ragozin': 'qgd_black',
        'queen\'s gambit accepted': 'qga_black',
        'queens gambit accepted': 'qga_black',
        'semi-slav': 'slav_defense',
        'semi slav': 'slav_defense',
        'slav': 'slav_defense',
        'queen\'s gambit': 'queens_gambit',
        'queens gambit': 'queens_gambit',
        'ruy lopez': 'ruy_lopez',
        'spanish': 'ruy_lopez',
        'scotch': 'scotch_game',
        'vienna': 'vienna_game',
        'king\'s gambit': 'kings_gambit',
        'kings gambit': 'kings_gambit',
        'falkbeer': 'kings_gambit',
        'alapin': 'anti_sicilian',
        'rossolimo': 'anti_sicilian',
        'catalan': 'catalan_opening',
        'english': 'english_opening',
        'reti': 'reti_opening',
        'réti': 'reti_opening',
        'king\'s indian attack': 'reti_opening',
        'petrov': 'petrov_defense',
        'petroff': 'petrov_defense',
        'russian game': 'petrov_defense',
        'sicilian': 'sicilian_defense',
        'french': 'french_defense',
        'caro-kann': 'caro_kann',
        'caro kann': 'caro_kann',
        'nimzo-indian': 'nimzo_indian',
        'nimzo indian': 'nimzo_indian',
        'queen\'s indian': 'queens_indian',
        'queens indian': 'queens_indian',
        'bogo-indian': 'queens_indian',
        'bogo indian': 'queens_indian',
        'grunfeld': 'grunfeld_defense',
        'grünfeld': 'grunfeld_defense',
        'benko': 'benoni_benko',
        'benoni': 'benoni_benko',
        'dutch': 'dutch_defense',
        'king\'s indian': 'kings_indian',
        'kings indian': 'kings_indian',
        'scandinavian': 'scandinavian_defense',
        'center counter': 'scandinavian_defense',
        'pirc': 'pirc_alekhine',
        'alekhine': 'pirc_alekhine',
        'modern defense': 'pirc_alekhine',
      };

      for (final entry in keywordToCourseId.entries) {
        if (normalizedName.contains(entry.key)) {
          final match = findById(entry.value);
          if (match != null) return match;
        }
      }
    }

    // 2. Exact ECO code match.
    if (normalizedEco.isNotEmpty) {
      for (final course in _courses) {
        if (course.eco.toUpperCase() == normalizedEco) {
          return course;
        }
      }

      // 3. ECO family range match.
      final rangeId = _courseIdForEcoRange(normalizedEco);
      if (rangeId != null) {
        return findById(rangeId);
      }
    }

    return null;
  }

  static String? _courseIdForEcoRange(String eco) {
    if (eco.length < 3) return null;
    final letter = eco[0];
    final numPart = int.tryParse(eco.substring(1, 3));
    if (numPart == null) return null;

    if (letter == 'A') {
      if (numPart >= 4 && numPart <= 9) return 'reti_opening';
      if (numPart >= 10 && numPart <= 39) return 'english_opening';
      if (numPart >= 56 && numPart <= 79) return 'benoni_benko';
      if (numPart >= 80 && numPart <= 99) return 'dutch_defense';
    } else if (letter == 'B') {
      if (numPart == 1) return 'scandinavian_defense';
      if (numPart >= 2 && numPart <= 9) return 'pirc_alekhine';
      if (numPart >= 10 && numPart <= 19) return 'caro_kann';
      if (numPart >= 20 && numPart <= 99) return 'sicilian_defense';
    } else if (letter == 'C') {
      if (numPart >= 0 && numPart <= 19) return 'french_defense';
      if (numPart >= 25 && numPart <= 29) return 'vienna_game';
      if (numPart >= 30 && numPart <= 39) return 'kings_gambit';
      if (numPart >= 42 && numPart <= 43) return 'petrov_defense';
      if (numPart >= 44 && numPart <= 45) return 'scotch_game';
      if (numPart >= 50 && numPart <= 59) return 'italian_game';
      if (numPart >= 60 && numPart <= 99) return 'ruy_lopez';
    } else if (letter == 'D') {
      if (numPart == 2) return 'london_system';
      if (numPart >= 10 && numPart <= 19) return 'slav_defense';
      if (numPart >= 20 && numPart <= 29) return 'qga_black';
      if (numPart >= 6 && numPart <= 69) return 'queens_gambit';
      if (numPart >= 70 && numPart <= 99) return 'grunfeld_defense';
    } else if (letter == 'E') {
      if (numPart >= 0 && numPart <= 9) return 'catalan_opening';
      if (numPart >= 11 && numPart <= 19) return 'queens_indian';
      if (numPart >= 20 && numPart <= 59) return 'nimzo_indian';
      if (numPart >= 60 && numPart <= 99) return 'kings_indian';
    }
    return null;
  }
}
