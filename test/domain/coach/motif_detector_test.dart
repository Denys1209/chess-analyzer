import 'package:chess_analyzer/domain/coach/motif_detector.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/domain/models/move_classification.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const detector = MotifDetector();

  group('MotifDetector', () {
    test('returns book motif with opening metadata for book moves', () {
      final fact = detector.detect(
        fenBefore: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        fenAfter:
            'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1',
        uciMove: 'e2e4',
        sanMove: 'e4',
        isWhiteMove: true,
        classification: MoveClassification.book,
        bestMoveUci: 'e2e4',
        bestMoveSan: 'e4',
        openingName: 'King Pawn Game',
        ecoCode: 'B00',
      );

      expect(fact.motif, MotifType.book);
      expect(fact.openingName, 'King Pawn Game');
      expect(fact.ecoCode, 'B00');
      expect(fact.playedSan, 'e4');
    });

    test('Fixture 1: detects hanging queen (hangs_piece)', () {
      // 1. e4 e5 2. Qh5?? allows 2... Nxh5 winning the undefended White queen.
      const fenBefore =
          'rnbqkb1r/pppp1ppp/5n2/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 2 3';
      const fenAfter =
          'rnbqkb1r/pppp1ppp/5n2/4p2Q/4P3/8/PPPP1PPP/RNB1KBNR b KQkq - 3 3';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'd1h5',
        sanMove: 'Qh5',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'b1c3',
        bestMoveSan: 'Nc3',
        cpEvalBefore: 20,
        cpEvalAfter: -880,
        bestPvUci: const ['b1c3', 'b8c6'],
        refutationPvUci: const ['f6h5'],
      );

      expect(fact.motif, MotifType.hangsPiece);
      expect(fact.piece, 'Q');
      expect(fact.square, 'h5');
      expect(fact.materialDelta, -9);
      expect(fact.playedSan, 'Qh5');
      expect(fact.bestSan, 'Nc3');
    });

    test('Fixture 2a: detects knight fork played (finds_fork)', () {
      const fenBefore = 'r3k2r/ppp2ppp/8/1N6/8/8/PPP2PPP/R3K2R w KQkq - 0 1';
      const fenAfter = 'r3k2r/ppN2ppp/8/8/8/8/PPP2PPP/R3K2R b KQkq - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'b5c7',
        sanMove: 'Nc7+',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'b5c7',
        bestMoveSan: 'Nc7+',
        bestPvUci: const ['b5c7', 'e8d8', 'c7a8'],
        refutationPvUci: const ['e8d8', 'c7a8'],
      );

      expect(fact.motif, MotifType.findsFork);
      expect(fact.piece, 'N');
      expect(fact.square, 'c7');
      expect(fact.targetPiece, 'K');
      expect(fact.targetSquare, 'e8');
      expect(fact.secondaryTargetPiece, 'R');
      expect(fact.secondaryTargetSquare, 'a8');
    });

    test('Fixture 2b: detects opponent knight fork allowed (allows_fork)', () {
      const fenBefore = 'r3k2r/ppp2ppp/8/8/1n6/8/PP3PPP/R3K2R w KQkq - 0 1';
      const fenAfter = 'r3k2r/ppp2ppp/8/8/1n6/P7/1P3PPP/R3K2R b KQkq - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'e1g1',
        bestMoveSan: 'O-O',
        bestPvUci: const ['e1g1', 'e8g8'],
        refutationPvUci: const ['b4c2', 'e1d2', 'c2a1'],
      );

      expect(fact.motif, MotifType.allowsFork);
      expect(fact.piece, 'N');
      expect(fact.square, 'c2');
      expect(fact.targetPiece, 'K');
      expect(fact.targetSquare, 'e1');
      expect(fact.secondaryTargetPiece, 'R');
      expect(fact.secondaryTargetSquare, 'a1');
    });

    test('Fixture 2c & 4: detects missed knight fork (missed_fork)', () {
      const fenBefore = 'r3k2r/ppp2ppp/8/1N6/8/8/PPP2PPP/R3K2R w KQkq - 0 1';
      const fenAfter = 'r3k2r/ppp2ppp/8/1N6/8/P7/1PP2PPP/R3K2R b KQkq - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.miss,
        bestMoveUci: 'b5c7',
        bestMoveSan: 'Nc7+',
        bestPvUci: const ['b5c7', 'e8d8', 'c7a8'],
        refutationPvUci: const ['e8g8'],
      );

      expect(fact.motif, MotifType.missedFork);
      expect(fact.piece, 'N');
      expect(fact.square, 'c7');
      expect(fact.targetPiece, 'K');
      expect(fact.secondaryTargetPiece, 'R');
      expect(fact.bestSan, 'Nc7+');
    });

    test('Fixture 3a: detects forced mate in 2 allowed (allows_mate)', () {
      // 1. h3?? allows 1... Rd1+ 2. Re1 Rxe1#
      const fenBefore = '3rr1k1/5ppp/8/8/8/8/4RPPP/6K1 w - - 0 1';
      const fenAfter = '3rr1k1/5ppp/8/8/8/7P/4RPP1/6K1 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'h2h3',
        sanMove: 'h3',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'e2e8',
        bestMoveSan: 'Rxe8+',
        cpEvalBefore: 0,
        mateEvalAfter: -2,
        bestPvUci: const ['e2e8', 'd8e8'],
        refutationPvUci: const ['d8d1', 'e2e1', 'e8e1'],
      );

      expect(fact.motif, MotifType.allowsMate);
      expect(fact.mateIn, 2);
      expect(fact.playedSan, 'h3');
      expect(fact.bestSan, 'Rxe8+');
    });

    test('Fixture 3b: detects missed mate in 2 (missed_mate)', () {
      // White misses 1. Rd8+ Re8 2. Rxe8#
      const fenBefore = '6k1/5ppp/8/8/8/8/4rPPP/3RR1K1 w - - 0 1';
      const fenAfter = '6k1/5ppp/8/8/8/7P/4rPP1/3RR1K1 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'h2h3',
        sanMove: 'h3',
        isWhiteMove: true,
        classification: MoveClassification.miss,
        bestMoveUci: 'd1d8',
        bestMoveSan: 'Rd8+',
        mateEvalBefore: 2,
        cpEvalAfter: 50,
        bestPvUci: const ['d1d8', 'e2e8', 'e1e8'],
        refutationPvUci: const ['e2e1', 'd1e1'],
      );

      expect(fact.motif, MotifType.missedMate);
      expect(fact.mateIn, 2);
      expect(fact.bestSan, 'Rd8+');
    });

    test('Fixture 5: great sacrifice is never misclassified as hangs_piece', () {
      // White sacrifices bishop on f7 with Bxf7+ (great move).
      const fenBefore =
          'r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7';
      const fenAfter =
          'r1bq1rk1/ppp2Bpp/2np1n2/2b1p3/4P3/2NP1N2/PPP2PPP/R1BQ1RK1 b - - 0 7';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'c4f7',
        sanMove: 'Bxf7+',
        isWhiteMove: true,
        classification: MoveClassification.great,
        bestMoveUci: 'c4f7',
        bestMoveSan: 'Bxf7+',
        cpEvalBefore: 120,
        cpEvalAfter: 130,
        bestPvUci: const ['c4f7', 'f8f7'],
        refutationPvUci: const ['f8f7'],
      );

      expect(fact.motif, isNot(MotifType.hangsPiece));
      expect(fact.motif, MotifType.materialSwing);
      expect(fact.playedSan, 'Bxf7+');
    });

    test('Fixture 6: detects quiet positional inaccuracy with positional tags',
        () {
      // 6a: developed_minor
      final devFact = detector.detect(
        fenBefore: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
        fenAfter:
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/2N5/PPPP1PPP/R1BQKBNR b KQkq - 1 2',
        uciMove: 'b1c3',
        sanMove: 'Nc3',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'g1f3',
        bestMoveSan: 'Nf3',
        bestPvUci: const ['g1f3', 'b8c6'],
        refutationPvUci: const ['g8f6'],
      );
      expect(devFact.motif, MotifType.positionalFallback);
      expect(devFact.positionalTag, PositionalTags.developedMinor);

      // 6b: castled
      final castleFact = detector.detect(
        fenBefore:
            'r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4',
        fenAfter:
            'r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQ1RK1 b kq - 5 4',
        uciMove: 'e1g1',
        sanMove: 'O-O',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'e1g1',
        bestMoveSan: 'O-O',
      );
      expect(castleFact.motif, MotifType.positionalFallback);
      expect(castleFact.positionalTag, PositionalTags.castled);

      // 6c: passed_pawn
      final passedFact = detector.detect(
        fenBefore: '6k1/5ppp/8/8/P7/8/5PPP/6K1 w - - 0 1',
        fenAfter: '6k1/5ppp/8/P7/8/8/5PPP/6K1 b - - 0 1',
        uciMove: 'a4a5',
        sanMove: 'a5',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'a4a5',
        bestMoveSan: 'a5',
      );
      expect(passedFact.motif, MotifType.positionalFallback);
      expect(passedFact.positionalTag, PositionalTags.passedPawn);

      // 6d: king_safety
      final kingSafetyFact = detector.detect(
        fenBefore: '6k1/5ppp/8/8/8/8/5PPP/6K1 w - - 0 1',
        fenAfter: '6k1/5ppp/8/8/8/7P/5PP1/6K1 b - - 0 1',
        uciMove: 'h2h3',
        sanMove: 'h3',
        isWhiteMove: true,
        classification: MoveClassification.good,
        bestMoveUci: 'g1f1',
        bestMoveSan: 'Kf1',
      );
      expect(kingSafetyFact.motif, MotifType.positionalFallback);
      expect(kingSafetyFact.positionalTag, PositionalTags.kingSafety);

      // 6e: generic
      final genericFact = detector.detect(
        fenBefore: '3r2k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1',
        fenAfter: '3r2k1/5ppp/8/8/8/8/5PPP/2R3K1 b - - 1 1',
        uciMove: 'a1c1',
        sanMove: 'Rc1',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'a1e1',
        bestMoveSan: 'Re1',
      );
      expect(genericFact.motif, MotifType.positionalFallback);
      expect(genericFact.positionalTag, PositionalTags.generic);
    });

    test('Fixture 7: detects creates_pin and allows_pin', () {
      // creates_pin: Bb5 pins Nc6 to Ke8 (d7 square is empty after ...d6).
      final createdPin = detector.detect(
        fenBefore:
            'r1bqkbnr/ppp2ppp/2np4/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 4',
        fenAfter:
            'r1bqkbnr/ppp2ppp/2np4/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 1 4',
        uciMove: 'f1b5',
        sanMove: 'Bb5',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'f1b5',
        bestMoveSan: 'Bb5',
      );
      expect(createdPin.motif, MotifType.createsPin);
      expect(createdPin.piece, 'B');
      expect(createdPin.square, 'b5');
      expect(createdPin.targetPiece, 'N');
      expect(createdPin.targetSquare, 'c6');
      expect(createdPin.secondaryTargetPiece, 'K');
      expect(createdPin.secondaryTargetSquare, 'e8');

      // allows_pin: White plays h3 allowing Bb4 pinning Nc3 to Ke1 (d2 is empty).
      final allowedPin = detector.detect(
        fenBefore:
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/2NP4/PPP2PPP/R1BQKBNR w KQkq - 0 4',
        fenAfter:
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/2NP3P/PPP2PP1/R1BQKBNR b KQkq - 0 4',
        uciMove: 'h2h3',
        sanMove: 'h3',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'g1f3',
        bestMoveSan: 'Nf3',
        refutationPvUci: const ['f8b4'],
      );
      expect(allowedPin.motif, MotifType.allowsPin);
      expect(allowedPin.piece, 'B');
      expect(allowedPin.square, 'b4');
      expect(allowedPin.targetPiece, 'N');
      expect(allowedPin.targetSquare, 'c3');
      expect(allowedPin.secondaryTargetPiece, 'K');
      expect(allowedPin.secondaryTargetSquare, 'e1');
    });

    test('Fixture 8a: detects finds_discovered_attack when player uncovers attack',
        () {
      // Moving Knight from e4 to d6 uncovers White Rook on e1 against Black King on e8.
      const fenBefore = '4k3/8/8/8/4N3/8/8/4R1K1 w - - 0 1';
      const fenAfter = '4k3/8/3N4/8/8/8/8/4R1K1 b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'e4d6',
        sanMove: 'Nd6+',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'e4d6',
        bestMoveSan: 'Nd6+',
      );

      expect(fact.motif, MotifType.findsDiscoveredAttack);
      expect(fact.piece, 'R');
      expect(fact.square, 'e1');
      expect(fact.targetPiece, 'K');
      expect(fact.targetSquare, 'e8');
    });

    test('Fixture 8b: detects allows_discovered_attack on opponent refutation',
        () {
      // White plays a3?? allowing Black ...Nd3+ uncovering Black Rook on e8 against White King on e1.
      const fenBefore = '4r1k1/8/8/4n3/8/8/P7/4K3 w - - 0 1';
      const fenAfter = '4r1k1/8/8/4n3/8/P7/8/4K3 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'e1f1',
        bestMoveSan: 'Kf1',
        bestPvUci: const ['e1f1'],
        refutationPvUci: const ['e5d3'],
      );

      expect(fact.motif, MotifType.allowsDiscoveredAttack);
      expect(fact.piece, 'R');
      expect(fact.square, 'e8');
      expect(fact.targetPiece, 'K');
      expect(fact.targetSquare, 'e1');
    });

    test('Fixture 8c: detects missed_discovered_attack in best-move PV', () {
      // White plays a3 (miss) instead of Nd6+ uncovering White Rook on e1 against Black King on e8.
      const fenBefore = '4k3/8/8/8/4N3/8/P7/4R1K1 w - - 0 1';
      const fenAfter = '4k3/8/8/8/4N3/P7/8/4R1K1 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.miss,
        bestMoveUci: 'e4d6',
        bestMoveSan: 'Nd6+',
        bestPvUci: const ['e4d6'],
        refutationPvUci: const ['e8d7'],
      );

      expect(fact.motif, MotifType.missedDiscoveredAttack);
      expect(fact.piece, 'R');
      expect(fact.square, 'e1');
      expect(fact.targetPiece, 'K');
      expect(fact.targetSquare, 'e8');
    });

    test('Fixture 9: detects trapped_piece', () {
      // White plays Rh1 attacking Black's undefended bishop on h7; g8 is blocked
      // by Black's own rook, g6 is controlled by f5, and f5 is defended by e4.
      const fenBefore = '5kr1/7b/8/5PP1/4P3/8/2K5/R7 w - - 0 1';
      const fenAfter = '5kr1/7b/8/5PP1/4P3/8/2K5/7R b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'a1h1',
        sanMove: 'Rh1',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'a1h1',
        bestMoveSan: 'Rh1',
      );

      expect(fact.motif, MotifType.trappedPiece);
      expect(fact.piece, 'B');
      expect(fact.square, 'h7');
    });

    test('Fixture 10: detects material_swing when no named tactic matches', () {
      const fenBefore = '6k1/5ppp/8/3p4/4P3/8/5PPP/6K1 w - - 0 1';
      const fenAfter = '6k1/5ppp/8/3P4/8/8/5PPP/6K1 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'e4d5',
        sanMove: 'exd5',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'e4d5',
        bestMoveSan: 'exd5',
        refutationPvUci: const ['g8f8'],
      );

      expect(fact.motif, MotifType.materialSwing);
      expect(fact.materialDelta, 1);
    });

    test('delivering checkmate is never mislabeled as allows_mate or missed_mate',
        () {
      // White plays Qe8# delivering back-rank checkmate.
      const fenBefore = '6k1/5ppp/8/8/8/8/5PPP/4Q1K1 w - - 0 1';
      const fenAfter = '4Q1k1/5ppp/8/8/8/8/5PPP/6K1 b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'e1e8',
        sanMove: 'Qe8#',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'e1e8',
        bestMoveSan: 'Qe8#',
        mateEvalBefore: 1,
        // Even if an engine reports mateEvalAfter <= 0 on a mated board,
        // delivering checkmate must never trigger allows_mate or missed_mate.
        mateEvalAfter: -1,
      );

      expect(fact.motif, isNot(MotifType.allowsMate));
      expect(fact.motif, isNot(MotifType.missedMate));
    });

    test('detects en passant hangs_piece on the actual captured pawn square', () {
      // White plays d2-d4?? allowing Black ...cxd3 e.p. winning the pawn cleanly.
      const fenBefore = '4k3/8/8/8/2p5/8/3P4/4K3 w - - 0 1';
      const fenAfter = '4k3/8/8/8/2pP4/8/8/4K3 b - d3 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'd2d4',
        sanMove: 'd4',
        isWhiteMove: true,
        classification: MoveClassification.mistake,
        bestMoveUci: 'e1d2',
        bestMoveSan: 'Kd2',
        refutationPvUci: const ['c4d3'],
      );

      expect(fact.motif, MotifType.hangsPiece);
      expect(fact.piece, 'P');
      expect(fact.square, 'd4');
      expect(fact.materialDelta, -1);
    });

    test('does not report hangs_piece when en passant capture is recapturable', () {
      // White plays d2-d4 with a pawn on c2 that recaptures on d3 after ...cxd3 e.p.
      const fenBefore = '4k3/8/8/8/2p5/8/2PP4/4K3 w - - 0 1';
      const fenAfter = '4k3/8/8/8/2pP4/8/2P5/4K3 b - d3 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'd2d4',
        sanMove: 'd4',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'e1d2',
        bestMoveSan: 'Kd2',
        refutationPvUci: const ['c4d3', 'c2d3'],
      );

      expect(fact.motif, isNot(MotifType.hangsPiece));
    });

    test('does not report hangs_piece for an equal queen trade', () {
      // White trades queens Qxd8 Rxd8 (marked inaccuracy for positional reasons).
      const fenBefore = '3qr1k1/5ppp/8/8/8/8/5PPP/3Q2K1 w - - 0 1';
      const fenAfter = '3Qr1k1/5ppp/8/8/8/8/5PPP/6K1 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'd1d8',
        sanMove: 'Qxd8',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'd1a4',
        bestMoveSan: 'Qa4',
        refutationPvUci: const ['e8d8'],
      );

      expect(fact.motif, isNot(MotifType.hangsPiece));
    });

    test('trapped_piece guards against in-check turn flip without false positives',
        () {
      // White plays Rh8+ (giving check to Black's king on e8) while White's
      // bishop on a4 is attacked by a Black rook on a8, yet has safe escapes
      // (b5, c6, b3, c2). Flipping turns while Black is in check must NOT
      // throw or falsely label Ba4 as trapped.
      const fenBefore = 'r3k3/8/8/8/B7/8/8/4K2R w - - 0 1';
      const fenAfter = 'r3k2R/8/8/8/B7/8/8/4K3 b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'h1h8',
        sanMove: 'Rh8+',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'a4b5',
        bestMoveSan: 'Bb5+',
        refutationPvUci: const ['e8e7'],
      );

      expect(fact.motif, isNot(MotifType.trappedPiece));
    });

    test('trapped_piece detects X-ray attacker through the vacated square', () {
      // Black's queen on a5 is safe before White plays Re8-a8 (defended by Bb7).
      // After Ra8, b6/b5/b4 are blocked by Black's own pawns, Qxa8 loses Q for R,
      // and retreating down the a-file (a4, a3, a2, a1) is STILL attacked by Ra8
      // via X-ray through the vacated a5 square.
      const xrayBefore = '4R3/1B4k1/1p6/qp6/1p6/8/8/6K1 w - - 0 1';
      const xrayAfter = 'R7/1B4k1/1p6/qp6/1p6/8/8/6K1 b - - 1 1';

      final fact = detector.detect(
        fenBefore: xrayBefore,
        fenAfter: xrayAfter,
        uciMove: 'e8a8',
        sanMove: 'Ra8',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'e8a8',
        bestMoveSan: 'Ra8',
      );

      expect(fact.motif, MotifType.trappedPiece);
      expect(fact.piece, 'Q');
      expect(fact.square, 'a5');
    });

    test('pin-aware SEE detects hanging piece whose only defender is pinned', () {
      // White's knight on d3 is "defended" only by White's bishop on e2, which is
      // absolutely pinned to White's king on e1 by Black's rook on e8!
      // White plays a3?? allowing Black ...Rxd3 winning the knight cleanly.
      const pinBefore = '3rr1k1/8/8/8/8/3N4/P3B3/4K3 w - - 0 1';
      const pinAfter = '3rr1k1/8/8/8/8/P2N4/4B3/4K3 b - - 0 1';

      final fact = detector.detect(
        fenBefore: pinBefore,
        fenAfter: pinAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'e1f1',
        bestMoveSan: 'Kf1',
        refutationPvUci: const ['d8d3'],
      );

      expect(fact.motif, MotifType.hangsPiece);
      expect(fact.piece, 'N');
      expect(fact.square, 'd3');
      expect(fact.materialDelta, -3);
    });

    test('already-mated best defensive move does not emit allows_mate', () {
      // White is already getting mated in 2 and plays the best defense (Re1).
      const fenBefore = '3rr1k1/5ppp/8/8/8/7P/4RPP1/6K1 w - - 0 1';
      const fenAfter = '3rr1k1/5ppp/8/8/8/7P/5PP1/4R1K1 b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'e2e1',
        sanMove: 'Re1',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'e2e1',
        bestMoveSan: 'Re1',
        mateEvalBefore: -2,
        mateEvalAfter: -1,
        bestPvUci: const ['e2e1', 'e8e1'],
        refutationPvUci: const ['e8e1'],
      );

      expect(fact.motif, isNot(MotifType.allowsMate));
    });

    test('best move on a mate line with horizon noise does not emit missed_mate',
        () {
      // White has forced mate in 3 and plays the engine best move (Rd8+), but
      // horizon noise drops mateEvalAfter to a high centipawn score.
      const fenBefore = '6k1/5ppp/8/8/8/8/4rPPP/3RR1K1 w - - 0 1';
      const fenAfter = '3R2k1/5ppp/8/8/8/8/4rPPP/4R1K1 b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'd1d8',
        sanMove: 'Rd8+',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'd1d8',
        bestMoveSan: 'Rd8+',
        mateEvalBefore: 3,
        mateEvalAfter: null,
        cpEvalAfter: 1200,
        bestPvUci: const ['d1d8', 'e2e8', 'e1e8'],
        refutationPvUci: const ['e2e8', 'e1e8'],
      );

      expect(fact.motif, isNot(MotifType.missedMate));
    });

    test('blunder accelerating an existing forced mate still emits allows_mate',
        () {
      // White was getting mated in 5, but blunders into mate in 1.
      const fenBefore = '3rr1k1/5ppp/8/8/8/8/4RPPP/6K1 w - - 0 1';
      const fenAfter = '3rr1k1/5ppp/8/8/8/7P/4RPP1/6K1 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'h2h3',
        sanMove: 'h3',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'e2e8',
        bestMoveSan: 'Rxe8+',
        mateEvalBefore: -5,
        mateEvalAfter: -1,
        bestPvUci: const ['e2e8', 'd8e8'],
        refutationPvUci: const ['d8d1', 'e2e1', 'e8e1'],
      );

      expect(fact.motif, MotifType.allowsMate);
      expect(fact.mateIn, 1);
    });

    test(
        'same-ray retreat between slider and enemy piece does not emit finds_discovered_attack',
        () {
      // White Rook on e1, White Queen on e4, Black King on e8.
      // Retreating Qe4-e2 stays on the e-file, so Re1 is still blocked from Ke8.
      const fenBefore = '4k3/8/8/8/4Q3/8/8/4R1K1 w - - 0 1';
      const fenAfter = '4k3/8/8/8/8/8/4Q3/4R1K1 b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'e4e2',
        sanMove: 'Qe2+',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'e4e2',
        bestMoveSan: 'Qe2+',
      );

      expect(fact.motif, isNot(MotifType.findsDiscoveredAttack));
    });

    test('populates refutationSan from refutation PV first move', () {
      // 1. e4 e5 2. Qh5?? allows 2... Nxh5.
      const fenBefore =
          'rnbqkb1r/pppp1ppp/5n2/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 2 3';
      const fenAfter =
          'rnbqkb1r/pppp1ppp/5n2/4p2Q/4P3/8/PPPP1PPP/RNB1KBNR b KQkq - 3 3';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'd1h5',
        sanMove: 'Qh5',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'b1c3',
        bestMoveSan: 'Nc3',
        refutationPvUci: const ['f6h5'],
      );

      expect(fact.motif, MotifType.hangsPiece);
      expect(fact.refutationSan, 'Nxh5');

      // JSON round-trip preserves refutationSan and omits it when absent.
      final decoded = MotifFact.fromJson(fact.toJson());
      expect(decoded.refutationSan, 'Nxh5');
      expect(decoded, equals(fact));

      final legacyRow = MotifFact.fromJson(const <String, dynamic>{
        'motif': 'hangs_piece',
        'piece': 'Q',
        'square': 'h5',
      });
      expect(legacyRow.refutationSan, isNull);
    });

    test('detects back_rank_mate when played move delivers back-rank checkmate',
        () {
      // White plays Qe8# mating Black's king on g8 boxed in by f7/g7/h7 pawns.
      const fenBefore = '6k1/5ppp/8/8/8/8/5PPP/4Q1K1 w - - 0 1';
      const fenAfter = '4Q1k1/5ppp/8/8/8/8/5PPP/6K1 b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'e1e8',
        sanMove: 'Qe8#',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'e1e8',
        bestMoveSan: 'Qe8#',
      );

      expect(fact.motif, MotifType.backRankMate);
      expect(fact.piece, 'Q');
      expect(fact.square, 'e8');
      expect(fact.mateIn, 1);
    });

    test('detects back_rank_mate when blunder allows forced back-rank checkmate',
        () {
      // White's king on g1 is boxed in by pawns on f2/g2/h2; a3?? allows ...Rd1#.
      const fenBefore = '3r2k1/5ppp/8/8/8/8/P4PPP/6K1 w - - 0 1';
      const fenAfter = '3r2k1/5ppp/8/8/8/P7/5PPP/6K1 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'g2g3',
        bestMoveSan: 'g3',
        mateEvalAfter: -1,
        bestPvUci: const ['g2g3'],
        refutationPvUci: const ['d8d1'],
      );

      expect(fact.motif, MotifType.backRankMate);
      expect(fact.piece, 'R');
      expect(fact.square, 'd1');
      expect(fact.mateIn, 1);
      expect(fact.refutationSan, 'Rd1#');
    });

    test('detects missed_free_piece when blunder/miss ignores undefended piece',
        () {
      // Black's knight on e5 is completely undefended; White plays a3 (miss)
      // instead of capturing it with Rxe5.
      const fenBefore = '6k1/5ppp/8/4n3/8/8/P4PPP/4R1K1 w - - 0 1';
      const fenAfter = '6k1/5ppp/8/4n3/8/P7/5PPP/4R1K1 b - - 0 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.miss,
        bestMoveUci: 'e1e5',
        bestMoveSan: 'Rxe5',
        bestPvUci: const ['e1e5', 'g8f8'],
        refutationPvUci: const ['e5c6'],
      );

      expect(fact.motif, MotifType.missedFreePiece);
      expect(fact.targetPiece, 'N');
      expect(fact.targetSquare, 'e5');
      expect(fact.materialDelta, 3);
      expect(fact.bestSan, 'Rxe5');
      expect(fact.refutationSan, 'Nc6');
    });

    test('detects finds_skewer, allows_skewer, and missed_skewer', () {
      // finds_skewer: White plays Re1+ skewering Black's King on e5 to Black's Queen on e8.
      const findsBefore = '4q3/8/8/4k3/8/8/8/R5K1 w - - 0 1';
      const findsAfter = '4q3/8/8/4k3/8/8/8/4R1K1 b - - 1 1';

      final findsFact = detector.detect(
        fenBefore: findsBefore,
        fenAfter: findsAfter,
        uciMove: 'a1e1',
        sanMove: 'Re1+',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'a1e1',
        bestMoveSan: 'Re1+',
      );
      expect(findsFact.motif, MotifType.findsSkewer);
      expect(findsFact.piece, 'R');
      expect(findsFact.square, 'e1');
      expect(findsFact.targetPiece, 'K');
      expect(findsFact.targetSquare, 'e5');
      expect(findsFact.secondaryTargetPiece, 'Q');
      expect(findsFact.secondaryTargetSquare, 'e8');

      // allows_skewer: White plays a3?? allowing ...Rb8+ skewering White's King on b4 to Rook on b1.
      const allowsBefore = 'r5k1/8/8/8/1K6/8/P7/1R6 w - - 0 1';
      const allowsAfter = 'r5k1/8/8/8/1K6/P7/8/1R6 b - - 0 1';

      final allowsFact = detector.detect(
        fenBefore: allowsBefore,
        fenAfter: allowsAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.blunder,
        bestMoveUci: 'b4c3',
        bestMoveSan: 'Kc3',
        bestPvUci: const ['b4c3'],
        refutationPvUci: const ['a8b8', 'b4c3', 'b8b1'],
      );
      expect(allowsFact.motif, MotifType.allowsSkewer);
      expect(allowsFact.piece, 'R');
      expect(allowsFact.square, 'b8');
      expect(allowsFact.targetPiece, 'K');
      expect(allowsFact.targetSquare, 'b4');
      expect(allowsFact.secondaryTargetPiece, 'R');
      expect(allowsFact.secondaryTargetSquare, 'b1');
      expect(allowsFact.refutationSan, 'Rb8+');

      // missed_skewer: White plays a3 (miss) instead of Re1+ skewering Ke5 to Qe8.
      const missedBefore = '4q3/8/8/4k3/8/8/P7/R5K1 w - - 0 1';
      const missedAfter = '4q3/8/8/4k3/8/P7/8/R5K1 b - - 0 1';

      final missedFact = detector.detect(
        fenBefore: missedBefore,
        fenAfter: missedAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.miss,
        bestMoveUci: 'a1e1',
        bestMoveSan: 'Re1+',
        bestPvUci: const ['a1e1', 'e5f6', 'e1e8'],
        refutationPvUci: const ['e5f6'],
      );
      expect(missedFact.motif, MotifType.missedSkewer);
      expect(missedFact.piece, 'R');
      expect(missedFact.square, 'e1');
      expect(missedFact.targetPiece, 'K');
      expect(missedFact.targetSquare, 'e5');
      expect(missedFact.secondaryTargetPiece, 'Q');
      expect(missedFact.secondaryTargetSquare, 'e8');
    });

    test('detects missed_pin on the best-move timeline', () {
      // White plays a3 (miss) instead of Bb5 pinning Black's knight on c6 to King on e8.
      const fenBefore =
          'r1bqkbnr/ppp2ppp/2np4/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 4';
      const fenAfter =
          'r1bqkbnr/ppp2ppp/2np4/4p3/4P3/P4N2/1PPP1PPP/RNBQKB1R b KQkq - 0 4';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.mistake,
        bestMoveUci: 'f1b5',
        bestMoveSan: 'Bb5',
        bestPvUci: const ['f1b5', 'c8d7'],
        refutationPvUci: const ['g8f6'],
      );

      expect(fact.motif, MotifType.missedPin);
      expect(fact.piece, 'B');
      expect(fact.square, 'b5');
      expect(fact.targetPiece, 'N');
      expect(fact.targetSquare, 'c6');
      expect(fact.secondaryTargetPiece, 'K');
      expect(fact.secondaryTargetSquare, 'e8');
    });

    test('non-pawn pin filter excludes routine pawn alignments for creates_pin and allows_pin',
        () {
      // Italian Game: 3. Bc4 aligns with Black's f7 pawn in front of Ke8.
      // Must NOT be mislabeled as creates_pin.
      const italianBefore =
          'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
      const italianAfter =
          'r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3';

      final createdFact = detector.detect(
        fenBefore: italianBefore,
        fenAfter: italianAfter,
        uciMove: 'f1c4',
        sanMove: 'Bc4',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'f1c4',
        bestMoveSan: 'Bc4',
      );
      expect(createdFact.motif, isNot(MotifType.createsPin));

      // Opponent plays ...Bc5 aligning with White's f2 pawn in front of Ke1.
      // Must NOT be mislabeled as allows_pin.
      const allowsBefore =
          'r1bqk1nr/pppp1ppp/2n5/2b1p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 4 4';
      const allowsAfter =
          'r1bqk1nr/pppp1ppp/2n5/2b1p3/4P3/P4N2/1PPP1PPP/RNBQKB1R b KQkq - 0 4';

      final allowedFact = detector.detect(
        fenBefore: allowsBefore,
        fenAfter: allowsAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'f1c4',
        bestMoveSan: 'Bc4',
        refutationPvUci: const ['c5b6'],
      );
      expect(allowedFact.motif, isNot(MotifType.allowsPin));

      // Explicit opponent ...Bc5 aligning with f2 pawn -> Ke1.
      const allowsPawnPinBefore =
          'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
      const allowsPawnPinAfter =
          'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/P4N2/1PPP1PPP/RNBQKB1R b KQkq - 0 3';
      final allowedPawnPinFact = detector.detect(
        fenBefore: allowsPawnPinBefore,
        fenAfter: allowsPawnPinAfter,
        uciMove: 'a2a3',
        sanMove: 'a3',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'f1b5',
        bestMoveSan: 'Bb5',
        refutationPvUci: const ['f8c5'],
      );
      expect(allowedPawnPinFact.motif, isNot(MotifType.allowsPin));
    });

    test('safe forker check rejects suicidal fork onto a defended square', () {
      // White plays Nc7+ attacking Ke8 and Ra8, but Black's Queen on d8
      // captures the undefended knight on c7 for free (SEE loss = 3).
      const fenBefore = 'r2qk2r/ppp2ppp/8/1N6/8/8/PPP2PPP/R3K2R w KQkq - 0 1';
      const fenAfter = 'r2qk2r/ppN2ppp/8/8/8/8/PPP2PPP/R3K2R b KQkq - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'b5c7',
        sanMove: 'Nc7+',
        isWhiteMove: true,
        classification: MoveClassification.best,
        bestMoveUci: 'b5c7',
        bestMoveSan: 'Nc7+',
      );

      expect(fact.motif, isNot(MotifType.findsFork));
    });

    test(
        'odd-length refutation PV ending on recapturable capture does not emit inflated material_swing',
        () {
      // White plays Nc3 (defended by b2 pawn). Truncated 1-ply refutation PV
      // ['b4c3'] ends on Black's capture Bxc3 before White's recapture bxc3.
      const fenBefore = '4k3/8/8/8/1b6/8/1PP5/1N2K3 w - - 0 1';
      const fenAfter = '4k3/8/8/8/1b6/2N5/1PP5/4K3 b - - 1 1';

      final fact = detector.detect(
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        uciMove: 'b1c3',
        sanMove: 'Nc3',
        isWhiteMove: true,
        classification: MoveClassification.inaccuracy,
        bestMoveUci: 'e1d2',
        bestMoveSan: 'Kd2',
        refutationPvUci: const ['b4c3'],
      );

      expect(fact.motif, isNot(MotifType.materialSwing));
      expect(fact.motif, MotifType.positionalFallback);
    });
  });
}
