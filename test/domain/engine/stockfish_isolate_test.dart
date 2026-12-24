import 'dart:async';

import 'package:chess_analyzer/domain/engine/stockfish_backend.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeUciTransport implements UciTransport {
  final StreamController<String> _controller =
      StreamController<String>.broadcast();
  final List<String> sentCommands = <String>[];
  bool disposed = false;

  void emit(String line) => _controller.add(line);

  @override
  Stream<String> get lines => _controller.stream;

  @override
  void send(String command) {
    sentCommands.add(command);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _controller.close();
  }
}

void main() {
  group('UciOutputParser', () {
    test('parses MultiPV 1 and 2 cp scores and keeps deepest lines', () {
      final parser = UciOutputParser(isWhiteToMove: true);
      parser.parseLine(
        'info depth 10 seldepth 14 multipv 1 score cp 25 nodes 1000 pv e2e4 e7e5',
      );
      parser.parseLine(
        'info depth 15 seldepth 20 multipv 1 score cp 42 nodes 5000 pv d2d4 d7d5 c2c4',
      );
      parser.parseLine(
        'info depth 15 seldepth 19 multipv 2 score cp 18 nodes 5000 pv e2e4 c7c5',
      );
      parser.parseLine('bestmove d2d4 ponder d7d5');

      expect(parser.isComplete, isTrue);
      final eval = parser.buildResult();
      expect(eval.bestMoveUci, 'd2d4');
      expect(eval.primary.rank, 1);
      expect(eval.primary.cpWhite, 42);
      expect(eval.primary.mateWhite, isNull);
      expect(eval.primary.pvUci, ['d2d4', 'd7d5', 'c2c4']);
      expect(eval.secondary, isNotNull);
      expect(eval.secondary!.rank, 2);
      expect(eval.secondary!.cpWhite, 18);
      expect(eval.secondary!.pvUci, ['e2e4', 'c7c5']);
    });

    test('normalizes cp and mate scores to White perspective on Black turn',
        () {
      final parser = UciOutputParser(isWhiteToMove: false);
      parser.parseLine(
        'info depth 15 multipv 1 score mate 3 pv d8h4 g2g3 h4e4',
      );
      parser.parseLine(
        'info depth 15 multipv 2 score cp 150 pv e7e5',
      );
      parser.parseLine('bestmove d8h4');

      final eval = parser.buildResult();
      expect(eval.bestMoveUci, 'd8h4');
      // Black has mate in 3 -> -3 from White's perspective.
      expect(eval.primary.mateWhite, -3);
      expect(eval.primary.cpWhite, isNull);
      // Black is +150 cp -> -150 cp from White's perspective.
      expect(eval.secondary!.cpWhite, -150);
    });

    test('handles bestmove (none) gracefully', () {
      final parser = UciOutputParser(isWhiteToMove: true);
      parser.parseLine('bestmove (none)');
      expect(parser.isComplete, isTrue);
      expect(parser.buildResult().bestMoveUci, isEmpty);
    });
  });

  group('StockfishIsolateEngine', () {
    test('performs full UCI handshake, sets options, and evaluates FEN',
        () async {
      final transport = _FakeUciTransport();
      final engine = StockfishIsolateEngine(transport: transport);

      final initFuture = engine.initialize();
      await pumpEventQueue();
      expect(transport.sentCommands, contains('uci'));
      transport.emit('uciok');

      await pumpEventQueue();
      expect(
        transport.sentCommands,
        containsAllInOrder([
          'uci',
          'setoption name Threads value 2',
          'setoption name Hash value 32',
          'setoption name MultiPV value 2',
          'isready',
        ]),
      );
      transport.emit('readyok');
      await initFuture;

      const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      final evalFuture = engine.evaluate(fen, depth: 15, movetimeMs: 250);
      await pumpEventQueue();
      expect(transport.sentCommands, contains('position fen $fen'));
      expect(transport.sentCommands, contains('go depth 15 movetime 250'));

      transport.emit('info depth 15 multipv 1 score cp -30 pv c7c5 g1f3');
      transport.emit('info depth 15 multipv 2 score cp -45 pv e7e5 g1f3');
      transport.emit('bestmove c7c5');

      final eval = await evalFuture;
      expect(eval.bestMoveUci, 'c7c5');
      // Black to move with -30 -> +30 for White.
      expect(eval.primary.cpWhite, 30);
      expect(eval.secondary!.cpWhite, 45);

      await engine.dispose();
      expect(transport.sentCommands, contains('quit'));
      expect(transport.disposed, isTrue);
    });

    test('cancelCurrent sends stop and aborts pending evaluation immediately',
        () async {
      final transport = _FakeUciTransport();
      final engine = StockfishIsolateEngine(transport: transport);

      final initFuture = engine.initialize();
      await pumpEventQueue();
      transport.emit('uciok');
      await pumpEventQueue();
      transport.emit('readyok');
      await initFuture;

      final evalFuture = engine.evaluate(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
      await pumpEventQueue();

      engine.cancelCurrent();
      expect(transport.sentCommands, contains('stop'));
      await expectLater(evalFuture, throwsA(isA<EngineCancelledException>()));

      await engine.dispose();
    });

    test('spawns real background Isolate UCI worker via platform backend',
        () async {
      final engine = createPlatformChessEngine();
      await engine.initialize();

      // White to move with mate-in-1 (Qxf7#).
      const mateInOneFen =
          'r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4';
      final eval = await engine.evaluate(mateInOneFen);
      expect(eval.bestMoveUci, 'h5f7');
      expect(eval.primary.mateWhite, 1);

      await engine.dispose();
    });
  });

  group('HeuristicFallbackEngine', () {
    test('evaluates starting position, stalemate, and cancellation', () async {
      final engine = HeuristicFallbackEngine();
      await engine.initialize();

      final startEval = await engine.evaluate(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
      expect(startEval.bestMoveUci, isNotEmpty);
      expect(startEval.secondary, isNotNull);

      // Stalemate position: Black king on a8, White king on c7, White queen on b6, Black to move.
      final stalemateEval = await engine.evaluate('k7/2K5/1Q6/8/8/8/8/8 b - - 0 1');
      expect(stalemateEval.bestMoveUci, isEmpty);
      expect(stalemateEval.primary.cpWhite, 0);

      // Cancellation during async yield.
      final future = engine.evaluate(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
      engine.cancelCurrent();
      await expectLater(future, throwsA(isA<EngineCancelledException>()));

      await engine.dispose();
    });
  });
}
