import 'package:chess_analyzer/core/constants/piece_values.dart';
import 'package:chess_analyzer/core/utils/win_probability.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('win_probability', () {
    test('evalToWhiteCp clamps forced mates to +/-10000 and defaults to 0', () {
      expect(evalToWhiteCp(mateWhite: 3), mateCpClamp);
      expect(evalToWhiteCp(mateWhite: -2), -mateCpClamp);
      expect(evalToWhiteCp(mateWhite: 0), 0);
      expect(evalToWhiteCp(mateWhite: 0, isWhiteToMove: true), -mateCpClamp);
      expect(evalToWhiteCp(mateWhite: 0, isWhiteToMove: false), mateCpClamp);
      expect(evalToWhiteCp(mateWhite: 0, cpWhite: mateCpClamp), mateCpClamp);
      expect(evalToWhiteCp(cpWhite: 145), 145);
      expect(evalToWhiteCp(cpWhite: -320), -320);
      expect(evalToWhiteCp(), 0);
    });

    test('normalizeToWhiteCp and normalizeToWhiteMate flip sign for Black turn',
        () {
      expect(normalizeToWhiteCp(120, isWhiteToMove: true), 120);
      expect(normalizeToWhiteCp(120, isWhiteToMove: false), -120);
      expect(normalizeToWhiteCp(-85, isWhiteToMove: false), 85);

      expect(normalizeToWhiteMate(4, isWhiteToMove: true), 4);
      expect(normalizeToWhiteMate(4, isWhiteToMove: false), -4);
      expect(normalizeToWhiteMate(-2, isWhiteToMove: false), 2);
    });

    test('cpToWinPct matches logistic formula and symmetry', () {
      expect(cpToWinPct(0), closeTo(50.0, 1e-9));
      final plus100 = cpToWinPct(100);
      final minus100 = cpToWinPct(-100);
      expect(plus100, closeTo(59.10, 0.05));
      expect(plus100 + minus100, closeTo(100.0, 1e-9));
      expect(cpToWinPct(mateCpClamp), closeTo(100.0, 1e-6));
      expect(cpToWinPct(-mateCpClamp), closeTo(0.0, 1e-6));
    });

    test('playerWinPct returns White or Black perspective accurately', () {
      final whitePct = playerWinPct(200, isWhite: true);
      final blackPct = playerWinPct(200, isWhite: false);
      expect(whitePct, greaterThan(65.0));
      expect(whitePct + blackPct, closeTo(100.0, 1e-9));
    });

    test('moveAccuracy matches Chess.com exponential curve and clamps [0, 100]',
        () {
      expect(moveAccuracy(0.0), closeTo(100.0, 0.01));
      expect(moveAccuracy(-5.0), closeTo(100.0, 0.01));
      expect(moveAccuracy(1.0), closeTo(95.6, 0.2));
      expect(moveAccuracy(5.0), closeTo(79.8, 0.3));
      expect(moveAccuracy(10.0), closeTo(63.6, 0.3));
      expect(moveAccuracy(20.0), closeTo(40.0, 0.3));
      expect(moveAccuracy(100.0), closeTo(0.0, 0.01));
    });

    test('lichessGameAccuracy returns 100.0 for empty or perfect games', () {
      expect(
        lichessGameAccuracy(
          whiteWinPcts: const [50.0],
          moveAccuracies: const [],
          forWhite: true,
        ),
        100.0,
      );

      expect(
        lichessGameAccuracy(
          whiteWinPcts: const [50.0, 50.0, 50.0, 50.0, 50.0],
          moveAccuracies: const [
            (isWhite: true, accuracy: 100.0),
            (isWhite: false, accuracy: 100.0),
            (isWhite: true, accuracy: 100.0),
            (isWhite: false, accuracy: 100.0),
          ],
          forWhite: true,
        ),
        closeTo(100.0, 1e-6),
      );
    });

    test('lichessGameAccuracy penalizes isolated blunders via harmonic mean',
        () {
      // 9 perfect White moves + 1 severe blunder (10% accuracy).
      // Simple arithmetic mean would be 91.0%; Lichess harmonic+weighted mean
      // pulls it down sharply (~71.8%).
      final winPcts = <double>[50.0];
      final moves = <({bool isWhite, double accuracy})>[];
      for (var i = 0; i < 10; i++) {
        final whiteAcc = i == 5 ? 10.0 : 100.0;
        moves.add((isWhite: true, accuracy: whiteAcc));
        winPcts.add(i == 5 ? 15.0 : 50.0);
        moves.add((isWhite: false, accuracy: 100.0));
        winPcts.add(i == 5 ? 15.0 : 50.0);
      }

      final whiteAcc = lichessGameAccuracy(
        whiteWinPcts: winPcts,
        moveAccuracies: moves,
        forWhite: true,
      );
      final blackAcc = lichessGameAccuracy(
        whiteWinPcts: winPcts,
        moveAccuracies: moves,
        forWhite: false,
      );

      expect(whiteAcc, lessThan(75.0));
      expect(whiteAcc, greaterThan(45.0));
      expect(blackAcc, closeTo(100.0, 1e-6));
    });

    test('lichessGameAccuracy weights volatile phases higher than quiet phases',
        () {
      // Game A: White plays 100% during a wild tactical swing and 60% in a flat phase.
      // Game B: White plays 60% during the wild tactical swing and 100% in the flat phase.
      // Lichess volatility weighting must score Game A higher than Game B.
      final winPcts = <double>[
        50.0,
        50.0, 50.0, 50.0, 50.0, 50.0, 50.0, // quiet phase
        85.0, 20.0, 80.0, 25.0, 75.0, 30.0, // volatile phase
      ];

      final movesA = <({bool isWhite, double accuracy})>[
        for (var i = 0; i < 6; i++)
          (isWhite: i.isEven, accuracy: i.isEven ? 60.0 : 100.0),
        for (var i = 0; i < 6; i++)
          (isWhite: i.isEven, accuracy: i.isEven ? 100.0 : 100.0),
      ];
      final movesB = <({bool isWhite, double accuracy})>[
        for (var i = 0; i < 6; i++)
          (isWhite: i.isEven, accuracy: i.isEven ? 100.0 : 100.0),
        for (var i = 0; i < 6; i++)
          (isWhite: i.isEven, accuracy: i.isEven ? 60.0 : 100.0),
      ];

      final accA = lichessGameAccuracy(
        whiteWinPcts: winPcts,
        moveAccuracies: movesA,
        forWhite: true,
      );
      final accB = lichessGameAccuracy(
        whiteWinPcts: winPcts,
        moveAccuracies: movesB,
        forWhite: true,
      );

      expect(accA, greaterThan(accB));
    });

    test('lichessGameAccuracy handles 0% move accuracy without NaN or Infinity',
        () {
      final acc = lichessGameAccuracy(
        whiteWinPcts: const [50.0, 5.0, 5.0],
        moveAccuracies: const [
          (isWhite: true, accuracy: 0.0),
          (isWhite: false, accuracy: 100.0),
        ],
        forWhite: true,
      );
      expect(acc.isFinite, isTrue);
      expect(acc, closeTo(0.0, 0.1));
    });
  });

  group('PieceValues', () {
    test('returns standard material values for every piece symbol', () {
      expect(PieceValues.ofSymbol('p'), 1);
      expect(PieceValues.ofSymbol('n'), 3);
      expect(PieceValues.ofSymbol('b'), 3);
      expect(PieceValues.ofSymbol('r'), 5);
      expect(PieceValues.ofSymbol('q'), 9);
      expect(PieceValues.ofSymbol('k'), 0);
      expect(PieceValues.ofSymbol('QUEEN'), 9);
    });
  });
}
