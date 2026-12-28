import 'dart:convert';

import 'package:flutter/services.dart';

import '../../core/utils/san_humanizer.dart';
import '../models/motif_fact.dart';
import '../models/move_classification.dart';

/// Deterministic plain-English coach explanation realizer.
///
/// Looks up phrasing variations in `coach_templates.json` using the fallback
/// chain:
/// 1. `"{classification}:{motif}"` (or directional `material_swing_loss` /
///    `material_swing_gain` for `material_swing`)
/// 2. `"default:{motif}"` (motif-specific explanations beat generic
///    classification fallbacks — except for `positional_fallback`, where
///    `"{classification}:default"` takes precedence over
///    `"default:positional_fallback"` so blunders/mistakes/misses never render
///    bland neutral copy)
/// 3. `"{classification}:default"`
/// 4. `"default:default"`
///
/// Selects a variation deterministically via `(gameId * 31 + ply) % length`
/// and fills all placeholders using [SanHumanizer].
class TemplateRealizer {
  TemplateRealizer(Map<String, List<String>> templates)
      : _templates = Map.unmodifiable(
          templates.map(
            (key, value) => MapEntry(key, List<String>.unmodifiable(value)),
          ),
        );

  static const String defaultAssetPath =
      'lib/data/assets/coach_templates.json';

  static final RegExp _unfilledSlotPattern = RegExp(r'\{[a-zA-Z0-9_]+\}');

  final Map<String, List<String>> _templates;

