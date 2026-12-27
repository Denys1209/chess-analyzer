import 'dart:async';

import 'package:chess_analyzer/domain/engine/stockfish_backend.dart';
import 'package:chess_analyzer/domain/engine/stockfish_backend_native.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multistockfish/multistockfish.dart';

class _FakeStockfishProcess implements StockfishProcess {
  _FakeStockfishProcess({
    StockfishState initialState = StockfishState.ready,
  }) : _state = ValueNotifier<StockfishState>(initialState);

  final ValueNotifier<StockfishState> _state;
  final StreamController<String> _stdout = StreamController<String>.broadcast();
  final List<String> writtenCommands = <String>[];
  int disposeCount = 0;

  @override
  ValueListenable<StockfishState> get state => _state;

  @override
  Stream<String> get stdout => _stdout.stream;

  void emitStdout(String line) {
    if (!_stdout.isClosed) {
      _stdout.add(line);
    }
  }

  void setState(StockfishState next) {
    _state.value = next;
  }

  Future<void> closeStdout() async {
    if (!_stdout.isClosed) {
      await _stdout.close();
    }
  }

  @override
  void writeStdin(String command) {
    writtenCommands.add(command);
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
    _state.value = StockfishState.disposed;
    if (!_stdout.isClosed) {
      await _stdout.close();
    }
  }
}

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

    test('filters out lowerbound and upperbound aspiration-window info lines',
        () {
      final parser = UciOutputParser(isWhiteToMove: true);
      parser.parseLine(
        'info depth 14 multipv 1 score cp 45 pv e2e4 e7e5',
      );
      parser.parseLine(
        'info depth 15 multipv 1 score cp 210 lowerbound pv e2e4 e7e5',
      );
      parser.parseLine(
        'info depth 15 multipv 1 score cp -180 upperbound pv d2d4 d7d5',
      );
      parser.parseLine('bestmove e2e4');

      final eval = parser.buildResult();
      expect(eval.bestMoveUci, 'e2e4');
      // Exact depth-14 score must not be overwritten by depth-15 bounds.
      expect(eval.primary.cpWhite, 45);
    });

    test('handles terminal score mate 0 for both White-mated and Black-mated',
        () {
      // Black is to move and already checkmated -> White won (+10000).
      final blackMated = UciOutputParser(isWhiteToMove: false);
      blackMated.parseLine('info depth 0 score mate 0');
      blackMated.parseLine('bestmove (none)');
      final blackMatedEval = blackMated.buildResult();
      expect(blackMatedEval.bestMoveUci, isEmpty);
      expect(blackMatedEval.primary.mateWhite, 0);
      expect(blackMatedEval.primary.cpWhite, 10000);

      // White is to move and already checkmated -> Black won (-10000).
      final whiteMated = UciOutputParser(isWhiteToMove: true);
      whiteMated.parseLine('info depth 0 score mate 0');
      whiteMated.parseLine('bestmove (none)');
      final whiteMatedEval = whiteMated.buildResult();
      expect(whiteMatedEval.bestMoveUci, isEmpty);
      expect(whiteMatedEval.primary.mateWhite, 0);
      expect(whiteMatedEval.primary.cpWhite, -10000);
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

    test(
        'enforces isready/readyok stop-barrier after cancelCurrent so stale bestmove cannot resolve next request',
        () async {
      final transport = _FakeUciTransport();
      final engine = StockfishIsolateEngine(transport: transport);

      final initFuture = engine.initialize();
      await pumpEventQueue();
      transport.emit('uciok');
      await pumpEventQueue();
      transport.emit('readyok');
      await initFuture;

      const fenA = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      const fenB =
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

      final evalA = engine.evaluate(fenA);
      await pumpEventQueue();

      // Cancel search A.
      engine.cancelCurrent();
      await expectLater(evalA, throwsA(isA<EngineCancelledException>()));

      // Immediately start search B before stale bestmove from A arrives.
      final evalB = engine.evaluate(fenB);
      await pumpEventQueue();

      // Engine must send `isready` and NOT send `position fen $fenB` yet.
      expect(transport.sentCommands.last, 'isready');
      expect(transport.sentCommands, isNot(contains('position fen $fenB')));

      // Stale output from aborted search A arrives before `readyok` -> must be ignored!
      transport.emit('info depth 12 multipv 1 score cp 999 pv a2a3');
      transport.emit('bestmove a2a3');
      await pumpEventQueue();

      // Now engine finishes draining and emits `readyok`.
      transport.emit('readyok');
      await pumpEventQueue();

      // Now search B's position and go commands are sent.
      expect(transport.sentCommands, contains('position fen $fenB'));
      transport.emit('info depth 15 multipv 1 score cp -20 pv c7c5');
      transport.emit('bestmove c7c5');

      final resultB = await evalB;
      expect(resultB.bestMoveUci, 'c7c5');
      expect(resultB.primary.cpWhite, 20);

      await engine.dispose();
    });

    test('rapid double-cancel stop-barrier ignores stale readyok from prior cancel',
        () async {
      final transport = _FakeUciTransport();
      final engine = StockfishIsolateEngine(transport: transport);

      final initFuture = engine.initialize();
      await pumpEventQueue();
      transport.emit('uciok');
      await pumpEventQueue();
      transport.emit('readyok');
      await initFuture;

      const fenA = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      const fenB =
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      const fenC =
          'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';

      // Start search A, then cancel it.
      final evalA = engine.evaluate(fenA);
      await pumpEventQueue();
      engine.cancelCurrent();
      await expectLater(evalA, throwsA(isA<EngineCancelledException>()));

      // Start search B (enters stop-barrier #1 -> sends `isready` #1).
      final evalB = engine.evaluate(fenB);
      await pumpEventQueue();
      expect(transport.sentCommands.last, 'isready');

      // Cancel search B while it is still waiting on stop-barrier #1.
      engine.cancelCurrent();
      await expectLater(evalB, throwsA(isA<EngineCancelledException>()));

      // Start search C (enters stop-barrier #2 -> sends `isready` #2).
      final evalC = engine.evaluate(fenC);
      await pumpEventQueue();
      expect(
        transport.sentCommands.where((c) => c == 'isready').length,
        3, // 1 init + 2 stop barriers
      );
      expect(transport.sentCommands, isNot(contains('position fen $fenC')));

      // Stale `readyok` from barrier #1 arrives: must NOT release barrier #2!
      transport.emit('readyok');
      await pumpEventQueue();
      expect(transport.sentCommands, isNot(contains('position fen $fenC')));

      // Stale `bestmove` from search A arrives: must be ignored!
      transport.emit('bestmove a2a3');
      await pumpEventQueue();

      // Fresh `readyok` for barrier #2 arrives: now search C starts.
      transport.emit('readyok');
      await pumpEventQueue();
      expect(transport.sentCommands, contains('position fen $fenC'));

      transport.emit('info depth 15 multipv 1 score cp 35 pv g1f3');
      transport.emit('bestmove g1f3');

      final resultC = await evalC;
      expect(resultC.bestMoveUci, 'g1f3');
      expect(resultC.primary.cpWhite, 35);

      await engine.dispose();
    });

    test('enforces initTimeout and allows subsequent retry to succeed',
        () async {
      final transport = _FakeUciTransport();
      final engine = StockfishIsolateEngine(
        transport: transport,
        initTimeout: const Duration(milliseconds: 30),
      );

      // Transport never replies to `uci` -> times out.
      await expectLater(
        engine.initialize(),
        throwsA(isA<TimeoutException>()),
      );

      // Retry succeeds when transport responds.
      final retryFuture = engine.initialize();
      await pumpEventQueue();
      transport.emit('uciok');
      await pumpEventQueue();
      transport.emit('readyok');
      await retryFuture;

      await engine.dispose();
    });

    test('enforces evalTimeout, sends stop, and arms stop-barrier for next eval',
        () async {
      final transport = _FakeUciTransport();
      final engine = StockfishIsolateEngine(
        transport: transport,
        evalTimeout: const Duration(milliseconds: 30),
      );

      final initFuture = engine.initialize();
      await pumpEventQueue();
      transport.emit('uciok');
      await pumpEventQueue();
      transport.emit('readyok');
      await initFuture;

      const fen1 = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      const fen2 =
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

      // Transport never emits `bestmove` -> eval times out and sends `stop`.
      await expectLater(
        engine.evaluate(fen1),
        throwsA(isA<TimeoutException>()),
      );
      expect(transport.sentCommands.last, 'stop');

      // Next eval must synchronize with `isready` / `readyok` before `go`.
      final nextEval = engine.evaluate(fen2);
      await pumpEventQueue();
      expect(transport.sentCommands.last, 'isready');
      transport.emit('readyok');
      await pumpEventQueue();
      transport.emit('info depth 12 multipv 1 score cp -15 pv e7e5');
      transport.emit('bestmove e7e5');

      final res = await nextEval;
      expect(res.bestMoveUci, 'e7e5');
      expect(res.primary.cpWhite, 15);

      await engine.dispose();
    });

    test('dispose during initialize/evaluate handshake aborts cleanly',
        () async {
      final transport = _FakeUciTransport();
      final engine = StockfishIsolateEngine(transport: transport);

      const fen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      final evalFuture = engine.evaluate(fen);
      await pumpEventQueue();
      expect(transport.sentCommands, contains('uci'));

      // Complete `uciok`, then dispose before `readyok` arrives.
      transport.emit('uciok');
      await pumpEventQueue();
      final disposeFuture = engine.dispose();

      await expectLater(evalFuture, throwsA(isA<EngineCancelledException>()));
      await disposeFuture;
      expect(transport.sentCommands, isNot(contains('position fen $fen')));
    });

    test('deduplicates concurrent initialize() calls and reads UCI id name',
        () async {
      final transport = _FakeUciTransport();
      final engine = StockfishIsolateEngine(transport: transport);

      final init1 = engine.initialize();
      final init2 = engine.initialize();
      await pumpEventQueue();

      expect(
        transport.sentCommands.where((c) => c == 'uci').length,
        1,
      );

      transport.emit('id name Stockfish 17');
      transport.emit('uciok');
      await pumpEventQueue();
      transport.emit('readyok');

      await Future.wait([init1, init2]);
      expect(engine.isFallback, isFalse);
      expect(engine.engineLabel, 'Stockfish 17');

      await engine.dispose();
    });

    test('spawns real background Isolate UCI worker via platform backend',
        () async {
      final engine = createPlatformChessEngine();
      expect(engine.isFallback, isTrue);
      expect(engine.engineLabel, contains('2-ply'));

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

  group('MultiStockfishUciTransport', () {
    test(
        'happy path: queues pre-start commands, forwards stdout, ignores quit until dispose',
        () async {
      final startCompleter = Completer<_FakeStockfishProcess>();
      final fakeProcess = _FakeStockfishProcess();
      var createCalls = 0;

      final transport = MultiStockfishUciTransport(
        createProcess: (_) {
          createCalls++;
          return startCompleter.future;
        },
      );

      final receivedLines = <String>[];
      final sub = transport.lines.listen(receivedLines.add);

      // Commands sent before process finishes starting are queued.
      expect(createCalls, 0);
      transport.send('uci');
      transport.send('isready');
      transport.send('quit'); // Ignored; dispose() owns shutdown.
      expect(createCalls, 1);

      startCompleter.complete(fakeProcess);
      await pumpEventQueue();

      expect(fakeProcess.writtenCommands, ['uci', 'isready']);
      expect(fakeProcess.writtenCommands, isNot(contains('quit')));

      // Forward stdout lines and handle subsequent direct sends.
      fakeProcess.emitStdout('uciok');
      fakeProcess.emitStdout('readyok');
      transport.send('go depth 10');
      await pumpEventQueue();

      expect(receivedLines, ['uciok', 'readyok']);
      expect(fakeProcess.writtenCommands, ['uci', 'isready', 'go depth 10']);

      await transport.dispose();
      expect(fakeProcess.disposeCount, 1);

      // Idempotent second dispose does not double-dispose process.
      await transport.dispose();
      expect(fakeProcess.disposeCount, 1);
      await sub.cancel();
    });

    test('transient startup failure resets state and allows successful retry',
        () async {
      var createCalls = 0;
      final fakeProcess = _FakeStockfishProcess();

      final transport = MultiStockfishUciTransport(
        createProcess: (_) async {
          createCalls++;
          if (createCalls == 1) {
            throw StateError('Simulated transient native init failure');
          }
          return fakeProcess;
        },
      );

      expect(createCalls, 0);
      final engine = StockfishIsolateEngine(
        transport: transport,
        engineLabel: 'Stockfish 19 (NNUE)',
      );

      // First attempt fails cleanly.
      await expectLater(engine.initialize(), throwsA(isA<StateError>()));
      expect(createCalls, 1);

      // Second attempt invokes createProcess again instead of hanging forever.
      final retryFuture = engine.initialize();
      await pumpEventQueue();
      expect(createCalls, 2);
      expect(fakeProcess.writtenCommands, contains('uci'));

      fakeProcess.emitStdout('uciok');
      await pumpEventQueue();
      fakeProcess.emitStdout('readyok');
      await retryFuture;

      await engine.dispose();
      expect(fakeProcess.disposeCount, 1);
    });

    test(
        'emits StateError on unexpected mid-search native exit and recovers on next attempt',
        () async {
      var createCalls = 0;
      final firstProcess = _FakeStockfishProcess();
      final secondProcess = _FakeStockfishProcess();

      final transport = MultiStockfishUciTransport(
        createProcess: (_) async {
          createCalls++;
          return createCalls == 1 ? firstProcess : secondProcess;
        },
      );

      final engine = StockfishIsolateEngine(transport: transport);

      final initFuture = engine.initialize();
      await pumpEventQueue();
      firstProcess.emitStdout('uciok');
      await pumpEventQueue();
      firstProcess.emitStdout('readyok');
      await initFuture;

      const fen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      final evalFuture = engine.evaluate(fen);
      await pumpEventQueue();

      // Simulate native Stockfish crashing mid-search (error state + stdout EOF).
      firstProcess.setState(StockfishState.error);
      await firstProcess.closeStdout();

      await expectLater(evalFuture, throwsA(isA<StateError>()));

      // Next evaluate() re-initializes on a fresh native process cleanly.
      final recoveredFuture = engine.evaluate(fen);
      await pumpEventQueue();
      expect(createCalls, 2);
      secondProcess.emitStdout('uciok');
      await pumpEventQueue();
      secondProcess.emitStdout('readyok');
      await pumpEventQueue();
      secondProcess.emitStdout('info depth 12 multipv 1 score cp 20 pv e2e4');
      secondProcess.emitStdout('bestmove e2e4');

      final eval = await recoveredFuture;
      expect(eval.bestMoveUci, 'e2e4');
      expect(eval.primary.cpWhite, 20);

      await engine.dispose();
      expect(secondProcess.disposeCount, 1);
    });

    test('emits StateError when writing to a non-ready process', () async {
      final notReadyProcess = _FakeStockfishProcess(
        initialState: StockfishState.starting,
      );
      final transport = MultiStockfishUciTransport(
        createProcess: (_) async => notReadyProcess,
      );

      final errors = <Object>[];
      final sub = transport.lines.listen((_) {}, onError: errors.add);

      transport.send('uci');
      await pumpEventQueue();

      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
      expect(notReadyProcess.writtenCommands, isEmpty);

      await sub.cancel();
      await transport.dispose();
    });

    test('dispose-during-start race disposes newly created process cleanly',
        () async {
      final startCompleter = Completer<_FakeStockfishProcess>();
      final lateProcess = _FakeStockfishProcess();

      final transport = MultiStockfishUciTransport(
        createProcess: (_) => startCompleter.future,
      );

      final errors = <Object>[];
      final sub = transport.lines.listen((_) {}, onError: errors.add);

      transport.send('uci');
      final disposeFuture = transport.dispose();

      // Process finishes starting after dispose() was already called.
      startCompleter.complete(lateProcess);
      await disposeFuture;

      expect(lateProcess.disposeCount, 1);
      expect(lateProcess.writtenCommands, isEmpty);
      expect(errors, isEmpty);

      await sub.cancel();
    });

    test('ignores quit command and disposes cleanly if never started', () async {
      var createCalls = 0;
      final transport = MultiStockfishUciTransport(
        createEngine: (_) async {
          createCalls++;
          throw StateError('Should not be called');
        },
      );

      transport.send('quit');
      expect(createCalls, 0);
      await transport.dispose();
    });
  });

  group('recommendedMobileThreads', () {
    test('scales half of logical cores clamped to [2, 6]', () {
      expect(recommendedMobileThreads(1), 2);
      expect(recommendedMobileThreads(2), 2);
      expect(recommendedMobileThreads(4), 2);
      expect(recommendedMobileThreads(8), 4);
      expect(recommendedMobileThreads(12), 6);
      expect(recommendedMobileThreads(16), 6);
    });
  });
}
