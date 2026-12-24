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
