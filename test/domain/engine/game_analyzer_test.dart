import 'dart:async';

import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/eco_book.dart';
import 'package:chess_analyzer/domain/engine/chess_rules.dart';
import 'package:chess_analyzer/domain/engine/game_analyzer.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:chess_analyzer/domain/models/engine_eval.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic mock engine that emits legal moves for each FEN, counts
/// evaluations, and optionally blocks on a deterministic [Completer] gate to
/// test mid-game cancellation without wall-clock delays.
class _MockChessEngine implements ChessEngine {
  _MockChessEngine({
    this.pauseOnCall,
    this.onPaused,
    this.throwOnCall,
  });

  final int? pauseOnCall;
  final void Function()? onPaused;
  final int? throwOnCall;

  int evaluateCalls = 0;
  bool cancelled = false;
  Completer<void>? _inFlightGate;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    cancelled = false;
    evaluateCalls++;

    if (throwOnCall != null && evaluateCalls == throwOnCall) {
      throw StateError('Simulated engine failure');
    }

    if (pauseOnCall != null && evaluateCalls == pauseOnCall) {
      final gate = Completer<void>();
      _inFlightGate = gate;
      onPaused?.call();
      await gate.future;
      _inFlightGate = null;
    }

    if (cancelled) {
      throw const EngineCancelledException();
    }

    final legalMoves = _legalMovesUci(fen);
    final bestMove = legalMoves.isNotEmpty ? legalMoves.first : '';
    final secondMove =
        legalMoves.length >= 2 ? legalMoves[1] : bestMove;

    // Return a fast deterministic evaluation based on call index so we get
    // realistic varied Win% drops across a 40-move game.
    final cpPrimary = (evaluateCalls % 5 == 0) ? 180 : 25;
    final cpSecondary = cpPrimary - 40;
    return EngineEval(
      bestMoveUci: bestMove,
      primary: EngineLine(
        rank: 1,
        cpWhite: cpPrimary,
        pvUci: bestMove.isNotEmpty ? <String>[bestMove] : const <String>[],
      ),
      secondary: EngineLine(
        rank: 2,
        cpWhite: cpSecondary,
        pvUci: secondMove.isNotEmpty ? <String>[secondMove] : const <String>[],
      ),
    );
  }

  static List<String> _legalMovesUci(String fen) {
    final bySquare = legalMovesBySquareRules(fen);
    final moves = <String>[];
    for (final entry in bySquare.entries) {
      for (final to in entry.value) {
        moves.add('${entry.key}$to');
      }
    }
    moves.sort();
    return moves;
  }

  @override
  void cancelCurrent() {
    cancelled = true;
    final gate = _inFlightGate;
    if (gate != null && !gate.isCompleted) {
      gate.completeError(const EngineCancelledException());
    }
  }

  @override
  Future<void> dispose() async {}
}

