import 'dart:convert';

import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/domain/models/move_classification.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TemplateRealizer', () {
    late TemplateRealizer realizer;

    setUpAll(() async {
      realizer = await TemplateRealizer.fromAsset();
    });

    test(
        'bundled coach_templates.json has valid prefixes, >= 3 variations per key, and zero leaked placeholders',
        () async {
      final rawJson =
          await rootBundle.loadString(TemplateRealizer.defaultAssetPath);
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;

      expect(decoded, isNotEmpty);
      expect(realizer.keys, contains('book:book'));
      expect(realizer.keys, contains('blunder:hangs_piece'));
      expect(realizer.keys, contains('best:finds_fork'));
      expect(realizer.keys, contains('default:default'));

      final validPrefixes = <String>{
        'default',
        ...MoveClassification.values.map((c) => c.dbValue),
      };
      final placeholderPattern = RegExp(r'\{[a-zA-Z0-9_]+\}');

      for (final entry in decoded.entries) {
        final key = entry.key;
        final parts = key.split(':');
        expect(
          parts.length,
          2,
          reason: 'Template key "$key" must follow "<prefix>:<motif>" format',
        );
        expect(
          validPrefixes.contains(parts.first),
          isTrue,
          reason:
              'Template key "$key" has invalid/orphaned prefix "${parts.first}"',
        );

        final variants = entry.value;
        expect(
          variants,
          isA<List<dynamic>>(),
          reason: 'Template key "$key" must map to a list of strings',
        );
        final list = (variants as List<dynamic>)
            .whereType<String>()
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty)
            .toList();
        expect(
          list.length,
          greaterThanOrEqualTo(3),
          reason: 'Template key "$key" must have >= 3 non-empty variations',
        );

        // Verify realizing every variation of this key leaks zero {placeholder}
        // tokens.
        final singleKeyRealizer = TemplateRealizer(<String, List<String>>{
          'default:default': list,
        });
        for (var i = 0; i < list.length; i++) {
          final rendered = singleKeyRealizer.realize(
            classification: MoveClassification.best,
            fact: const MotifFact(
              motif: MotifType.positionalFallback,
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
              refutationSan: 'Nxh5',
              positionalTag: PositionalTags.castled,
              openingName: 'Sicilian Defense',
              ecoCode: 'B20',
            ),
            gameId: 0,
            ply: i,
          );
          expect(rendered, isNotEmpty, reason: 'Empty render for $key[$i]');
          expect(
            placeholderPattern.hasMatch(rendered),
            isFalse,
            reason: 'Leaked placeholder in $key[$i]: $rendered',
          );
          expect(
            rendered.contains('{') || rendered.contains('}'),
            isFalse,
            reason: 'Stray brace in $key[$i]: $rendered',
          );
        }
      }

      // Verify blunder:discovered_attack copy never praises a blunder.
      final blunderDiscovered =
          (decoded['blunder:discovered_attack'] as List<dynamic>).cast<String>();
      for (final variant in blunderDiscovered) {
        expect(
          variant.toLowerCase(),
          isNot(contains('unleashes')),
          reason: 'Contradictory blunder copy: $variant',
        );
      }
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

      // Crucial regression check: default:{motif} MUST win over {cls}:default!
      final motifBeatsClassDefault = minimal.realize(
        classification: MoveClassification.great,
        fact: const MotifFact(
          motif: MotifType.trappedPiece,
          piece: 'N',
          square: 'h8',
          playedSan: 'g6',
        ),
        gameId: 1,
        ply: 5,
      );
      expect(motifBeatsClassDefault, 'Motif fallback for knight on h8.');
    });

    test('bundled templates reach default:{motif} instead of {cls}:default', () {
      // `good:finds_fork` does not exist, while both `good:default` and
      // `default:finds_fork` exist. The motif-specific template must win.
      final text = realizer.realize(
        classification: MoveClassification.good,
        fact: const MotifFact(
          motif: MotifType.findsFork,
          piece: 'N',
          square: 'c7',
          targetPiece: 'K',
          targetSquare: 'e8',
          secondaryTargetPiece: 'R',
          secondaryTargetSquare: 'a8',
          playedSan: 'Nc7+',
        ),
        gameId: 1,
        ply: 1,
      );
      expect(text.toLowerCase(), anyOf(contains('fork'), contains('knight')));
      expect(text, isNot(contains('well balanced')));
    });

    test('renders directional discovered attack variants and legacy fallback',
        () {
      final findsText = realizer.realize(
        classification: MoveClassification.best,
        fact: const MotifFact(
          motif: MotifType.findsDiscoveredAttack,
          piece: 'R',
          square: 'e1',
          targetPiece: 'K',
          targetSquare: 'e8',
          playedSan: 'Nd6+',
        ),
        gameId: 1,
        ply: 0,
      );
      expect(
        findsText.toLowerCase(),
        anyOf(
          contains('discovered attack'),
          contains('clears the line'),
          contains('uncovering'),
        ),
      );
      expect(findsText.toLowerCase(), isNot(contains('allows')));
      expect(findsText.toLowerCase(), isNot(contains('misses')));

      final allowsText = realizer.realize(
        classification: MoveClassification.blunder,
        fact: const MotifFact(
          motif: MotifType.allowsDiscoveredAttack,
          piece: 'R',
          square: 'e8',
          targetPiece: 'K',
          targetSquare: 'e1',
          playedSan: 'a3',
          bestSan: 'Kf1',
        ),
        gameId: 1,
        ply: 0,
      );
      expect(
        allowsText.toLowerCase(),
        anyOf(contains('discovered attack'), contains('uncovers')),
      );
      expect(allowsText.toLowerCase(), isNot(contains('best move')));

      final missedText = realizer.realize(
        classification: MoveClassification.miss,
        fact: const MotifFact(
          motif: MotifType.missedDiscoveredAttack,
          piece: 'R',
          square: 'e1',
          targetPiece: 'K',
          targetSquare: 'e8',
          playedSan: 'a3',
          bestSan: 'Nd6+',
        ),
        gameId: 1,
        ply: 0,
      );
      expect(
        missedText.toLowerCase(),
        anyOf(contains('discovered attack'), contains('cleared the line')),
      );

      // Legacy DB row with `discovered_attack` still renders cleanly.
      final legacyText = realizer.realize(
        classification: MoveClassification.mistake,
        fact: const MotifFact(
          motif: MotifType.discoveredAttack,
          piece: 'R',
          square: 'e8',
          targetPiece: 'K',
          targetSquare: 'e1',
          playedSan: 'a3',
          bestSan: 'Kf1',
        ),
        gameId: 1,
        ply: 0,
      );
      expect(legacyText, isNotEmpty);
      expect(legacyText.contains('{'), isFalse);
    });

    test('renders accurate gain vs loss phrasing for material_swing', () {
      // Negative delta on blunder/mistake -> loss phrasing, never "-3" or "wins".
      for (var ply = 0; ply < 3; ply++) {
        final lossText = realizer.realize(
          classification: MoveClassification.mistake,
          fact: const MotifFact(
            motif: MotifType.materialSwing,
            materialDelta: -3,
            playedSan: 'Qh5',
            bestSan: 'Nc3',
          ),
          gameId: 2,
          ply: ply,
        );
        expect(lossText, isNot(contains('-3')));
        expect(lossText.toLowerCase(), isNot(contains('wins')));
        expect(
          lossText.toLowerCase(),
          anyOf(contains('loses'), contains('drops'), contains('costs')),
        );
      }

      // Positive delta on mistake -> missed gain phrasing, never "drops" or "loses".
      for (var ply = 0; ply < 3; ply++) {
        final missedGainText = realizer.realize(
          classification: MoveClassification.mistake,
          fact: const MotifFact(
            motif: MotifType.materialSwing,
            materialDelta: 3,
            playedSan: 'a3',
            bestSan: 'Nxe5',
          ),
          gameId: 2,
          ply: ply,
        );
        expect(missedGainText, isNot(contains('-3')));
        expect(missedGainText.toLowerCase(), isNot(contains('drops')));
        expect(missedGainText.toLowerCase(), isNot(contains('loses')));
        expect(
          missedGainText.toLowerCase(),
          anyOf(contains('won'), contains('picked up'), contains('gain')),
        );
      }

      // Negative delta on great move -> defensive/damage-limiting phrasing, never "ahead by" or "wins".
      for (var ply = 0; ply < 3; ply++) {
        final sacText = realizer.realize(
          classification: MoveClassification.great,
          fact: const MotifFact(
            motif: MotifType.materialSwing,
            materialDelta: -2,
            playedSan: 'Bxf7+',
            bestSan: 'Bxf7+',
          ),
          gameId: 3,
          ply: ply,
        );
        expect(sacText, isNot(contains('-2')));
        expect(sacText.toLowerCase(), isNot(contains('ahead by')));
        expect(
          sacText.toLowerCase(),
          anyOf(
            contains('gives up'),
            contains('concedes'),
            contains('limits the damage'),
          ),
        );
      }

      // Positive delta on best move -> winning phrasing.
      for (var ply = 0; ply < 3; ply++) {
        final winText = realizer.realize(
          classification: MoveClassification.best,
          fact: const MotifFact(
            motif: MotifType.materialSwing,
            materialDelta: 4,
            playedSan: 'Qxd5',
            bestSan: 'Qxd5',
          ),
          gameId: 3,
          ply: ply,
        );
        expect(winText, isNot(contains('-4')));
        expect(
          winText.toLowerCase(),
          anyOf(contains('wins'), contains('ahead by')),
        );
      }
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
          '5. Great sacrifice',
          MoveClassification.great,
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

    test('never leaks placeholders across all classifications, motifs, and deltas',
        () {
      for (final cls in MoveClassification.values) {
        for (final motif in MotifType.values) {
          for (final delta in const [-3, 0, 3]) {
            for (var ply = 0; ply < 3; ply++) {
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
                  materialDelta: delta,
                  playedSan: 'Ne5',
                  bestSan: 'Nd5',
                  refutationSan: delta < 0 ? 'Nxh5' : null,
                  positionalTag: PositionalTags.castled,
                  openingName: 'Sicilian Defense',
                  ecoCode: 'B20',
                ),
                gameId: 7,
                ply: ply,
              );
              expect(text, isNotEmpty);
              expect(
                text.contains('{'),
                isFalse,
                reason: '$cls:$motif (delta=$delta) -> $text',
              );
              expect(
                text.contains('}'),
                isFalse,
                reason: '$cls:$motif (delta=$delta) -> $text',
              );
              expect(
                text.contains('-3'),
                isFalse,
                reason: 'Negative literal leaked for $cls:$motif -> $text',
              );
            }
          }
        }
      }
    });

    test('rewrites second-person pronouns cleanly when isUserMove is false', () {
      const blunderFact = MotifFact(
        motif: MotifType.hangsPiece,
        piece: 'Q',
        square: 'h5',
        materialDelta: -9,
        playedSan: 'Qh5',
        bestSan: 'Nc3',
        refutationSan: 'Nxh5',
      );

      // User move keeps second-person phrasing.
      final userText = realizer.realize(
        classification: MoveClassification.blunder,
        fact: blunderFact,
        gameId: 0,
        ply: 0,
        isUserMove: true,
      );
      expect(userText.toLowerCase(), contains('your queen'));

      // Opponent move rewrites "your" -> "their" and never says "your queen".
      final oppText = realizer.realize(
        classification: MoveClassification.blunder,
        fact: blunderFact,
        gameId: 0,
        ply: 0,
        isUserMove: false,
        moverLabel: 'Black',
      );
      expect(oppText.toLowerCase(), contains('their queen'));
      expect(oppText.toLowerCase(), isNot(contains('your')));

      // Capitalized "You" rewrites to moverLabel (or "Opponent" when omitted).
      final custom = TemplateRealizer.fromJsonString('''
      {
        "blunder:default": [
          "You hung your piece, which keeps you in trouble; after the trade, you lose material."
        ]
      }
      ''');
      final withLabel = custom.realize(
        classification: MoveClassification.blunder,
        fact: blunderFact,
        gameId: 0,
        ply: 0,
        isUserMove: false,
        moverLabel: 'White',
      );
      expect(
        withLabel,
        'White hung their piece, which keeps them in trouble; after the trade, they lose material.',
      );

      final withDefaultActor = custom.realize(
        classification: MoveClassification.blunder,
        fact: blunderFact,
        gameId: 0,
        ply: 0,
        isUserMove: false,
      );
      expect(withDefaultActor, startsWith('Opponent hung their piece'));

      // Verify NO bundled template leaks subject/object "you", inverted
      // "the enemy"/"the opponent's", or user-sympathy exclamations when
      // isUserMove == false.
      final leakedYou = RegExp(r'\byou\b', caseSensitive: false);
      final leakedEnemyPhrase = RegExp(
        r"\b(the enemy|enemy|the opponent's|their opponent's)\s",
        caseSensitive: false,
      );
      final leakedSympathy = RegExp(
        r'(heartbreaking miss|ouch[!—]|so close!|danger!)',
        caseSensitive: false,
      );
      for (final cls in MoveClassification.values) {
        for (final motif in MotifType.values) {
          for (var ply = 0; ply < 3; ply++) {
            final rendered = realizer.realize(
              classification: cls,
              fact: MotifFact(
                motif: motif,
                piece: 'R',
                square: 'e1',
                targetPiece: 'K',
                targetSquare: 'e8',
                secondaryTargetPiece: 'Q',
                secondaryTargetSquare: 'd8',
                mateIn: 2,
                materialDelta: -3,
                playedSan: 'Re1',
                bestSan: 'Rd1',
                refutationSan: 'Rd8',
                positionalTag: PositionalTags.castled,
              ),
              gameId: 1,
              ply: ply,
              isUserMove: false,
              moverLabel: 'Black',
            );
            expect(
              leakedYou.hasMatch(rendered),
              isFalse,
              reason: 'Second-person "you" leaked for $cls:$motif -> $rendered',
            );
            expect(
              leakedEnemyPhrase.hasMatch(rendered),
              isFalse,
              reason:
                  'Inverted enemy/opponent phrase leaked for $cls:$motif -> $rendered',
            );
            expect(
              leakedSympathy.hasMatch(rendered),
              isFalse,
              reason:
                  'User-sympathy exclamation leaked for $cls:$motif -> $rendered',
            );
          }
        }
      }
    });

    test(
        'positional_fallback prioritizes {cls}:positional_fallback and {cls}:default over default:positional_fallback and names {best}',
        () {
      // 1. Custom map without {cls}:positional_fallback: {cls}:default MUST win
      // over default:positional_fallback.
      final fallbackChain = TemplateRealizer.fromJsonString('''
      {
        "blunder:default": ["Blunder! {played} loses; {best} was needed."],
        "default:positional_fallback": ["Neutral: {played} shapes the position."]
      }
      ''');
      final resolved = fallbackChain.realize(
        classification: MoveClassification.blunder,
        fact: const MotifFact(
          motif: MotifType.positionalFallback,
          playedSan: 'h3',
          bestSan: 'Nf3',
          positionalTag: PositionalTags.kingSafety,
        ),
        gameId: 0,
        ply: 0,
      );
      expect(resolved, contains('Blunder!'));
      expect(resolved, contains('knight to f3'));
      expect(resolved, isNot(contains('Neutral:')));

      // 2. Bundled templates for blunder, mistake, miss, and great with
      // positionalFallback never fall through to bland default:positional_fallback
      // and always name {best}.
      for (final cls in const [
        MoveClassification.blunder,
        MoveClassification.mistake,
        MoveClassification.miss,
        MoveClassification.great,
      ]) {
        for (var ply = 0; ply < 3; ply++) {
          final rendered = realizer.realize(
            classification: cls,
            fact: const MotifFact(
              motif: MotifType.positionalFallback,
              playedSan: 'a3',
              bestSan: 'Nf3',
              positionalTag: PositionalTags.generic,
            ),
            gameId: 2,
            ply: ply,
          );
          expect(
            rendered.toLowerCase(),
            contains('knight to f3'),
            reason: '$cls:positional_fallback[$ply] must name {best}: $rendered',
          );
          expect(
            rendered,
            isNot(contains('shapes the position')),
            reason:
                '$cls:positional_fallback[$ply] fell through to neutral fallback: $rendered',
          );
          expect(
            rendered,
            isNot(contains('adjusts the board')),
            reason:
                '$cls:positional_fallback[$ply] fell through to neutral fallback: $rendered',
          );
        }
      }
    });

    test(
        'inverts opponent/enemy references to "your" and neutralizes sympathy exclamations on opponent moves',
        () {
      final custom = TemplateRealizer.fromJsonString('''
      {
        "blunder:missed_mate": [
          "Heartbreaking miss! {best} trapped the enemy king.",
          "Ouch! {played} let the opponent's queen escape.",
          "So close! Danger! Enemy rook on {square} survives."
        ]
      }
      ''');

      const fact = MotifFact(
        motif: MotifType.missedMate,
        square: 'a8',
        playedSan: 'Qh5',
        bestSan: 'Qh7#',
      );

      final v0 = custom.realize(
        classification: MoveClassification.blunder,
        fact: fact,
        gameId: 0,
        ply: 0,
        isUserMove: false,
        moverLabel: 'Black',
      );
      expect(v0, 'Missed chance! queen to h7 with checkmate trapped your king.');

      final v1 = custom.realize(
        classification: MoveClassification.blunder,
        fact: fact,
        gameId: 0,
        ply: 1,
        isUserMove: false,
        moverLabel: 'Black',
      );
      expect(v1, 'Blunder! queen to h5 let your queen escape.');

      final v2 = custom.realize(
        classification: MoveClassification.blunder,
        fact: fact,
        gameId: 0,
        ply: 2,
        isUserMove: false,
        moverLabel: 'Black',
      );
      expect(v2, 'Missed opportunity! Tactical blunder! your rook on a8 survives.');
    });

    test('renders {refutation} slot with humanized SAN and safe fallback', () {
      final custom = TemplateRealizer.fromJsonString('''
      {
        "blunder:hangs_piece": [
          "Blunder! {played} runs into {refutation} ({refutationSan})."
        ]
      }
      ''');

      final withRef = custom.realize(
        classification: MoveClassification.blunder,
        fact: const MotifFact(
          motif: MotifType.hangsPiece,
          piece: 'Q',
          square: 'h5',
          playedSan: 'Qh5',
          refutationSan: 'Nxh5',
        ),
        gameId: 0,
        ply: 0,
      );
      expect(
        withRef,
        'Blunder! queen to h5 runs into knight takes on h5 (Nxh5).',
      );

      final withoutRef = custom.realize(
        classification: MoveClassification.blunder,
        fact: const MotifFact(
          motif: MotifType.hangsPiece,
          piece: 'Q',
          square: 'h5',
          playedSan: 'Qh5',
        ),
        gameId: 0,
        ply: 0,
      );
      expect(withoutRef, contains("the opponent's reply"));
      expect(withoutRef.contains('{'), isFalse);
    });

    test('renders all new motifs and castling gerund grammar cleanly', () {
      final newMotifCases = <(MoveClassification, MotifFact, String)>[
        (
          MoveClassification.miss,
          const MotifFact(
            motif: MotifType.missedFreePiece,
            piece: 'N',
            square: 'e5',
            targetPiece: 'N',
            targetSquare: 'e5',
            materialDelta: 3,
            playedSan: 'a3',
            bestSan: 'Rxe5',
          ),
          'knight',
        ),
        (
          MoveClassification.best,
          const MotifFact(
            motif: MotifType.findsSkewer,
            piece: 'R',
            square: 'e1',
            targetPiece: 'K',
            targetSquare: 'e5',
            secondaryTargetPiece: 'Q',
            secondaryTargetSquare: 'e8',
            playedSan: 'Re1+',
            bestSan: 'Re1+',
          ),
          'skewer',
        ),
        (
          MoveClassification.blunder,
          const MotifFact(
            motif: MotifType.allowsSkewer,
            piece: 'R',
            square: 'b8',
            targetPiece: 'K',
            targetSquare: 'b4',
            secondaryTargetPiece: 'R',
            secondaryTargetSquare: 'b1',
            playedSan: 'a3',
            bestSan: 'Kc3',
            refutationSan: 'Rb8+',
          ),
          'skewer',
        ),
        (
          MoveClassification.miss,
          const MotifFact(
            motif: MotifType.missedSkewer,
            piece: 'R',
            square: 'e1',
            targetPiece: 'K',
            targetSquare: 'e5',
            secondaryTargetPiece: 'Q',
            secondaryTargetSquare: 'e8',
            playedSan: 'a3',
            bestSan: 'Re1+',
          ),
          'skewer',
        ),
        (
          MoveClassification.mistake,
          const MotifFact(
            motif: MotifType.missedPin,
            piece: 'B',
            square: 'b5',
            targetPiece: 'N',
            targetSquare: 'c6',
            secondaryTargetPiece: 'K',
            secondaryTargetSquare: 'e8',
            playedSan: 'a3',
            bestSan: 'Bb5',
          ),
          'pin',
        ),
        (
          MoveClassification.blunder,
          const MotifFact(
            motif: MotifType.backRankMate,
            piece: 'R',
            square: 'd1',
            mateIn: 1,
            playedSan: 'a3',
            bestSan: 'g3',
            refutationSan: 'Rd1#',
          ),
          'back',
        ),
      ];

      for (final (cls, fact, expectedKeyword) in newMotifCases) {
        final rendered = realizer.realize(
          classification: cls,
          fact: fact,
          gameId: 0,
          ply: 0,
        );
        expect(rendered, isNotEmpty);
        expect(rendered.contains('{'), isFalse);
        expect(
          rendered.toLowerCase(),
          contains(expectedKeyword),
          reason: 'Expected "$expectedKeyword" in $cls:${fact.motif.value} -> $rendered',
        );
      }

      // Castling renders as gerund ("castling kingside"), never "castles kingside".
      final castleText = realizer.realize(
        classification: MoveClassification.best,
        fact: const MotifFact(
          motif: MotifType.positionalFallback,
          playedSan: 'O-O',
          bestSan: 'O-O',
          positionalTag: PositionalTags.castled,
        ),
        gameId: 0,
        ply: 0,
      );
      expect(castleText.toLowerCase(), contains('castling kingside'));
      expect(castleText.toLowerCase(), isNot(contains('castles kingside')));
    });
  });
}
