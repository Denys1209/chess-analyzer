import 'package:chess_analyzer/domain/engine/chess_rules_web.dart' as web_rules;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('chess_rules_web', () {
    test('does not flag ordinary defended developing moves as sacrifices', () {
      // After 1. e4 e5 2. Nf3 Nc6, White plays 3. Bb5 (or 3. Bc4):
      // Even when a piece develops to a square attacked by an equal/higher
      // enemy piece while defended, SEE loss is 0 so it is NOT a sacrifice.
      const fen =
          'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
      expect(
        web_rules.isMaterialSacrificeImpl(fenBefore: fen, uciMove: 'f1c4'),
        isFalse,
      );

      // Defended knight develops to e5? Wait: on f3 -> g5 attacked by Q on d8,
      // defended by nothing -> that WOULD be a sacrifice (3 vs 0).
      // Instead test developing Nc3 where Black's bishop on b4 attacks c3,
      // but White's b2 pawn defends c3 (equal trade: SEE loss = 3 - 3 = 0).
      const defendedDevFen =
          'rnbqk1nr/pppp1ppp/8/4p3/1b2P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
      expect(
        web_rules.isMaterialSacrificeImpl(
          fenBefore: defendedDevFen,
          uciMove: 'b1c3',
        ),
        isFalse,
      );
    });

    test('detects genuine Greek Gift sacrifice on Web (parity with native)',
        () {
      const greekGiftFen =
          'r1bq1rk1/ppp2ppp/2n1pn2/3p4/3P4/2PBPN2/PP3PPP/RNBQ1RK1 w - - 0 8';
      expect(
        web_rules.isMaterialSacrificeImpl(
          fenBefore: greekGiftFen,
          uciMove: 'd3h7',
        ),
        isTrue,
      );
    });

    test('pin-aware SEE on Web ignores pinned attacker', () {
      // Black knight on e5 is pinned to Black king on e8 by White rook on e1.
      const pinnedAttackerFen = '4k3/8/8/4n3/8/8/2B5/4R1K1 w - - 0 1';
      expect(
        web_rules.isMaterialSacrificeImpl(
          fenBefore: pinnedAttackerFen,
          uciMove: 'c2d3',
        ),
        isFalse,
      );
    });

    test('does not flag checkmate delivery as a sacrifice', () {
      const mateInOneFen =
          'r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4';
      expect(
        web_rules.isMaterialSacrificeImpl(
          fenBefore: mateInOneFen,
          uciMove: 'h5f7',
        ),
        isFalse,
      );
    });

    test('parses PGN, applies UCI moves, and evaluates terminal checkmate', () {
      final plies = web_rules.parsePgnMainlineImpl('1. e4 e5 2. Nf3 Nc6 1-0');
      expect(plies.length, 4);
      expect(plies.first.uciMove, 'e2e4');
      expect(plies.last.uciMove, 'b8c6');

      const startFen =
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      final afterE4 = web_rules.applyUciMoveImpl(startFen, 'e2e4');
      expect(afterE4, isNotNull);
      expect(web_rules.uciToSanImpl(startFen, 'g1f3'), 'Nf3');

      final legal = web_rules.legalMovesBySquareImpl(startFen);
      expect(legal['e2'], containsAll(['e3', 'e4']));

      // Terminal checkmate position (Black mated): mateWhite == 1 (White won).
      const matedFen =
          'r1bqkb1r/pppp1Qpp/2n2n2/4p3/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 0 4';
      final eval = web_rules.evaluatePositionSyncImpl(matedFen);
      expect(eval.bestMoveUci, isEmpty);
      expect(eval.primary.mateWhite, 1);
    });
  });
}
