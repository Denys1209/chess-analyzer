import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/puzzle_evaluator.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:chess_analyzer/domain/models/engine_eval.dart';
import 'package:chess_analyzer/domain/models/insights_models.dart';
import 'package:flutter_test/flutter_test.dart';

const String _startFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const String _afterA3Fen =
    'rnbqkbnr/pppppppp/8/8/8/P7/1PPPPPPP/RNBQKBNR b KQkq - 0 1';

class _FixedEvalEngine implements ChessEngine {
  _FixedEvalEngine(
    this.cpWhite, {
    this.mateWhite,
    this.pvUci = const ['e7e5'],
    this.bestMoveUci,
  });

  final int? cpWhite;
  final int? mateWhite;
  final List<String> pvUci;
  final String? bestMoveUci;
  int evalCalls = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    evalCalls++;
    return EngineEval(
      bestMoveUci: bestMoveUci ?? (pvUci.isNotEmpty ? pvUci.first : ''),
      primary: EngineLine(
        rank: 1,
        cpWhite: cpWhite,
        mateWhite: mateWhite,
        pvUci: pvUci,
      ),
    );
  }

  @override
  void cancelCurrent() {}

  @override
  Future<void> dispose() async {}
}

MistakePuzzle _puzzle({
  int ply = 1,
  int? cpEvalBefore = 250,
  int? cpEvalAfter,
  int? mateEvalBefore,
  String fenBefore = _startFen,
  String fenAfter = _afterA3Fen,
  String uciMove = 'a2a3',
  String bestMoveUci = 'e2e4',
  String bestMoveSan = 'e4',
  String? refutationPvUci,
}) {
  return MistakePuzzle(
    move: Move(
      id: 1,
      gameId: 1,
      ply: ply,
      fenBefore: fenBefore,
      fenAfter: fenAfter,
      uciMove: uciMove,
      sanMove: 'a3',
      bestMoveUci: bestMoveUci,
      bestMoveSan: bestMoveSan,
      cpEvalBefore: cpEvalBefore,
      cpEvalAfter: cpEvalAfter,
      mateEvalBefore: mateEvalBefore,
      refutationPvUci: refutationPvUci,
      winPctDrop: 25.0,
      moveAccuracy: 20.0,
      classification: 'blunder',
    ),
    gameId: 1,
    userColor: ply.isOdd ? 'white' : 'black',
    opponentName: 'Carlsen',
    playedAt: 1732500000,
    openingName: 'Italian Game',
    ecoCode: 'C50',
  );
}