/// A valid 40-move (80-ply) Italian Game PGN.
const _fortyMovePgn = '''
[Event "Live Chess"]
[White "Hikaru"]
[Black "MagnusCarlsen"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. c3 Nf6 5. d3 d6 6. O-O a6 7. Bb3 Ba7
8. Nbd2 O-O 9. h3 h6 10. Re1 Re8 11. Nf1 Be6 12. Ng3 Qd7 13. Be3 Bxe3
14. Rxe3 Rad8 15. Nh4 d5 16. Qf3 d4 17. cxd4 Nxd4 18. Qd1 Nxb3 19. axb3 Qb5
20. Nhf5 Bxf5 21. Nxf5 Kh7 22. Rg3 g6 23. Nh4 Nh5 24. Rf3 Nf4 25. g3 Nxd3
26. Rxf7+ Kg8 27. Rxc7 Qb6 28. Rc2 Nb4 29. Rd2 Rxd2 30. Qxd2 Kg7 31. Qd7+ Kf8
32. Qh7 Re6 33. Qxh6+ Ke8 34. Qh8+ Kd7 35. Rd1+ Rd6 36. Qg7+ Kc6 37. Rc1+ Kb5
38. Qxe5+ Rd5 39. exd5 Ka5 40. Ra1+ Kb5 1-0
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  var gameCounter = 0;

  Future<Game> insertSampleGame({
    String pgn = _fortyMovePgn,
  }) async {
    gameCounter++;
    final url = 'https://www.chess.com/game/live/$gameCounter';
    await db.insertGamesIgnoreDuplicates([
      GamesCompanion.insert(
        chesscomUrl: url,
        username: 'hikaru',
        userColor: 'white',
        whitePlayer: 'Hikaru',
        blackPlayer: 'MagnusCarlsen',
        whiteRating: 3290,
        blackRating: 3300,
        result: '1-0',
        timeControl: '180',
        timeClass: 'blitz',
        playedAt: 1732500000 + gameCounter,
        pgn: pgn,
      ),
    ]);
    final all = await db.getGamesForUser('hikaru');
    return all.firstWhere((g) => g.chesscomUrl == url);
  }

  group('GameAnalyzer', () {
    test(
        'analyzes 40-move game end-to-end with ECO shortcut, progress stream, and SQLite persistence',
        () async {
      final game = await insertSampleGame();
      final ecoBook = await EcoBook.loadFromAssets();
      final engine = _MockChessEngine();
      final analyzer = GameAnalyzer(
        database: db,
        engine: engine,
        ecoBook: ecoBook,
      );

      final progressEvents = <AnalysisProgress>[];
      final sub = analyzer.progressStream.listen(progressEvents.add);

      final result = await analyzer.analyzeGame(game);
      await pumpEventQueue();
      await sub.cancel();
      await analyzer.dispose();

      expect(result, isNotNull);
      expect(result!.totalPlies, 80);
      expect(result.whiteAccuracy, inInclusiveRange(0.0, 100.0));
      expect(result.blackAccuracy, inInclusiveRange(0.0, 100.0));
      expect(result.ecoEntry, isNotNull);
      expect(result.ecoEntry!.eco, startsWith('C5'));

      // Progress events cover all 80 plies monotonically.
      expect(progressEvents.length, 80);
      expect(progressEvents.first.currentPly, 1);
      expect(progressEvents.last.currentPly, 80);
      expect(progressEvents.last.fraction, 1.0);

      // ECO book shortcut skipped engine calls for known opening plies!
      expect(engine.evaluateCalls, lessThan(80));

      // Verify SQLite game row updated to done with accuracy + ECO opening.
      final updatedGame = (await db.getGamesForUser('hikaru')).single;
      expect(updatedGame.analysisStatus, 'done');
      expect(updatedGame.whiteAccuracy, closeTo(result.whiteAccuracy, 1e-6));
      expect(updatedGame.blackAccuracy, closeTo(result.blackAccuracy, 1e-6));
      expect(updatedGame.ecoCode, result.ecoEntry!.eco);
      expect(updatedGame.openingName, result.ecoEntry!.name);

      // Verify all 80 moves persisted in ply order.
      final storedMoves = await db.getMovesForGame(game.id);
      expect(storedMoves.length, 80);
      expect(storedMoves.first.ply, 1);
      expect(storedMoves.first.sanMove, 'e4');
      expect(storedMoves.first.classification, 'book');
      expect(storedMoves.first.motifFactsJson, isNotNull);
      final firstMotif =
          MotifFact.fromJsonString(storedMoves.first.motifFactsJson!);
      expect(firstMotif.motif, MotifType.book);
      expect(firstMotif.ecoCode, isNotEmpty);

      expect(storedMoves.last.ply, 80);
      expect(storedMoves[20].cpEvalBefore, isNotNull);
      expect(storedMoves[20].bestMoveUci, isNotEmpty);
      expect(storedMoves[20].bestMoveSan, isNotNull);
      expect(storedMoves[20].bestMoveSan, isNotEmpty);
      expect(storedMoves[20].bestPvUci, isNotEmpty);
      expect(storedMoves[20].refutationPvUci, isNotEmpty);
      expect(storedMoves[20].motifFactsJson, isNotNull);
      final midMotif =
          MotifFact.fromJsonString(storedMoves[20].motifFactsJson!);
      expect(midMotif.playedSan, storedMoves[20].sanMove);

      // Every persisted move must have a valid serialized MotifFact JSON payload.
      for (final m in storedMoves) {
        expect(m.motifFactsJson, isNotNull);
        final decoded = MotifFact.fromJsonString(m.motifFactsJson!);
        expect(decoded.playedSan, m.sanMove);
      }
    });

    test('supports immediate cancellation and resets status to pending',
        () async {
      final game = await insertSampleGame();
      late final GameAnalyzer analyzer;
      final engine = _MockChessEngine(
        pauseOnCall: 4,
        onPaused: () => analyzer.cancel(),
      );
      analyzer = GameAnalyzer(
        database: db,
        engine: engine,
        ecoBook: EcoBook.empty(),
      );

      final result = await analyzer.analyzeGame(game);
      await analyzer.dispose();

      expect(result, isNull);
      final updated = (await db.getGamesForUser('hikaru')).single;
      expect(updated.analysisStatus, 'pending');
      expect(await db.getMovesForGame(game.id), isEmpty);
    });

    test(
        'enforces stillInBook continuity so transposing back into an ECO FEN after leaving book is not re-tagged as Book',
        () async {
      // 1. e4 e5 2. Nf3 Nc6: put ply 1 (after 1. e4) and ply 4 (after 2... Nc6)
      // in the book, but omit ply 2 (after 1... e5) and ply 3 (after 2. Nf3).
      const pgn = '1. e4 e5 2. Nf3 Nc6 1-0';
      final plies = GameAnalyzer.parsePgnMainline(pgn);
      final ply1Key = EcoBook.normalizeFenKey(plies[0].fenAfter);
      final ply4Key = EcoBook.normalizeFenKey(plies[3].fenAfter);

      final customBook = EcoBook.fromJsonString(
        '{"$ply1Key":{"eco":"B00","name":"King\'s Pawn"},'
        '"$ply4Key":{"eco":"C44","name":"King\'s Knight Opening"}}',
      );

      final game = await insertSampleGame(pgn: pgn);
      final engine = _MockChessEngine();
      final analyzer = GameAnalyzer(
        database: db,
        engine: engine,
        ecoBook: customBook,
      );

      final result = await analyzer.analyzeGame(game);
      await analyzer.dispose();

      expect(result, isNotNull);
      expect(result!.ecoEntry?.eco, 'B00');

      final moves = await db.getMovesForGame(game.id);
      expect(moves, hasLength(4));
      expect(moves[0].classification, 'book'); // ply 1: in book
      expect(moves[1].classification, isNot('book')); // ply 2: left book
      expect(moves[2].classification, isNot('book')); // ply 3: still out of book
      // ply 4 matches an ECO FEN before ply 16, but must NOT be re-tagged as Book!
      expect(moves[3].classification, isNot('book'));
    });

    test('handles empty PGN and marks failed on unexpected engine error',
        () async {
      final emptyGame = await insertSampleGame(pgn: '');
      final engine = _MockChessEngine();
      final analyzer = GameAnalyzer(database: db, engine: engine);

      final emptyResult = await analyzer.analyzeGame(emptyGame);
      expect(emptyResult, isNotNull);
      expect(emptyResult!.totalPlies, 0);
      expect(emptyResult.whiteAccuracy, 100.0);

      final failingGame = await insertSampleGame(pgn: '1. e4 e5 2. Nf3 Nc6 1-0');
      final badEngine = _MockChessEngine(throwOnCall: 1);
      final badAnalyzer = GameAnalyzer(database: db, engine: badEngine);

      await expectLater(
        badAnalyzer.analyzeGame(failingGame),
        throwsA(isA<StateError>()),
      );
      final failedRows = await db.getGamesForUser('hikaru');
      final target = failedRows.firstWhere((g) => g.id == failingGame.id);
      expect(target.analysisStatus, 'failed');

      await analyzer.dispose();
      await badAnalyzer.dispose();
    });

    test('uciToSan converts standard and castling UCI moves accurately', () {
      const startFen =
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      expect(GameAnalyzer.uciToSan(startFen, 'g1f3'), 'Nf3');
      expect(GameAnalyzer.uciToSan(startFen, 'invalid'), isNull);

      const castleFen =
          'r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4';
      expect(GameAnalyzer.uciToSan(castleFen, 'e1g1'), 'O-O');
    });

    test(
        'delivering checkmate with UCI score mate 0 is never classified as a blunder',
        () async {
      // Scholar's Mate: 1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7#
      const scholarsMatePgn = '1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0';
      final game = await insertSampleGame(pgn: scholarsMatePgn);
      final engine = _ScriptedChessEngine((fen, callIndex) {
        // Terminal checkmate position (Black to move, already mated):
        // simulate real UCI Stockfish returning `score mate 0` and `bestmove (none)`.
        if (fen.startsWith('r1bqkb1r/pppp1Qpp/2n2n2/4p3/2B1P3/8/PPPP1PPP/RNB1K1NR b')) {
          return const EngineEval(
            bestMoveUci: '',
            primary: EngineLine(rank: 1, mateWhite: 0),
          );
        }
        // Pre-mate position (White has Qxf7# mate in 1).
        if (fen.startsWith('r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w')) {
          return const EngineEval(
            bestMoveUci: 'h5f7',
            primary: EngineLine(rank: 1, mateWhite: 1, pvUci: ['h5f7']),
            secondary: EngineLine(rank: 2, cpWhite: 0, pvUci: ['h5e2']),
          );
        }
        return const EngineEval(
          bestMoveUci: 'e2e4',
          primary: EngineLine(rank: 1, cpWhite: 20, pvUci: ['e2e4']),
        );
      });

      final analyzer = GameAnalyzer(
        database: db,
        engine: engine,
        ecoBook: EcoBook.empty(),
      );
      final result = await analyzer.analyzeGame(game);
      await analyzer.dispose();

      expect(result, isNotNull);
      final moves = await db.getMovesForGame(game.id);
      final mateMove = moves.last;
      expect(mateMove.sanMove, 'Qxf7#');
      expect(mateMove.winPctDrop, 0.0);
      expect(mateMove.moveAccuracy, closeTo(100.0, 0.01));
      expect(mateMove.classification, isNot('blunder'));
      expect(mateMove.classification, anyOf('best', 'great'));
    });

    test(
        'clamps winPctDrop to 0.0 when player plays engine bestMoveUci despite horizon noise',
        () async {
      final game = await insertSampleGame(pgn: '1. e4 e5 1-0');
      final engine = _ScriptedChessEngine((fen, callIndex) {
        if (callIndex == 1) {
          // Pre-move eval before 1. e4: engine says e2e4 is best with +300 cp.
          return const EngineEval(
            bestMoveUci: 'e2e4',
            primary: EngineLine(rank: 1, cpWhite: 300, pvUci: ['e2e4']),
          );
        }
        // Post-move eval after 1. e4 drops sharply to 0 cp due to horizon noise.
        return const EngineEval(
          bestMoveUci: 'e7e5',
          primary: EngineLine(rank: 1, cpWhite: 0, pvUci: ['e7e5']),
        );
      });

      final analyzer = GameAnalyzer(
        database: db,
        engine: engine,
        ecoBook: EcoBook.empty(),
      );
      await analyzer.analyzeGame(game);
      await analyzer.dispose();

      final moves = await db.getMovesForGame(game.id);
      expect(moves.first.uciMove, 'e2e4');
      expect(moves.first.winPctDrop, 0.0);
      expect(moves.first.moveAccuracy, closeTo(100.0, 0.01));
      expect(moves.first.classification, 'best');
    });
  });
}

class _ScriptedChessEngine implements ChessEngine {
  _ScriptedChessEngine(this._handler);

  final EngineEval Function(String fen, int callIndex) _handler;
  int _calls = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    _calls++;
    return _handler(fen, _calls);
  }

  @override
  void cancelCurrent() {}

  @override
  Future<void> dispose() async {}
}