  /// Parses a JSON string representing the template bank.
  factory TemplateRealizer.fromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! Map<String, dynamic>) {
      return TemplateRealizer(const <String, List<String>>{});
    }
    final parsed = <String, List<String>>{};
    decoded.forEach((key, value) {
      if (value is List) {
        final variants = value
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
        if (variants.isNotEmpty) {
          parsed[key] = variants;
        }
      }
    });
    return TemplateRealizer(parsed);
  }

  /// Loads the bundled template bank from Flutter assets.
  static Future<TemplateRealizer> fromAsset({
    String assetPath = defaultAssetPath,
    AssetBundle? bundle,
  }) async {
    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    return TemplateRealizer.fromJsonString(raw);
  }

  /// Returns all registered template keys.
  Iterable<String> get keys => _templates.keys;

  /// Renders a natural plain-English coach sentence for the given move.
  ///
  /// When [isUserMove] is `false`, second-person phrasing (`"You"`, `"your"`,
  /// `"you"`) is rewritten to third-person perspective using [moverLabel]
  /// (e.g. `"White"`, `"Black"`, or `"Opponent"` when omitted).
  String realize({
    required MoveClassification classification,
    required MotifFact fact,
    required int gameId,
    required int ply,
    bool isUserMove = true,
    String? moverLabel,
  }) {
    final variants = _resolveVariants(classification, fact);
    final index = (gameId * 31 + ply).abs() % variants.length;
    final template = variants[index];

    final slots = _buildSlots(fact);
    var rendered = template;
    slots.forEach((key, value) {
      rendered = rendered.replaceAll('{$key}', value);
    });

    // Guarantee zero raw `{slot}` placeholders ever leak into user-facing text.
    rendered = rendered.replaceAll(_unfilledSlotPattern, '').trim();
    rendered = rendered.replaceAll(RegExp(r'\s{2,}'), ' ');
    if (!isUserMove) {
      rendered = _applyOpponentPerspective(rendered, moverLabel: moverLabel);
    }
    return _capitalizeFirst(rendered);
  }

  List<String> _resolveVariants(
    MoveClassification classification,
    MotifFact fact,
  ) {
    final clsKey = classification.dbValue;
    final motifKey = fact.motif.value;

    // For material_swing with a signed delta, prefer directional loss/gain
    // templates so negative vs positive deltas always render accurate phrasing.
    if (fact.motif == MotifType.materialSwing &&
        fact.materialDelta != null &&
        fact.materialDelta != 0) {
      final dirKey =
          fact.materialDelta! < 0 ? 'material_swing_loss' : 'material_swing_gain';

      final exactDir = _templates['$clsKey:$dirKey'];
      if (exactDir != null && exactDir.isNotEmpty) return exactDir;

      final exact = _templates['$clsKey:$motifKey'];
      if (exact != null && exact.isNotEmpty) return exact;

      final defaultDir = _templates['default:$dirKey'];
      if (defaultDir != null && defaultDir.isNotEmpty) return defaultDir;

      final motifDefault = _templates['default:$motifKey'];
      if (motifDefault != null && motifDefault.isNotEmpty) return motifDefault;
    } else if (fact.motif == MotifType.positionalFallback) {
      final exact = _templates['$clsKey:$motifKey'];
      if (exact != null && exact.isNotEmpty) return exact;

      final clsDefault = _templates['$clsKey:default'];
      if (clsDefault != null && clsDefault.isNotEmpty) return clsDefault;

      final motifDefault = _templates['default:$motifKey'];
      if (motifDefault != null && motifDefault.isNotEmpty) return motifDefault;
    } else {
      final exact = _templates['$clsKey:$motifKey'];
      if (exact != null && exact.isNotEmpty) return exact;

      final motifDefault = _templates['default:$motifKey'];
      if (motifDefault != null && motifDefault.isNotEmpty) return motifDefault;
    }

    final clsDefault = _templates['$clsKey:default'];
    if (clsDefault != null && clsDefault.isNotEmpty) return clsDefault;

    final globalDefault = _templates['default:default'];
    if (globalDefault != null && globalDefault.isNotEmpty) return globalDefault;

    return const <String>['{played} continues the game.'];
  }

  Map<String, String> _buildSlots(MotifFact fact) {
    final playedRaw = fact.playedSan?.trim() ?? '';
    final bestRaw = fact.bestSan?.trim() ?? '';
    final refutationRaw = fact.refutationSan?.trim() ?? '';
    final playedHuman =
        playedRaw.isNotEmpty ? SanHumanizer.humanizeSan(playedRaw) : 'this move';
    final bestHuman = bestRaw.isNotEmpty
        ? SanHumanizer.humanizeSan(bestRaw)
        : 'a stronger alternative';
    final refutationHuman = refutationRaw.isNotEmpty
        ? SanHumanizer.humanizeSan(refutationRaw)
        : "the opponent's reply";

    final opening = _formatOpening(fact.openingName, fact.ecoCode);
    final material = _formatMaterial(fact.materialDelta);
    final mate = SanHumanizer.humanizeMate(fact.mateIn ?? 1);

    return <String, String>{
      'played': playedHuman,
      'playedSan': playedRaw.isNotEmpty ? playedRaw : 'this move',
      'best': bestHuman,
      'bestSan': bestRaw.isNotEmpty ? bestRaw : 'the best move',
      'refutation': refutationHuman,
      'refutationSan': refutationRaw.isNotEmpty ? refutationRaw : 'the reply',
      'piece': fact.piece != null && fact.piece!.isNotEmpty
          ? SanHumanizer.pieceName(fact.piece!)
          : 'piece',
      'square': fact.square != null && fact.square!.isNotEmpty
          ? fact.square!
          : 'that square',
      'targetPiece': fact.targetPiece != null && fact.targetPiece!.isNotEmpty
          ? SanHumanizer.pieceName(fact.targetPiece!)
          : 'piece',
      'targetSquare': fact.targetSquare != null && fact.targetSquare!.isNotEmpty
          ? fact.targetSquare!
          : 'its square',
      'secondaryTargetPiece': fact.secondaryTargetPiece != null &&
              fact.secondaryTargetPiece!.isNotEmpty
          ? SanHumanizer.pieceName(fact.secondaryTargetPiece!)
          : 'piece',
      'secondaryTargetSquare': fact.secondaryTargetSquare != null &&
              fact.secondaryTargetSquare!.isNotEmpty
          ? fact.secondaryTargetSquare!
          : 'its square',
      'mate': mate,
      'material': material,
      'opening': opening,
      'positionalPhrase': _formatPositionalTag(fact.positionalTag),
    };
  }

  String _formatOpening(String? openingName, String? ecoCode) {
    final name = openingName?.trim() ?? '';
    final eco = ecoCode?.trim() ?? '';
    if (name.isNotEmpty && eco.isNotEmpty) {
      return 'the $name ($eco)';
    }
    if (name.isNotEmpty) {
      return 'the $name';
    }
    if (eco.isNotEmpty) {
      return 'opening line $eco';
    }
    return 'opening theory';
  }

  String _formatMaterial(int? delta) {
    final absVal = (delta ?? 0).abs();
    if (absVal <= 0) return 'key material';
    if (absVal == 1) return '1 point of material';
    return '$absVal points of material';
  }

  String _formatPositionalTag(String? tag) {
    switch (tag) {
      case PositionalTags.castled:
        return 'tucking your king away safely';
      case PositionalTags.developedMinor:
        return 'developing a minor piece into the game';
      case PositionalTags.passedPawn:
        return 'advancing a dangerous passed pawn';
      case PositionalTags.kingSafety:
        return 'reshaping king safety';
      case PositionalTags.generic:
      default:
        return 'adjusting piece placement';
    }
  }

  String _applyOpponentPerspective(String text, {String? moverLabel}) {
    final actor = (moverLabel != null && moverLabel.trim().isNotEmpty)
        ? moverLabel.trim()
        : 'Opponent';

    var result = text;
    // Object-position "you" after common verbs and prepositions -> "them".
    result = result.replaceAllMapped(
      RegExp(
        r'\b(keeps|kept|against|for|to|with|gives|gave|lets|let|leaves|left|puts|put|makes|made)\s+you\b',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)} them',
    );
    result = result.replaceAll(RegExp(r'\bYour\b'), 'Their');
    result = result.replaceAll(RegExp(r'\byour\b'), 'their');
    result = result.replaceAll(RegExp(r'\bYou\b'), actor);
    result = result.replaceAll(RegExp(r'\byou\b'), 'they');

    // Invert user-centric opponent/enemy references so opponent moves refer to
    // the user's pieces/king naturally as "your".
    result = result.replaceAll(
      RegExp(r"\b(the|their) opponent's ", caseSensitive: false),
      'your ',
    );
    result = result.replaceAll(
      RegExp(r'\bthe enemy ', caseSensitive: false),
      'your ',
    );
    result = result.replaceAll(
      RegExp(r'\benemy ', caseSensitive: false),
      'your ',
    );

    // Neutralize user-sympathy exclamations on opponent mistakes/blunders.
    result = result.replaceAll('Heartbreaking miss!', 'Missed chance!');
    result = result.replaceAll('Heartbreaking miss:', 'Missed chance:');
    result = result.replaceAll('Ouch!', 'Blunder!');
    result = result.replaceAll('Ouch—', 'Blunder—');
    result = result.replaceAll('So close!', 'Missed opportunity!');
    result = result.replaceAll('Hidden danger!', 'Tactical blunder!');
    result = result.replaceAll('Danger!', 'Tactical blunder!');
    return result;
  }

  String _capitalizeFirst(String text) {
    if (text.isEmpty) return text;
    return text[0].toUpperCase() + text.substring(1);
  }
}