void main() {
  const evaluator = PuzzleMoveEvaluator();

  group('PuzzleMoveEvaluator', () {
    test('accepts exact bestMoveUci immediately without calling engine',
        () async {
      final engine = _FixedEvalEngine(-500);
      final result = await evaluator.evaluateAttempt(
        puzzle: _puzzle(),
        playedUci: 'e2e4',
        engine: engine,
      );

      expect(result.verdict, PuzzleMoveVerdict.exactBest);
      expect(result.isAccepted, isTrue);
      expect(result.isGameBlunder, isFalse);
      expect(engine.evalCalls, 0);
    });

    test(
        'rejects replaying the original game blunder with isGameBlunder and stored refutation PV without calling engine',
        () async {
      final engine = _FixedEvalEngine(250);
      final result = await evaluator.evaluateAttempt(
        puzzle: _puzzle(
          uciMove: 'a2a3',
          cpEvalAfter: -120,
          refutationPvUci: 'e7e5 g1f3',
        ),
        playedUci: 'a2a3',
        engine: engine,
      );

      expect(result.verdict, PuzzleMoveVerdict.incorrect);
      expect(result.isAccepted, isFalse);
      expect(result.isGameBlunder, isTrue);
      expect(result.refutationUci, 'e7e5');
      expect(result.refutationSan, 'e5');
      expect(result.evalAfterCp, -120);
      expect(engine.evalCalls, 0);
    });

    test('sets isGameBlunder true with null refutation when no refutationPvUci stored',
        () async {
      final engine = _FixedEvalEngine(250);
      final result = await evaluator.evaluateAttempt(
        puzzle: _puzzle(uciMove: 'a2a3'),
        playedUci: 'a2a3',
        engine: engine,
      );

      expect(result.verdict, PuzzleMoveVerdict.incorrect);
      expect(result.isGameBlunder, isTrue);
      expect(result.refutationUci, isNull);
      expect(result.refutationSan, isNull);
      expect(engine.evalCalls, 0);
    });

    test('accepts an alternative move whose Win% drop is < 2.5% (Excellent)',
        () async {
      // Baseline cpBefore = +250 -> White Win% ~71.5%.
      // Alternative d2d4 evaluated at +240 -> White Win% ~70.8% (drop ~0.7% < 2.5%).
      final engine = _FixedEvalEngine(240);
      final result = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: 250),
        playedUci: 'd2d4',
        engine: engine,
      );

      expect(result.verdict, PuzzleMoveVerdict.alternateExcellent);
      expect(result.isAccepted, isTrue);
      expect(result.isGameBlunder, isFalse);
      expect(result.playedSan, 'd4');
      expect(result.evalAfterCp, 240);
      expect(result.winPctDrop, lessThan(2.5));
      expect(engine.evalCalls, 1);
    });

    test('flags a playable-but-weaker move (2.5% <= drop < 5.0%) with refutation',
        () async {
      // Baseline +250 (~71.5%) vs candidate +200 (~67.6%) -> drop ~3.9%.
      final engine = _FixedEvalEngine(200, pvUci: const ['d7d5', 'd2d4']);
      final result = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: 250),
        playedUci: 'g1f3',
        engine: engine,
      );

      expect(result.verdict, PuzzleMoveVerdict.playableButWeaker);
      expect(result.isAccepted, isFalse);
      expect(result.isGameBlunder, isFalse);
      expect(result.refutationUci, 'd7d5');
      expect(result.refutationSan, 'd5');
      expect(result.evalAfterCp, 200);
    });

    test('rejects a clearly weaker alternative move (drop >= 5.0%) with refutation',
        () async {
      final engine = _FixedEvalEngine(50, pvUci: const ['e7e5', 'e2e4']);
      final result = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: 250),
        playedUci: 'h2h3',
        engine: engine,
      );

      expect(result.verdict, PuzzleMoveVerdict.incorrect);
      expect(result.isAccepted, isFalse);
      expect(result.isGameBlunder, isFalse);
      expect(result.refutationUci, 'e7e5');
      expect(result.refutationSan, 'e5');
      expect(result.evalAfterCp, 50);
    });

    test('falls back to exact match when canUseEngine is false or baseline null',
        () async {
      final engine = _FixedEvalEngine(250);
      final busyResult = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: 250),
        playedUci: 'd2d4',
        engine: engine,
        canUseEngine: false,
      );
      expect(busyResult.verdict, PuzzleMoveVerdict.incorrect);
      expect(busyResult.isGameBlunder, isFalse);
      expect(engine.evalCalls, 0);

      final noBaselineResult = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: null),
        playedUci: 'd2d4',
        engine: engine,
      );
      expect(noBaselineResult.verdict, PuzzleMoveVerdict.incorrect);
      expect(noBaselineResult.isGameBlunder, isFalse);
      expect(engine.evalCalls, 0);
    });

    test(
        'does not accept a +12.0 non-mate move as alternateExcellent on a forced mate-in-2 puzzle',
        () async {
      // Forced M2 for White (mateEvalBefore = 2). Candidate d2d4 yields +1200 cp
      // (~98.8% Win%, drop ~1.2% < 2.5%), but drops the forced mate -> must NOT
      // be accepted as alternateExcellent.
      final nonMateWinningEngine = _FixedEvalEngine(
        1200,
        pvUci: const ['e7e5'],
      );
      final winningNonMate = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: null, mateEvalBefore: 2),
        playedUci: 'd2d4',
        engine: nonMateWinningEngine,
      );
      expect(winningNonMate.verdict, PuzzleMoveVerdict.playableButWeaker);
      expect(winningNonMate.isAccepted, isFalse);
      expect(winningNonMate.refutationUci, 'e7e5');
      expect(winningNonMate.refutationSan, 'e5');

      // Another forced mate for White IS accepted as alternateExcellent.
      final altMateEngine = _FixedEvalEngine(
        null,
        mateWhite: 2,
        pvUci: const ['e7e5'],
      );
      final altMate = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: null, mateEvalBefore: 2),
        playedUci: 'd2d4',
        engine: altMateEngine,
      );
      expect(altMate.verdict, PuzzleMoveVerdict.alternateExcellent);
      expect(altMate.isAccepted, isTrue);

      // Dropping a forced mate to a small advantage (+150 cp) is incorrect.
      final weakNonMateEngine = _FixedEvalEngine(150, pvUci: const ['d7d5']);
      final weakNonMate = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: null, mateEvalBefore: 2),
        playedUci: 'g1f3',
        engine: weakNonMateEngine,
      );
      expect(weakNonMate.verdict, PuzzleMoveVerdict.incorrect);
      expect(weakNonMate.isAccepted, isFalse);
    });

    test(
        'falls back to evalAfter.bestMoveUci to populate refutationSan when pvUci is empty',
        () async {
      final engine = _FixedEvalEngine(
        50,
        pvUci: const <String>[],
        bestMoveUci: 'e7e5',
      );
      final result = await evaluator.evaluateAttempt(
        puzzle: _puzzle(cpEvalBefore: 250),
        playedUci: 'h2h3',
        engine: engine,
      );

      expect(result.verdict, PuzzleMoveVerdict.incorrect);
      expect(result.refutationUci, 'e7e5');
      expect(result.refutationSan, 'e5');
    });
  });
}
