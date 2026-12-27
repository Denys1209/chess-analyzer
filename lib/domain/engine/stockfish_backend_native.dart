import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:multistockfish/multistockfish.dart';

import '../../core/utils/win_probability.dart';
import 'stockfish_isolate.dart';

/// Computes the recommended number of Stockfish search threads for mobile
/// devices, using half of available logical cores clamped to `[2, 6]`.
int recommendedMobileThreads(int processorCount) =>
    (processorCount ~/ 2).clamp(2, 6);

/// Native (Android/iOS/Desktop) engine factory.
///
/// On **Android and iOS**, uses real on-device **Stockfish 19 (NNUE)** via
/// `multistockfish` (`StockfishFlavor.light`, bundled ~1 MB NNUE, 100% offline)
/// running on auto-scaled native C++ threads (`recommendedMobileThreads`, 2–6)
/// with `Hash 64`, `MultiPV 2`, and configurable depth/movetime budgets.
///
/// On **Desktop (Windows/Linux/macOS)** — where `multistockfish` does not ship
/// desktop binaries — falls back to [IsolateUciTransport] running the 2-ply
/// heuristic responder in a dedicated Dart [Isolate] so desktop runs and unit
/// tests continue working out of the box.
ChessEngine createBackendChessEngine() {
  if (Platform.isAndroid || Platform.isIOS) {
    return StockfishIsolateEngine(
      transport: MultiStockfishUciTransport(flavor: StockfishFlavor.light),
      threads: recommendedMobileThreads(Platform.numberOfProcessors),
      hashMb: 64,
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

/// Minimal abstraction over a native [Stockfish] instance so
/// [MultiStockfishUciTransport] can be unit-tested without native FFI.
abstract class StockfishProcess {
  /// Lifecycle state of the native engine (`starting`, `ready`, `error`, `disposed`).
  ValueListenable<StockfishState> get state;

  /// Stream of stdout lines emitted by the native engine.
  Stream<String> get stdout;

  /// Writes a single UCI command line to the native engine's stdin.
  void writeStdin(String command);

  /// Cleanly shuts down the native engine and frees its resources.
  Future<void> dispose();
}

class _NativeStockfishProcess implements StockfishProcess {
  _NativeStockfishProcess(this._stockfish);

  final Stockfish _stockfish;

  @override
  ValueListenable<StockfishState> get state => _stockfish.state;

  @override
  Stream<String> get stdout => _stockfish.stdout;

  @override
  void writeStdin(String command) {
    _stockfish.stdin = command;
  }

  @override
  Future<void> dispose() => _stockfish.dispose();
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
    Future<StockfishProcess> Function(StockfishFlavor flavor)? createProcess,
  }) : _createProcess = createProcess ??
            (createEngine != null
                ? ((f) async => _NativeStockfishProcess(await createEngine(f)))
                : _defaultCreateProcess);

  final StockfishFlavor flavor;
  final Future<StockfishProcess> Function(StockfishFlavor flavor)
      _createProcess;

  final StreamController<String> _linesController =
      StreamController<String>.broadcast();
  final List<String> _pendingCommands = <String>[];

  Future<void>? _startFuture;
  StockfishProcess? _process;
  StreamSubscription<String>? _stdoutSub;
  VoidCallback? _stateListener;
  bool _disposed = false;

  static Future<StockfishProcess> _defaultCreateProcess(
    StockfishFlavor flavor,
  ) async {
    final stockfish = await Stockfish.create(flavor: flavor);
    return _NativeStockfishProcess(stockfish);
  }

  @override
  Stream<String> get lines => _linesController.stream;

  void _ensureStarted() {
    if (_startFuture != null || _disposed) return;
    _startFuture = _doStart();
  }

  Future<void> _doStart() async {
    try {
      final process = await _createProcess(flavor);
      if (_disposed) {
        _startFuture = null;
        await process.dispose();
        return;
      }
      _process = process;

      void onStateChanged() {
        final current = process.state.value;
        if (current == StockfishState.error ||
            current == StockfishState.disposed) {
          _handleUnexpectedExit(process);
        }
      }

      _stateListener = onStateChanged;
      process.state.addListener(onStateChanged);

      _stdoutSub = process.stdout.listen(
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
        onDone: () => _handleUnexpectedExit(process),
      );

      if (process.state.value == StockfishState.error ||
          process.state.value == StockfishState.disposed) {
        _handleUnexpectedExit(process);
        return;
      }

      final queued = List<String>.from(_pendingCommands);
      _pendingCommands.clear();
      for (final cmd in queued) {
        if (_disposed || !identical(_process, process)) break;
        _writeToEngine(process, cmd);
      }
    } catch (error, stackTrace) {
      _startFuture = null;
      _pendingCommands.clear();
      if (!_linesController.isClosed) {
        _linesController.addError(error, stackTrace);
      }
    }
  }

  void _handleUnexpectedExit(StockfishProcess process) {
    if (_disposed || !identical(_process, process)) return;
    final listener = _stateListener;
    _stateListener = null;
    if (listener != null) {
      process.state.removeListener(listener);
    }
    final sub = _stdoutSub;
    _stdoutSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    _process = null;
    _startFuture = null;
    _pendingCommands.clear();
    if (!_linesController.isClosed) {
      _linesController.addError(
        StateError('Native Stockfish engine exited unexpectedly'),
      );
    }
  }

  void _writeToEngine(StockfishProcess process, String command) {
    if (_disposed) return;
    if (process.state.value != StockfishState.ready) {
      if (!_linesController.isClosed) {
        _linesController.addError(
          StateError(
            'Native Stockfish engine is not ready '
            '(state: ${process.state.value.name})',
          ),
        );
      }
      return;
    }
    process.writeStdin(command);
  }

  @override
  void send(String command) {
    if (_disposed) return;
    // Let [dispose] handle native Stockfish shutdown cleanly via
    // `Stockfish.dispose()` so its reader thread drains the pipe properly.
    if (command.trim() == 'quit') return;

    final process = _process;
    if (process != null) {
      _writeToEngine(process, command);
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
    _startFuture = null;
    if (startFuture != null) {
      try {
        await startFuture;
      } catch (_) {
        // Ignore startup errors during teardown.
      }
    }
    final process = _process;
    _process = null;
    final listener = _stateListener;
    _stateListener = null;
    if (process != null && listener != null) {
      process.state.removeListener(listener);
    }
    await _stdoutSub?.cancel();
    _stdoutSub = null;
    if (process != null) {
      await process.dispose();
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
