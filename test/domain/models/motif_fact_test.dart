import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MotifType', () {
    test('parses every canonical motif string and defaults unknown values', () {
      for (final type in MotifType.values) {
        expect(MotifType.fromValue(type.value), type);
      }
      expect(MotifType.fromValue('  ALLOWS_FORK  '), MotifType.allowsFork);
      expect(
        MotifType.fromValue('finds_discovered_attack'),
        MotifType.findsDiscoveredAttack,
      );
      expect(
        MotifType.fromValue('allows_discovered_attack'),
        MotifType.allowsDiscoveredAttack,
      );
      expect(
        MotifType.fromValue('missed_discovered_attack'),
        MotifType.missedDiscoveredAttack,
      );
      // Backward-compatible legacy value for previously persisted DB rows.
      expect(
        MotifType.fromValue('discovered_attack'),
        MotifType.discoveredAttack,
      );
      expect(MotifType.fromValue(null), MotifType.positionalFallback);
      expect(MotifType.fromValue('nonexistent'), MotifType.positionalFallback);
    });
  });

  group('MotifFact JSON serialization', () {
    test('round-trips a fully populated MotifFact through JSON and string', () {
      const fact = MotifFact(
        motif: MotifType.findsFork,
        piece: 'N',
        square: 'c7',
        targetPiece: 'K',
        targetSquare: 'e8',
        secondaryTargetPiece: 'R',
        secondaryTargetSquare: 'a8',
        mateIn: 2,
        materialDelta: 5,
        playedSan: 'Nc7+',
        bestSan: 'Nc7+',
        positionalTag: PositionalTags.generic,
        openingName: 'Italian Game',
        ecoCode: 'C50',
      );

      final map = fact.toJson();
      expect(map['motif'], 'finds_fork');
      expect(map['piece'], 'N');
      expect(map['square'], 'c7');
      expect(map['targetPiece'], 'K');
      expect(map['targetSquare'], 'e8');
      expect(map['secondaryTargetPiece'], 'R');
      expect(map['secondaryTargetSquare'], 'a8');
      expect(map['mateIn'], 2);
      expect(map['materialDelta'], 5);
      expect(map['playedSan'], 'Nc7+');
      expect(map['bestSan'], 'Nc7+');
      expect(map['positionalTag'], 'generic');
      expect(map['openingName'], 'Italian Game');
      expect(map['ecoCode'], 'C50');

      final fromMap = MotifFact.fromJson(map);
      expect(fromMap, equals(fact));
      expect(fromMap.hashCode, equals(fact.hashCode));

      final encoded = fact.toJsonString();
      final decoded = MotifFact.fromJsonString(encoded);
      expect(decoded, equals(fact));
      expect(fact.toString(), contains('finds_fork'));
    });

    test('omits null fields and handles non-map JSON fallback', () {
      const minimal = MotifFact(
        motif: MotifType.book,
        playedSan: 'e4',
        openingName: 'King Pawn Game',
        ecoCode: 'B00',
      );
      final map = minimal.toJson();
      expect(map.containsKey('mateIn'), isFalse);
      expect(map.containsKey('targetPiece'), isFalse);
      expect(MotifFact.fromJsonString(minimal.toJsonString()), equals(minimal));

      final fallback = MotifFact.fromJsonString('[]');
      expect(fallback.motif, MotifType.positionalFallback);
    });
  });
}
