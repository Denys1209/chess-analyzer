import 'package:chess_analyzer/core/utils/san_humanizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SanHumanizer.pieceName', () {
    test('maps uppercase, lowercase, and full piece names', () {
      expect(SanHumanizer.pieceName('K'), 'king');
      expect(SanHumanizer.pieceName('Q'), 'queen');
      expect(SanHumanizer.pieceName('R'), 'rook');
      expect(SanHumanizer.pieceName('B'), 'bishop');
      expect(SanHumanizer.pieceName('N'), 'knight');
      expect(SanHumanizer.pieceName('P'), 'pawn');
      expect(SanHumanizer.pieceName('q'), 'queen');
      expect(SanHumanizer.pieceName('Knight'), 'knight');
      expect(SanHumanizer.pieceName(''), 'piece');
      expect(SanHumanizer.pieceName('unknown'), 'unknown');
    });
  });

  group('SanHumanizer.humanizeSan', () {
    test('humanizes standard piece and pawn moves with disambiguation', () {
      expect(SanHumanizer.humanizeSan('Nf3'), 'knight to f3');
      expect(SanHumanizer.humanizeSan('Rad1'), 'a-rook to d1');
      expect(SanHumanizer.humanizeSan('Nbd2'), 'b-knight to d2');
      expect(SanHumanizer.humanizeSan('e4'), 'pawn to e4');
      expect(SanHumanizer.humanizeSan('R1d2'), '1st-rank rook to d2');
      expect(SanHumanizer.humanizeSan('R1e3'), '1st-rank rook to e3');
      expect(SanHumanizer.humanizeSan('R2xd2'), '2nd-rank rook takes on d2');
      expect(SanHumanizer.humanizeSan('R3f3'), '3rd-rank rook to f3');
      expect(SanHumanizer.humanizeSan('R4d4'), '4th-rank rook to d4');
      expect(SanHumanizer.humanizeSan('Qh4e1'), 'queen on h4 to e1');
      expect(SanHumanizer.humanizeSan('Qh4xe1+'), 'queen on h4 takes on e1 with check');
    });

    test('humanizes captures, checks, and checkmates', () {
      expect(
        SanHumanizer.humanizeSan('Bxf7+'),
        'bishop takes on f7 with check',
      );
      expect(
        SanHumanizer.humanizeSan('Qxh7#'),
        'queen takes on h7 with checkmate',
      );
      expect(SanHumanizer.humanizeSan('exd5'), 'e-pawn takes on d5');
      expect(
        SanHumanizer.humanizeSan('Nf6+!'),
        'knight to f6 with check',
      );
    });

    test('humanizes kingside and queenside castling as gerunds', () {
      expect(SanHumanizer.humanizeSan('O-O'), 'castling kingside');
      expect(SanHumanizer.humanizeSan('O-O-O'), 'castling queenside');
      expect(SanHumanizer.humanizeSan('0-0+'), 'castling kingside with check');
      expect(
        SanHumanizer.humanizeSan('O-O-O#'),
        'castling queenside with checkmate',
      );
    });

    test('humanizes promotions with and without captures and checkmate', () {
      expect(
        SanHumanizer.humanizeSan('e8=Q#'),
        'pawn promotes to queen on e8 with checkmate',
      );
      expect(
        SanHumanizer.humanizeSan('a1=N+'),
        'pawn promotes to knight on a1 with check',
      );
      expect(
        SanHumanizer.humanizeSan('exd8=Q+'),
        'e-pawn takes on d8 and promotes to queen with check',
      );
    });

    test('handles empty input gracefully', () {
      expect(SanHumanizer.humanizeSan(''), '');
      expect(SanHumanizer.humanizeSan('   '), '');
    });
  });

  group('SanHumanizer.humanizeMate', () {
    test('humanizes positive and negative mate distances', () {
      expect(SanHumanizer.humanizeMate(1), 'checkmate in 1');
      expect(SanHumanizer.humanizeMate(-1), 'checkmate in 1');
      expect(SanHumanizer.humanizeMate(2), 'checkmate in 2');
      expect(SanHumanizer.humanizeMate(-3), 'checkmate in 3');
    });
  });
}
