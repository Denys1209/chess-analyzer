import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:multistockfish/multistockfish.dart';

import '../../core/utils/win_probability.dart';
import 'stockfish_isolate.dart';

/// Native (Android/iOS/Desktop) engine factory.
///
/// On **Android and iOS**, uses real on-device **Stockfish 19 (NNUE)** via
/// `multistockfish` (`StockfishFlavor.light`, bundled ~1 MB NNUE, 100% offline)
/// running on its own native C++ threads and speaking full UCI protocol
/// (`Threads 2`, `Hash 32`, `MultiPV 2`, `go depth 15 movetime 250`).
///
/// On **Desktop (Windows/Linux/macOS)** — where `multistockfish` does not ship
/// desktop binaries — falls back to [IsolateUciTransport] running the 2-ply
/// heuristic responder in a dedicated Dart [Isolate] so desktop runs and unit
/// tests continue working out of the box.
ChessEngine createBackendChessEngine() {
  if (Platform.isAndroid || Platform.isIOS) {
    return StockfishIsolateEngine(
      transport: MultiStockfishUciTransport(flavor: StockfishFlavor.light),
      threads: 2,
      hashMb: 32,
      multiPv: 2,
      isFallback: false,
      engineLabel: 'Stockfish 19 (NNUE)',
    );
  }

  return StockfishIsolateEngine(
    transport: IsolateUciTransport(),
    threads: 2,
    hashMb: 32,
    multiPv: 2,
    isFallback: true,
    engineLabel: 'Heuristic Fallback (2-ply)',
  );
}

/// [UciTransport] backed by the native C++ Stockfish engine from
/// `package:multistockfish` (Android & iOS).
///
/// Lazily starts [Stockfish.create] on the first [send] call so merely
/// constructing the provider does not spawn native threads until analysis
/// actually starts.
class MultiStockfishUciTransport implements UciTransport {
  MultiStockfishUciTransport({
    this.flavor = StockfishFlavor.light,
    Future<Stockfish> Function(StockfishFlavor flavor)? createEngine,
  }) : _createEngine = createEngine ?? _defaultCreateEngine;

  final StockfishFlavor flavor;
  final Future<Stockfish> Function(StockfishFlavor flavor) _createEngine;

  final StreamController<String> _linesController =
      StreamController<String>.broadcast();
  final List<String> _pendingCommands = <String>[];

  Future<void>? _startFuture;
  Stockfish? _stockfish;
  StreamSubscription<String>? _stdoutSub;
  bool _disposed = false;

  static Future<Stockfish> _defaultCreateEngine(StockfishFlavor flavor) {
    return Stockfish.create(flavor: flavor);
  }

  @override
  Stream<String> get lines => _linesController.stream;

  void _ensureStarted() {
    if (_startFuture != null || _disposed) return;
    _startFuture = _doStart();
  }

  Future<void> _doStart() async {
    try {
      final engine = await _createEngine(flavor);
      if (_disposed) {
        await engine.dispose();
        return;
      }
      _stockfish = engine;
      _stdoutSub = engine.stdout.listen(
        (line) {
          if (!_linesController.isClosed) {
            _linesController.add(line);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!_linesController.isClosed) {
            _linesController.addError(error, stackTrace);
          }
        },
      );

      for (final cmd in _pendingCommands) {
        _writeToEngine(engine, cmd);
      }
      _pendingCommands.clear();
    } catch (error, stackTrace) {
      _pendingCommands.clear();
      if (!_linesController.isClosed) {
        _linesController.addError(error, stackTrace);
      }
    }
  }

  void _writeToEngine(Stockfish engine, String command) {
    if (_disposed) return;
    if (engine.state.value != StockfishState.ready) return;
    engine.stdin = command;
  }

  @override
  void send(String command) {
    if (_disposed) return;
    // Let [dispose] handle native Stockfish shutdown cleanly via
    // `Stockfish.dispose()` so its reader thread drains the pipe properly.
    if (command.trim() == 'quit') return;

    final engine = _stockfish;
    if (engine != null) {
      _writeToEngine(engine, command);
    } else {
      _pendingCommands.add(command);
      _ensureStarted();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _pendingCommands.clear();
    final startFuture = _startFuture;
    if (startFuture != null) {
      try {
        await startFuture;
      } catch (_) {
        // Ignore startup errors during teardown.
      }
    }
    await _stdoutSub?.cancel();
    _stdoutSub = null;
    final engine = _stockfish;
    _stockfish = null;
    if (engine != null) {
      await engine.dispose();
    }
    if (!_linesController.isClosed) {
      await _linesController.close();
    }
  }
}

/// [UciTransport] running a UCI responder inside a dedicated Dart [Isolate].
class IsolateUciTransport implements UciTransport {
  IsolateUciTransport() {
    _spawnFuture = _spawn();
  }

