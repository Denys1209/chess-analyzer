import 'package:chess_analyzer/domain/engine/chess_rules_web.dart' as web_rules;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('chess_rules_web', () {
    test('parses PGN mainline with headers, comments, variations, and castling',
        () {
      const pgn = '''
[Event "Test"]
[Result "1-0"]

1. e4 {King's Pawn} e5 2. Nf3 Nc6 (2... d6) 3. Bc4 Bc5 4. O-O \$1 Nf6 1-0
''';
      final plies = web_rules.parsePgnMainlineImpl(pgn);
      expect(plies.length, 8);
      expect(plies.first.uciMove, 'e2e4');
      expect(plies.first.sanMove, 'e4');
      expect(plies[6].uciMove, 'e1g1');
      expect(plies[6].sanMove, 'O-O');
      expect(plies.last.uciMove, 'g8f6');

      expect(web_rules.parsePgnMainlineImpl('   '), isEmpty);
    });

    test('converts standard, capture, promotion, and castling UCI moves to SAN',
        () {
      const startFen =
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      expect(web_rules.uciToSanImpl(startFen, 'g1f3'), 'Nf3');
      expect(web_rules.uciToSanImpl(startFen, 'e2e4'), 'e4');
      expect(web_rules.uciToSanImpl(startFen, 'e2e5'), isNull);
      expect(web_rules.uciToSanImpl(startFen, 'bad'), isNull);

      const castleFen =
          'r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4';
      expect(web_rules.uciToSanImpl(castleFen, 'e1g1'), 'O-O');

      const promoFen = '4k3/P7/8/8/8/8/8/4K3 w - - 0 1';
      expect(web_rules.uciToSanImpl(promoFen, 'a7a8q'), 'a8=Q');
      expect(web_rules.uciToSanImpl(promoFen, 'a7a8n'), 'a8=N');
    });

    test('applies UCI moves and generates legal moves by square accurately',
        () {
      const startFen =
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      final afterE4 = web_rules.applyUciMoveImpl(startFen, 'e2e4');
      expect(afterE4, isNotNull);
      expect(afterE4, contains(' b KQkq e3 '));
      expect(web_rules.applyUciMoveImpl(startFen, 'e2e5'), isNull);

      final legal = web_rules.legalMovesBySquareImpl(startFen);
      expect(legal['e2'], containsAll(['e3', 'e4']));
      expect(legal['g1'], containsAll(['f3', 'h3']));
      expect(legal['e1'], isNull);

      // En passant capture.
      const epFen =
          'rnbqkbnr/ppp1pppp/8/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 3';
      final afterEp = web_rules.applyUciMoveImpl(epFen, 'e5d6');
      expect(afterEp, isNotNull);
      expect(afterEp!.split(' ').first,
          'rnbqkbnr/ppp1pppp/3P4/8/8/8/PPPP1PPP/RNBQKBNR');

      // Default queen promotion when 4-char UCI is passed.
      const promoFen = '4k3/P7/8/8/8/8/8/4K3 w - - 0 1';
      final afterPromo = web_rules.applyUciMoveImpl(promoFen, 'a7a8');
      expect(afterPromo, isNotNull);
      expect(afterPromo!.startsWith('Q3k3/'), isTrue);
    });

    test('evaluates starting position, stalemate, and terminal checkmate', () {
      const startFen =
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      final startEval = web_rules.evaluatePositionSyncImpl(startFen);
      expect(startEval.bestMoveUci, isNotEmpty);
      expect(startEval.primary.pvUci, isNotEmpty);
      expect(startEval.secondary, isNotNull);

      // Stalemate: Black to move with no legal moves and not in check.
      const stalemateFen = 'k7/2K5/1Q6/8/8/8/8/8 b - - 0 1';
      final staleEval = web_rules.evaluatePositionSyncImpl(stalemateFen);
      expect(staleEval.bestMoveUci, isEmpty);
      expect(staleEval.primary.cpWhite, 0);
      expect(staleEval.primary.mateWhite, isNull);

      // Terminal checkmate position (Black mated): mateWhite == 1 (White won).
      const blackMatedFen =
          'r1bqkb1r/pppp1Qpp/2n2n2/4p3/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 0 4';
      final whiteWinEval = web_rules.evaluatePositionSyncImpl(blackMatedFen);
      expect(whiteWinEval.bestMoveUci, isEmpty);
      expect(whiteWinEval.primary.mateWhite, 1);

      // Terminal checkmate position (White mated): mateWhite == -1 (Black won).
      const whiteMatedFen =
          'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3';
      final blackWinEval = web_rules.evaluatePositionSyncImpl(whiteMatedFen);
      expect(blackWinEval.bestMoveUci, isEmpty);
      expect(blackWinEval.primary.mateWhite, -1);
    });
  });
}
