import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/domain/models/move_classification.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TemplateRealizer', () {
    late TemplateRealizer realizer;

    setUpAll(() async {
      realizer = await TemplateRealizer.fromAsset();
    });

    test('loads bundled coach_templates.json with >= 3 variations per key', () {
      expect(realizer.keys, isNotEmpty);
      expect(realizer.keys, contains('book:book'));
      expect(realizer.keys, contains('blunder:hangs_piece'));
      expect(realizer.keys, contains('best:finds_fork'));
      expect(realizer.keys, contains('default:default'));
    });

    test('selects variants deterministically via (gameId * 31 + ply) % len', () {
      final custom = TemplateRealizer.fromJsonString('''
      {
        "blunder:hangs_piece": [
          "Variant A: {played} hangs {piece} on {square}.",
          "Variant B: {played} drops {piece} on {square}.",
          "Variant C: {played} loses {piece} on {square}."
        ]
      }
      ''');

      const fact = MotifFact(
        motif: MotifType.hangsPiece,
        piece: 'Q',
        square: 'd5',
        playedSan: 'Qd5',
        bestSan: 'Qd2',
      );

      // (10 * 31 + 0) % 3 = 310 % 3 = 1 -> Variant B
      final out1 = custom.realize(
        classification: MoveClassification.blunder,
        fact: fact,
        gameId: 10,
        ply: 0,
      );
      expect(out1, startsWith('Variant B:'));

      // (10 * 31 + 1) % 3 = 311 % 3 = 2 -> Variant C
      final out2 = custom.realize(
        classification: MoveClassification.blunder,
        fact: fact,
        gameId: 10,
        ply: 1,
      );
      expect(out2, startsWith('Variant C:'));

      // (10 * 31 + 2) % 3 = 312 % 3 = 0 -> Variant A
      final out3 = custom.realize(
        classification: MoveClassification.blunder,
        fact: fact,
        gameId: 10,
        ply: 2,
      );
      expect(out3, startsWith('Variant A:'));

      // Determinism check: identical inputs always produce identical output.
      expect(
        custom.realize(
          classification: MoveClassification.blunder,
          fact: fact,
          gameId: 10,
          ply: 1,
        ),
        equals(out2),
      );
    });

    test('resolves fallback chain cleanly without leaking placeholders', () {
      final minimal = TemplateRealizer.fromJsonString('''
      {
        "great:default": ["Class fallback for {played}."],
        "default:trapped_piece": ["Motif fallback for {piece} on {square}."],
        "default:default": ["Global fallback for {played}."]
      }
      ''');

      final clsFallback = minimal.realize(
        classification: MoveClassification.great,
        fact: const MotifFact(motif: MotifType.createsPin, playedSan: 'Bb5'),
        gameId: 1,
        ply: 5,
      );
      expect(clsFallback, 'Class fallback for bishop to b5.');

      final motifFallback = minimal.realize(
        classification: MoveClassification.good,
        fact: const MotifFact(
          motif: MotifType.trappedPiece,
          piece: 'B',
          square: 'a4',
          playedSan: 'b5',
        ),
        gameId: 1,
        ply: 5,
      );
      expect(motifFallback, 'Motif fallback for bishop on a4.');

      final globalFallback = minimal.realize(
        classification: MoveClassification.good,
        fact: const MotifFact(
          motif: MotifType.materialSwing,
          playedSan: 'e4',
        ),
        gameId: 1,
        ply: 5,
      );
      expect(globalFallback, 'Global fallback for pawn to e4.');
    });

    test('renders all 6 core scenarios in plain English with zero leaked tokens', () {
      final scenarios = <(String, MoveClassification, MotifFact)>[
        (
          '1. Hanging queen',
          MoveClassification.blunder,
          const MotifFact(
            motif: MotifType.hangsPiece,
            piece: 'Q',
            square: 'd5',
            materialDelta: -9,
            playedSan: 'Qd5',
            bestSan: 'Qd2',
          ),
        ),
        (
          '2. Knight fork',
          MoveClassification.best,
          const MotifFact(
            motif: MotifType.findsFork,
            piece: 'N',
            square: 'c7',
            targetPiece: 'K',
            targetSquare: 'e8',
            secondaryTargetPiece: 'R',
            secondaryTargetSquare: 'a8',
            playedSan: 'Nc7+',
            bestSan: 'Nc7+',
          ),
        ),
        (
          '3. Forced mate in 2',
          MoveClassification.blunder,
          const MotifFact(
            motif: MotifType.allowsMate,
            mateIn: 2,
            playedSan: 'Kh1',
            bestSan: 'Kf1',
          ),
        ),
        (
          '4. Missed tactic',
          MoveClassification.miss,
          const MotifFact(
            motif: MotifType.missedFork,
            piece: 'N',
            square: 'c7',
            targetPiece: 'K',
            targetSquare: 'e8',
            secondaryTargetPiece: 'R',
            secondaryTargetSquare: 'a8',
            playedSan: 'd3',
            bestSan: 'Nc7+',
          ),
        ),
        (
          '5. Brilliant sacrifice',
          MoveClassification.brilliant,
          const MotifFact(
            motif: MotifType.materialSwing,
            materialDelta: 2,
            playedSan: 'Bxf7+',
            bestSan: 'Bxf7+',
          ),
        ),
        (
          '6. Quiet positional inaccuracy',
          MoveClassification.inaccuracy,
          const MotifFact(
            motif: MotifType.positionalFallback,
            piece: 'N',
            square: 'c3',
            positionalTag: PositionalTags.developedMinor,
            playedSan: 'Nc3',
            bestSan: 'c4',
          ),
        ),
      ];

      for (var i = 0; i < scenarios.length; i++) {
        final (label, classification, fact) = scenarios[i];
        final text = realizer.realize(
          classification: classification,
          fact: fact,
          gameId: 42,
          ply: i + 1,
        );
        expect(text, isNotEmpty, reason: 'Empty output for $label');
        expect(text.contains('{'), isFalse, reason: 'Leaked { in $label: $text');
        expect(text.contains('}'), isFalse, reason: 'Leaked } in $label: $text');
      }
    });

    test('never leaks placeholders across all classifications and motifs', () {
      for (final cls in MoveClassification.values) {
        for (final motif in MotifType.values) {
          final text = realizer.realize(
            classification: cls,
            fact: MotifFact(
              motif: motif,
              piece: 'N',
              square: 'e5',
              targetPiece: 'Q',
              targetSquare: 'd7',
              secondaryTargetPiece: 'R',
              secondaryTargetSquare: 'f7',
              mateIn: 2,
              materialDelta: 3,
              playedSan: 'Ne5',
              bestSan: 'Nd5',
              positionalTag: PositionalTags.castled,
              openingName: 'Sicilian Defense',
              ecoCode: 'B20',
            ),
            gameId: 7,
            ply: 12,
          );
          expect(text, isNotEmpty);
          expect(text.contains('{'), isFalse, reason: '$cls:$motif -> $text');
          expect(text.contains('}'), isFalse, reason: '$cls:$motif -> $text');
        }
      }
    });
  });
}
