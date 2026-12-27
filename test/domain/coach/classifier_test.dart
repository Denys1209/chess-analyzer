import 'package:chess_analyzer/domain/coach/classifier.dart';
import 'package:chess_analyzer/domain/coach/eco_book.dart';
import 'package:chess_analyzer/domain/models/move_classification.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MoveClassification', () {
    test('round-trips dbValue and exposes symbols and labels', () {
      for (final value in MoveClassification.values) {
        expect(MoveClassification.fromDbValue(value.dbValue), value);
        expect(value.symbol, isNotEmpty);
        expect(value.label, isNotEmpty);
      }
      expect(MoveClassification.great.symbol, '!');
      expect(MoveClassification.inaccuracy.symbol, '?!');
      expect(MoveClassification.mistake.symbol, '?');
      expect(MoveClassification.blunder.symbol, '??');
      // Legacy persisted 'brilliant' rows map cleanly to MoveClassification.best.
      expect(
        MoveClassification.fromDbValue('brilliant'),
        MoveClassification.best,
      );
      expect(
        MoveClassification.fromDbValue('unknown_value'),
        MoveClassification.good,
      );
    });
  });

  group('EcoBook', () {
    test('loads bundled eco_openings.json with 60+ openings and looks up FENs',
        () async {
      final book = await EcoBook.loadFromAssets();
      expect(book.length, greaterThanOrEqualTo(60));

      // Italian Game: 1. e4 e5 2. Nf3 Nc6 3. Bc4
      Position pos = Chess.initial;
      for (final san in ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4']) {
        pos = pos.play(pos.parseSan(san)!);
      }
      final italian = book.lookup(pos.fen);
      expect(italian, isNotNull);
      expect(italian!.eco, 'C50');
      expect(italian.name, 'Italian Game');

      // Sicilian Najdorf: 1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 a6
      pos = Chess.initial;
      for (final san in [
        'e4',
        'c5',
        'Nf3',
        'd6',
        'd4',
        'cxd4',
        'Nxd4',
        'Nf6',
        'Nc3',
        'a6',
      ]) {
        pos = pos.play(pos.parseSan(san)!);
      }
      final najdorf = book.lookup(pos.fen);
      expect(najdorf, isNotNull);
      expect(najdorf!.eco, 'B90');
      expect(najdorf.name, contains('Najdorf'));
    });

    test('handles empty or malformed JSON gracefully', () {
      expect(EcoBook.fromJsonString('[]').length, 0);
      final single = EcoBook.fromJsonString(
        '{"rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -":{"eco":"B00","name":"King\'s Pawn"}}',
      );
      expect(single.length, 1);
      expect(
        single.lookup(
            'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1'),
        const EcoEntry(eco: 'B00', name: "King's Pawn"),
      );
      // 3-field normalization: FEN with en passant target square (`e3`)
      // matches the same ECO entry as FEN with `-`.
      expect(
        single.lookup(
            'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1'),
        const EcoEntry(eco: 'B00', name: "King's Pawn"),
      );
      expect(
        EcoBook.normalizeFenKey(
            'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1'),
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq',
      );
    });
  });

  group('MoveClassifier', () {
    const startFen =
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

    test('priority 1: Book when ecoEntry != null and ply <= 16', () {
      final result = MoveClassifier.classify(
        ply: 16,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 0.0,
        preMoveWinPct: 50.0,
        ecoEntry: const EcoEntry(eco: 'C50', name: 'Italian Game'),
      );
      expect(result, MoveClassification.book);

      // Ply 17 is past book max ply -> falls through to Best.
      final pastBook = MoveClassifier.classify(
        ply: 17,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 0.2,
        preMoveWinPct: 50.0,
        ecoEntry: const EcoEntry(eco: 'C50', name: 'Italian Game'),
      );
      expect(pastBook, MoveClassification.best);
    });

    test('sound material sacrifice classifies as Great or Best (no Brilliant)',
        () {
      // Classic Greek Gift sacrifice: White bishop on d3 captures h7 pawn (Bxh7+),
      // Black king on g8 can capture the bishop (Kxh7), losing 3 - 1 = 2 net material.
      const greekGiftFen =
          'r1bq1rk1/ppp2ppp/2n1pn2/3p4/3P4/2PBPN2/PP3PPP/RNBQ1RK1 w - - 0 8';

      expect(
        MoveClassifier.isMaterialSacrifice(
          fenBefore: greekGiftFen,
          uciMove: 'd3h7',
        ),
        isTrue,
      );

      // Sound only-move sacrifice with MultiPV gap >= 15% classifies as Great (!).
      final onlyMoveSac = MoveClassifier.classify(
        ply: 17,
        fenBefore: greekGiftFen,
        uciMove: 'd3h7',
        isWhiteMove: true,
        winPctDrop: 0.5,
        preMoveWinPct: 68.0,
        bestMoveUci: 'd3h7',
        multiPvWinPctGap: 20.0,
      );
      expect(onlyMoveSac, MoveClassification.great);

      // Sound sacrifice without a >= 15% MultiPV gap classifies as Best.
      final normalSac = MoveClassifier.classify(
        ply: 17,
        fenBefore: greekGiftFen,
        uciMove: 'd3h7',
        isWhiteMove: true,
        winPctDrop: 0.5,
        preMoveWinPct: 68.0,
        bestMoveUci: 'd3h7',
        multiPvWinPctGap: 5.0,
      );
      expect(normalSac, MoveClassification.best);

      // Unsound sacrifice classifies as Blunder.
      final unsound = MoveClassifier.classify(
        ply: 17,
        fenBefore: greekGiftFen,
        uciMove: 'd3h7',
        isWhiteMove: true,
        winPctDrop: 25.0,
        preMoveWinPct: 60.0,
        bestMoveUci: 'c1d2',
      );
      expect(unsound, MoveClassification.blunder);

      // Safe developing move is not a sacrifice.
      expect(
        MoveClassifier.isMaterialSacrifice(
          fenBefore: startFen,
          uciMove: 'e2e4',
        ),
        isFalse,
      );
    });

    test('priority 3: Great (!) when playing best move with MultiPV gap >= 15%',
        () {
      final gap = MoveClassifier.computeMultiPvGap(
        isWhiteMove: true,
        bestCpWhite: 300,
        bestMateWhite: null,
        secondBestCpWhite: 0,
        secondBestMateWhite: null,
      );
      expect(gap, isNotNull);
      expect(gap!, greaterThan(15.0));

      final great = MoveClassifier.classify(
        ply: 22,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 0.0,
        preMoveWinPct: 55.0,
        bestMoveUci: 'e2e4',
        multiPvWinPctGap: gap,
      );
      expect(great, MoveClassification.great);

      // Same gap, but player did not play best move -> not Great.
      final notBest = MoveClassifier.classify(
        ply: 22,
        fenBefore: startFen,
        uciMove: 'd2d4',
        isWhiteMove: true,
        winPctDrop: 0.5,
        preMoveWinPct: 55.0,
        bestMoveUci: 'e2e4',
        multiPvWinPctGap: gap,
      );
      expect(notBest, MoveClassification.best);
    });

    test('priority 4: Miss after opponent blunder (>= 15%) with 12% <= drop < 20%, Blunder when >= 20%',
        () {
      final miss = MoveClassifier.classify(
        ply: 30,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 14.0,
        preMoveWinPct: 75.0,
        opponentPrevWinPctDrop: 18.0,
      );
      expect(miss, MoveClassification.miss);

      // Boundary: 19.9% drop after opponent blunder -> still Miss.
      final boundaryMiss = MoveClassifier.classify(
        ply: 30,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 19.9,
        preMoveWinPct: 75.0,
        opponentPrevWinPctDrop: 18.0,
      );
      expect(boundaryMiss, MoveClassification.miss);

      // Gross blunder (>= 20% drop) after opponent error must stay Blunder,
      // never downgraded to Miss.
      final grossBlunder = MoveClassifier.classify(
        ply: 30,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 25.0,
        preMoveWinPct: 75.0,
        opponentPrevWinPctDrop: 18.0,
      );
      expect(grossBlunder, MoveClassification.blunder);

      // Opponent drop below 15% -> falls through to Mistake (14% drop).
      final mistake = MoveClassifier.classify(
        ply: 30,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 14.0,
        preMoveWinPct: 75.0,
        opponentPrevWinPctDrop: 10.0,
      );
      expect(mistake, MoveClassification.mistake);
    });

    test('horizon-effect safeguard: uciMove == bestMoveUci is never penalized',
        () {
      final bestDespiteNoise = MoveClassifier.classify(
        ply: 25,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 22.0, // Horizon noise would otherwise say Blunder!
        preMoveWinPct: 60.0,
        bestMoveUci: 'e2e4',
        opponentPrevWinPctDrop: 20.0,
      );
      expect(bestDespiteNoise, MoveClassification.best);

      final greatDespiteNoise = MoveClassifier.classify(
        ply: 25,
        fenBefore: startFen,
        uciMove: 'e2e4',
        isWhiteMove: true,
        winPctDrop: 12.0,
        preMoveWinPct: 60.0,
        bestMoveUci: 'e2e4',
        multiPvWinPctGap: 18.0,
      );
      expect(greatDespiteNoise, MoveClassification.great);
    });

    test('pin-aware SEE does not count pinned attacker as a legal sacrifice',
        () {
      // Black knight on e5 is pinned to Black king on e8 by White rook on e1.
      // White plays Bd3 -> d3 is attacked ONLY by the pinned knight on e5.
      // Because e5 cannot legally capture on d3, Bd3 is NOT a sacrifice.
      const pinnedAttackerFen = '4k3/8/8/4n3/8/8/2B5/4R1K1 w - - 0 1';
      expect(
        MoveClassifier.isMaterialSacrifice(
          fenBefore: pinnedAttackerFen,
          uciMove: 'c2d3',
        ),
        isFalse,
      );
    });

    test('priority 5: Standard Win% drop thresholds', () {
      expect(
        MoveClassifier.classifyByWinPctDrop(0.0),
        MoveClassification.best,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(0.99),
        MoveClassification.best,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(1.0),
        MoveClassification.excellent,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(2.49),
        MoveClassification.excellent,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(2.5),
        MoveClassification.good,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(4.99),
        MoveClassification.good,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(5.0),
        MoveClassification.inaccuracy,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(9.99),
        MoveClassification.inaccuracy,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(10.0),
        MoveClassification.mistake,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(19.99),
        MoveClassification.mistake,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(20.0),
        MoveClassification.blunder,
      );
      expect(
        MoveClassifier.classifyByWinPctDrop(55.0),
        MoveClassification.blunder,
      );
    });

    test('computeMultiPvGap handles mate clamp and Black perspective', () {
      final blackMateGap = MoveClassifier.computeMultiPvGap(
        isWhiteMove: false,
        bestCpWhite: null,
        bestMateWhite: -2,
        secondBestCpWhite: 0,
        secondBestMateWhite: null,
      );
      expect(blackMateGap, closeTo(50.0, 0.1));

      expect(
        MoveClassifier.computeMultiPvGap(
          isWhiteMove: true,
          bestCpWhite: 50,
          bestMateWhite: null,
          secondBestCpWhite: null,
          secondBestMateWhite: null,
        ),
        isNull,
      );
    });
  });
}
