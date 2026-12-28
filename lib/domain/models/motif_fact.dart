import 'dart:convert';

/// Canonical tactical and positional motifs detected for an analyzed ply.
enum MotifType {
  book('book'),
  allowsMate('allows_mate'),
  backRankMate('back_rank_mate'),
  missedMate('missed_mate'),
  hangsPiece('hangs_piece'),
  missedFreePiece('missed_free_piece'),
  allowsFork('allows_fork'),
  missedFork('missed_fork'),
  findsFork('finds_fork'),
  allowsSkewer('allows_skewer'),
  findsSkewer('finds_skewer'),
  missedSkewer('missed_skewer'),
  allowsPin('allows_pin'),
  createsPin('creates_pin'),
  missedPin('missed_pin'),
  findsDiscoveredAttack('finds_discovered_attack'),
  allowsDiscoveredAttack('allows_discovered_attack'),
  missedDiscoveredAttack('missed_discovered_attack'),
  discoveredAttack('discovered_attack'),
  trappedPiece('trapped_piece'),
  materialSwing('material_swing'),
  positionalFallback('positional_fallback');

  const MotifType(this.value);

  /// Stable snake_case identifier used in JSON persistence and template keys.
  final String value;

  /// Alias for [value] matching other domain enum persistence helpers.
  String get dbValue => value;

  /// Parses a persisted snake_case [raw] string into a [MotifType].
  ///
  /// Defaults to [MotifType.positionalFallback] if unrecognized.
  static MotifType fromValue(String? raw) {
    if (raw == null) return MotifType.positionalFallback;
    final normalized = raw.trim().toLowerCase();
    for (final item in MotifType.values) {
      if (item.value == normalized) {
        return item;
      }
    }
    return MotifType.positionalFallback;
  }
}

/// Lightweight positional tags attached to [MotifType.positionalFallback] facts.
abstract final class PositionalTags {
  static const String castled = 'castled';
  static const String developedMinor = 'developed_minor';
  static const String passedPawn = 'passed_pawn';
  static const String kingSafety = 'king_safety';
  static const String generic = 'generic';

  static const Set<String> all = {
    castled,
    developedMinor,
    passedPawn,
    kingSafety,
    generic,
  };
}

/// Structured tactical or positional fact extracted for a single chess ply.
class MotifFact {
  const MotifFact({
    required this.motif,
    this.piece,
    this.square,
    this.targetPiece,
    this.targetSquare,
    this.secondaryTargetPiece,
    this.secondaryTargetSquare,
    this.mateIn,
    this.materialDelta,
    this.playedSan,
    this.bestSan,
    this.refutationSan,
    this.positionalTag,
    this.openingName,
    this.ecoCode,
  });

  final MotifType motif;
  final String? piece;
  final String? square;
  final String? targetPiece;
  final String? targetSquare;
  final String? secondaryTargetPiece;
  final String? secondaryTargetSquare;
  final int? mateIn;
  final int? materialDelta;
  final String? playedSan;
  final String? bestSan;
  final String? refutationSan;
  final String? positionalTag;
  final String? openingName;
  final String? ecoCode;

  /// Returns a copy of this [MotifFact] with selected fields replaced.
  MotifFact copyWith({
    String? refutationSan,
  }) {
    return MotifFact(
      motif: motif,
      piece: piece,
      square: square,
      targetPiece: targetPiece,
      targetSquare: targetSquare,
      secondaryTargetPiece: secondaryTargetPiece,
      secondaryTargetSquare: secondaryTargetSquare,
      mateIn: mateIn,
      materialDelta: materialDelta,
      playedSan: playedSan,
      bestSan: bestSan,
      refutationSan: refutationSan ?? this.refutationSan,
      positionalTag: positionalTag,
      openingName: openingName,
      ecoCode: ecoCode,
    );
  }

  /// Serializes this [MotifFact] to a JSON-compatible map, omitting null fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'motif': motif.value,
      if (piece != null) 'piece': piece,
      if (square != null) 'square': square,
      if (targetPiece != null) 'targetPiece': targetPiece,
      if (targetSquare != null) 'targetSquare': targetSquare,
      if (secondaryTargetPiece != null)
        'secondaryTargetPiece': secondaryTargetPiece,
      if (secondaryTargetSquare != null)
        'secondaryTargetSquare': secondaryTargetSquare,
      if (mateIn != null) 'mateIn': mateIn,
      if (materialDelta != null) 'materialDelta': materialDelta,
      if (playedSan != null) 'playedSan': playedSan,
      if (bestSan != null) 'bestSan': bestSan,
      if (refutationSan != null) 'refutationSan': refutationSan,
      if (positionalTag != null) 'positionalTag': positionalTag,
      if (openingName != null) 'openingName': openingName,
      if (ecoCode != null) 'ecoCode': ecoCode,
    };
  }

  /// Deserializes a [MotifFact] from a JSON map.
  factory MotifFact.fromJson(Map<String, dynamic> json) {
    return MotifFact(
      motif: MotifType.fromValue(json['motif'] as String?),
      piece: json['piece'] as String?,
      square: json['square'] as String?,
      targetPiece: json['targetPiece'] as String?,
      targetSquare: json['targetSquare'] as String?,
      secondaryTargetPiece: json['secondaryTargetPiece'] as String?,
      secondaryTargetSquare: json['secondaryTargetSquare'] as String?,
      mateIn: (json['mateIn'] as num?)?.toInt(),
      materialDelta: (json['materialDelta'] as num?)?.toInt(),
      playedSan: json['playedSan'] as String?,
      bestSan: json['bestSan'] as String?,
      refutationSan: json['refutationSan'] as String?,
      positionalTag: json['positionalTag'] as String?,
      openingName: json['openingName'] as String?,
      ecoCode: json['ecoCode'] as String?,
    );
  }

  /// Encodes this [MotifFact] as a JSON string suitable for SQLite storage.
  String toJsonString() => jsonEncode(toJson());

  /// Decodes a [MotifFact] from a JSON string.
  factory MotifFact.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return MotifFact.fromJson(decoded);
    }
    return const MotifFact(motif: MotifType.positionalFallback);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MotifFact &&
        other.motif == motif &&
        other.piece == piece &&
        other.square == square &&
        other.targetPiece == targetPiece &&
        other.targetSquare == targetSquare &&
        other.secondaryTargetPiece == secondaryTargetPiece &&
        other.secondaryTargetSquare == secondaryTargetSquare &&
        other.mateIn == mateIn &&
        other.materialDelta == materialDelta &&
        other.playedSan == playedSan &&
        other.bestSan == bestSan &&
        other.refutationSan == refutationSan &&
        other.positionalTag == positionalTag &&
        other.openingName == openingName &&
        other.ecoCode == ecoCode;
  }

  @override
  int get hashCode => Object.hash(
        motif,
        piece,
        square,
        targetPiece,
        targetSquare,
        secondaryTargetPiece,
        secondaryTargetSquare,
        mateIn,
        materialDelta,
        playedSan,
        bestSan,
        refutationSan,
        positionalTag,
        openingName,
        ecoCode,
      );

  @override
  String toString() => 'MotifFact(${toJson()})';
}