  final StreamController<String> _linesController =
      StreamController<String>.broadcast();
  final List<String> _pendingCommands = <String>[];

  late final Future<void> _spawnFuture;
  Isolate? _isolate;
  ReceivePort? _receivePort;
  SendPort? _workerSendPort;
  bool _disposed = false;

  @override
  Stream<String> get lines => _linesController.stream;

  Future<void> _spawn() async {
    final receivePort = ReceivePort();
    _receivePort = receivePort;

    final readyCompleter = Completer<SendPort>();
    receivePort.listen((dynamic message) {
      if (message is SendPort) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete(message);
        }
      } else if (message is String) {
        if (!_linesController.isClosed) {
          _linesController.add(message);
        }
      }
    });

    _isolate = await Isolate.spawn<SendPort>(
      _isolateUciWorkerEntry,
      receivePort.sendPort,
      debugName: 'stockfish_uci_worker',
    );

    final sendPort = await readyCompleter.future;
    if (_disposed) {
      sendPort.send('quit');
      return;
    }

    _workerSendPort = sendPort;
    for (final cmd in _pendingCommands) {
      sendPort.send(cmd);
    }
    _pendingCommands.clear();
  }

  @override
  void send(String command) {
    if (_disposed) return;
    final port = _workerSendPort;
    if (port != null) {
      port.send(command);
    } else {
      _pendingCommands.add(command);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _spawnFuture;
    } catch (_) {
      // Ignore startup errors during teardown.
    }
    _workerSendPort?.send('quit');
    _receivePort?.close();
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    if (!_linesController.isClosed) {
      await _linesController.close();
    }
  }
}

/// Background Isolate UCI worker entry point.
///
/// Speaks the standard UCI protocol (`uci`, `setoption`, `isready`,
/// `position fen`, `go`, `stop`, `quit`) using [HeuristicFallbackEngine]
/// until native FFI Stockfish binaries are linked.
void _isolateUciWorkerEntry(SendPort replyPort) {
  final commandPort = ReceivePort();
  replyPort.send(commandPort.sendPort);

  String currentFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  commandPort.listen((dynamic message) {
    if (message is! String) return;
    final cmd = message.trim();

    if (cmd == 'uci') {
      replyPort.send('id name ChessAnalyzer Heuristic Fallback (2-ply)');
      replyPort.send('id author ChessAnalyzer');
      replyPort.send('option name Threads type spin default 2 min 1 max 16');
      replyPort.send('option name Hash type spin default 32 min 1 max 512');
      replyPort.send('option name MultiPV type spin default 2 min 1 max 4');
      replyPort.send('uciok');
      return;
    }

    if (cmd.startsWith('setoption ')) {
      return;
    }

    if (cmd == 'isready') {
      replyPort.send('readyok');
      return;
    }

    if (cmd.startsWith('position fen ')) {
      currentFen = cmd.substring('position fen '.length).trim();
      return;
    }

    if (cmd.startsWith('go ')) {
      final isWhiteToMove = _isWhiteTurn(currentFen);
      final eval = HeuristicFallbackEngine.evaluatePositionSync(currentFen);

      _emitInfoLine(
        replyPort,
        rank: 1,
        cpWhite: eval.primary.cpWhite,
        mateWhite: eval.primary.mateWhite,
        pvUci: eval.primary.pvUci,
        isWhiteToMove: isWhiteToMove,
      );

      if (eval.secondary != null) {
        _emitInfoLine(
          replyPort,
          rank: 2,
          cpWhite: eval.secondary!.cpWhite,
          mateWhite: eval.secondary!.mateWhite,
          pvUci: eval.secondary!.pvUci,
          isWhiteToMove: isWhiteToMove,
        );
      }

      final best = eval.bestMoveUci.isEmpty ? '(none)' : eval.bestMoveUci;
      replyPort.send('bestmove $best');
      return;
    }

    if (cmd == 'stop') {
      return;
    }

    if (cmd == 'quit') {
      commandPort.close();
    }
  });
}

void _emitInfoLine(
  SendPort replyPort, {
  required int rank,
  required int? cpWhite,
  required int? mateWhite,
  required List<String> pvUci,
  required bool isWhiteToMove,
}) {
  final scorePart = mateWhite != null
      ? 'mate ${normalizeToWhiteMate(mateWhite, isWhiteToMove: isWhiteToMove)}'
      : 'cp ${normalizeToWhiteCp(cpWhite ?? 0, isWhiteToMove: isWhiteToMove)}';
  final pvPart = pvUci.isEmpty ? '' : ' pv ${pvUci.join(' ')}';
  // Report honest search depth (2-ply heuristic fallback).
  replyPort.send('info depth 2 multipv $rank score $scorePart$pvPart');
}

bool _isWhiteTurn(String fen) {
  final parts = fen.split(RegExp(r'\s+'));
  return parts.length < 2 || parts[1] == 'w';
}
