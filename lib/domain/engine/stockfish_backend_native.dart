import 'dart:async';
import 'dart:isolate';

import '../../core/utils/win_probability.dart';
import 'stockfish_isolate.dart';

/// Native (Android/iOS/Desktop) engine factory.
///
/// Spawns a dedicated background [Isolate] speaking full UCI protocol
/// (`uci`, `setoption name Threads value 2`, `setoption name Hash value 32`,
/// `setoption name MultiPV value 2`, `isready`, `position fen ...`,
/// `go depth 15 movetime 250`, `stop`, `quit`).
///
/// Native Stockfish FFI integration hook:
/// `pub.dev/packages/stockfish` currently pins `sdk: <3.0.0` and
/// `multistockfish` requires `sdk: ^3.7.0`, neither of which resolves on
/// Dart 3.2.1. To bind a compiled Stockfish C++ shared library (`libstockfish.so`
/// on Android / `stockfish.framework` on iOS), replace `_isolateEntryPoint`
/// with a `dart:ffi` DynamicLibrary binding that forwards UCI commands to
/// `stockfish_stdin` and streams `stockfish_stdout` lines back through
/// `replyPort.send(line)`.
ChessEngine createBackendChessEngine() {
  return StockfishIsolateEngine(
    transport: IsolateUciTransport(),
    threads: 2,
    hashMb: 32,
    multiPv: 2,
    isFallback: true,
    engineLabel: 'Heuristic Fallback (2-ply)',
  );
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
