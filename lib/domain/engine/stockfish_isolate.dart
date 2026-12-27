import 'dart:async';

import '../../core/utils/win_probability.dart';
import '../models/engine_eval.dart';
import 'chess_rules.dart';

/// Exception thrown when an in-flight engine evaluation is cancelled.
class EngineCancelledException implements Exception {
  const EngineCancelledException([this.message = 'Engine evaluation cancelled']);

  final String message;

  @override
  String toString() => 'EngineCancelledException: $message';
}

/// Abstract interface for a UCI chess evaluation engine.
abstract class ChessEngine {
  /// Initializes engine resources and options (threads, hash, MultiPV).
  Future<void> initialize();

  /// Evaluates [fen] up to [depth] or [movetimeMs] and returns MultiPV results.
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  });

  /// Immediately aborts any in-flight evaluation.
  void cancelCurrent();

  /// Releases all engine resources.
  Future<void> dispose();
}

/// Bidirectional line-oriented UCI transport (native FFI, Isolate, or mock).
abstract class UciTransport {
  /// Stream of stdout lines emitted by the UCI engine.
  Stream<String> get lines;

  /// Sends a single UCI command line to the engine.
  void send(String command);

  /// Closes the transport and terminates the underlying engine.
  Future<void> dispose();
}

/// Pure-Dart parser for UCI `info` (MultiPV 1/2, cp/mate, pv) and `bestmove`.
class UciOutputParser {
  UciOutputParser({required this.isWhiteToMove});

  final bool isWhiteToMove;

  final Map<int, _ParsedPvLine> _lines = <int, _ParsedPvLine>{};
  String? _bestMoveUci;

  /// Whether `bestmove` has been received for the current search.
  bool get isComplete => _bestMoveUci != null;

  /// Feeds a single UCI output line into the parser.
  void parseLine(String rawLine) {
    final line = rawLine.trim();
    if (line.isEmpty) return;

    if (line.startsWith('bestmove ')) {
      final tokens = line.split(RegExp(r'\s+'));
      if (tokens.length >= 2) {
        final rawMove = tokens[1];
        _bestMoveUci = rawMove == '(none)' ? '' : rawMove;
      } else {
        _bestMoveUci = '';
      }
      return;
    }

    if (!line.startsWith('info ')) return;

    final tokens = line.split(RegExp(r'\s+'));
    int depth = 0;
    int multiPv = 1;
    int? cpWhite;
    int? mateWhite;
    List<String> pvUci = const <String>[];

    for (var i = 1; i < tokens.length; i++) {
      final token = tokens[i];
      if (token == 'lowerbound' || token == 'upperbound') {
        // Ignore aspiration-window fail-low / fail-high bounds so they never
        // overwrite exact scores from the search.
        return;
      }
      if (token == 'depth' && i + 1 < tokens.length) {
        depth = int.tryParse(tokens[i + 1]) ?? depth;
        i++;
      } else if (token == 'multipv' && i + 1 < tokens.length) {
        multiPv = int.tryParse(tokens[i + 1]) ?? multiPv;
        i++;
      } else if (token == 'score' && i + 2 < tokens.length) {
        final scoreType = tokens[i + 1];
        final rawValue = int.tryParse(tokens[i + 2]);
        if (rawValue != null) {
          if (scoreType == 'cp') {
            cpWhite = normalizeToWhiteCp(
              rawValue,
              isWhiteToMove: isWhiteToMove,
            );
            mateWhite = null;
          } else if (scoreType == 'mate') {
            if (rawValue == 0) {
              // UCI `score mate 0` means side-to-move is already checkmated.
              mateWhite = 0;
              cpWhite = isWhiteToMove ? -mateCpClamp : mateCpClamp;
            } else {
              mateWhite = normalizeToWhiteMate(
                rawValue,
                isWhiteToMove: isWhiteToMove,
              );
              cpWhite = null;
            }
          }
        }
        i += 2;
      } else if (token == 'pv' && i + 1 < tokens.length) {
        pvUci = tokens.sublist(i + 1);
        break;
      }
    }

    if (cpWhite == null && mateWhite == null) return;
    if (multiPv < 1 || multiPv > 2) return;

    final existing = _lines[multiPv];
    if (existing == null || depth >= existing.depth) {
      _lines[multiPv] = _ParsedPvLine(
        depth: depth,
        line: EngineLine(
          rank: multiPv,
          cpWhite: cpWhite,
          mateWhite: mateWhite,
          pvUci: pvUci,
        ),
      );
    }
  }

  /// Builds the final [EngineEval] from parsed MultiPV lines and `bestmove`.
  EngineEval buildResult() {
    final primaryLine = _lines[1]?.line ??
        EngineLine(
          rank: 1,
          cpWhite: 0,
          pvUci: (_bestMoveUci != null && _bestMoveUci!.isNotEmpty)
              ? <String>[_bestMoveUci!]
              : const <String>[],
        );

    final resolvedBestMove = (_bestMoveUci != null && _bestMoveUci!.isNotEmpty)
        ? _bestMoveUci!
        : (primaryLine.firstMoveUci ?? '');

    return EngineEval(
      bestMoveUci: resolvedBestMove,
      primary: primaryLine,
      secondary: _lines[2]?.line,
    );
  }
}

class _ParsedPvLine {
  const _ParsedPvLine({required this.depth, required this.line});

  final int depth;
  final EngineLine line;
}

/// UCI Stockfish engine controller that communicates over a [UciTransport]
/// (typically backed by a dedicated background `Isolate` on native platforms).
class StockfishIsolateEngine implements ChessEngine {
  StockfishIsolateEngine({
    required UciTransport transport,
    this.threads = 2,
    this.hashMb = 32,
    this.multiPv = 2,
    this.isFallback = false,
    this.initTimeout = const Duration(seconds: 10),
    this.evalTimeout = const Duration(seconds: 15),
    String? engineLabel,
  })  : _transport = transport,
        _engineLabel = engineLabel;

  final UciTransport _transport;
  final int threads;
  final int hashMb;
  final int multiPv;

  /// Whether this engine is backed by the lightweight 2-ply heuristic fallback
  /// rather than a full native Stockfish FFI binary.
  final bool isFallback;

  /// Safety timeout for the UCI startup handshake (`uciok` / `readyok`).
  final Duration initTimeout;

  /// Safety timeout for a single evaluation or stop-barrier synchronization.
  final Duration evalTimeout;

  final String? _engineLabel;
  String? _reportedIdName;

  /// Human-readable engine name (explicit override, UCI `id name`, or default).
  String get engineLabel =>
      _engineLabel ??
      _reportedIdName ??
      (isFallback ? 'Heuristic Fallback (2-ply)' : 'UCI Chess Engine');

  StreamSubscription<String>? _lineSub;
  Future<void>? _initFuture;
  bool _initialized = false;
  bool _disposed = false;
  bool _needsStopBarrier = false;
  bool _waitingForStopBarrier = false;
  int _pendingBarrierReadyOks = 0;
  int _evalGeneration = 0;

  Completer<void>? _uciOkCompleter;
  Completer<void>? _readyOkCompleter;
  Completer<EngineEval>? _evalCompleter;
  UciOutputParser? _activeParser;

  @override
  Future<void> initialize() {
    if (_disposed) {
      return Future<void>.error(
        StateError('Cannot initialize a disposed StockfishIsolateEngine'),
      );
    }
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    try {
      await _lineSub?.cancel();
      _lineSub = null;
      if (_disposed) {
        throw const EngineCancelledException('Disposed');
      }

      _lineSub = _transport.lines.listen(
        _handleLine,
        onError: _handleTransportError,
      );

      final uciOk = Completer<void>();
      _uciOkCompleter = uciOk;
      _transport.send('uci');
      await uciOk.future.timeout(initTimeout);
      if (_disposed) {
        throw const EngineCancelledException('Disposed');
      }

      _transport.send('setoption name Threads value $threads');
      _transport.send('setoption name Hash value $hashMb');
      _transport.send('setoption name MultiPV value $multiPv');

      final readyOk = Completer<void>();
      _readyOkCompleter = readyOk;
      _transport.send('isready');
      await readyOk.future.timeout(initTimeout);
      if (_disposed) {
        throw const EngineCancelledException('Disposed');
      }

      _initialized = true;
    } catch (_) {
      _uciOkCompleter = null;
      _readyOkCompleter = null;
      _initFuture = null;
      await _lineSub?.cancel();
      _lineSub = null;
      rethrow;
    }
  }

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    if (_disposed) {
      throw StateError('Cannot evaluate on a disposed StockfishIsolateEngine');
    }
    if (!_initialized) {
      await initialize();
      if (_disposed) {
        throw const EngineCancelledException('Disposed');
      }
    }

    if ((_evalCompleter != null && !_evalCompleter!.isCompleted) ||
        _waitingForStopBarrier) {
      cancelCurrent();
    }

    final generation = ++_evalGeneration;

    // UCI stop-barrier: after an aborted search (`stop`), synchronize with
    // `isready` / `readyok` before sending the next `position` + `go` so a
    // stale `bestmove` from the aborted search can never resolve this request.
    if (_needsStopBarrier) {
      _needsStopBarrier = false;
      _waitingForStopBarrier = true;
      _pendingBarrierReadyOks++;
      final barrier = Completer<void>();
      _readyOkCompleter = barrier;
      _transport.send('isready');
      try {
        await barrier.future.timeout(evalTimeout);
      } on TimeoutException {
        _needsStopBarrier = true;
        rethrow;
      } finally {
        if (identical(_readyOkCompleter, barrier)) {
          _readyOkCompleter = null;
          _waitingForStopBarrier = false;
        }
      }
      if (_disposed || generation != _evalGeneration) {
        throw const EngineCancelledException();
      }
    }

    final isWhiteToMove = _isWhiteToMoveFromFen(fen);
    _activeParser = UciOutputParser(isWhiteToMove: isWhiteToMove);
    final completer = Completer<EngineEval>();
    _evalCompleter = completer;

    _transport.send('position fen $fen');
    _transport.send('go depth $depth movetime $movetimeMs');

    try {
      return await completer.future.timeout(evalTimeout);
    } on TimeoutException {
      if (identical(_evalCompleter, completer)) {
        _evalCompleter = null;
        _activeParser = null;
        _needsStopBarrier = true;
        _transport.send('stop');
      }
      rethrow;
    }
  }

  @override
  void cancelCurrent() {
    _evalGeneration++;
    final completer = _evalCompleter;
    _evalCompleter = null;
    _activeParser = null;
    if (completer != null && !completer.isCompleted) {
      _needsStopBarrier = true;
      _transport.send('stop');
      completer.completeError(const EngineCancelledException());
    }
    if (_waitingForStopBarrier &&
        _readyOkCompleter != null &&
        !_readyOkCompleter!.isCompleted) {
      final barrier = _readyOkCompleter!;
      _readyOkCompleter = null;
      _waitingForStopBarrier = false;
      _needsStopBarrier = true;
      barrier.completeError(const EngineCancelledException());
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    cancelCurrent();
    if (_uciOkCompleter != null && !_uciOkCompleter!.isCompleted) {
      _uciOkCompleter!.completeError(const EngineCancelledException('Disposed'));
    }
    _uciOkCompleter = null;
    if (_readyOkCompleter != null && !_readyOkCompleter!.isCompleted) {
      _readyOkCompleter!
          .completeError(const EngineCancelledException('Disposed'));
    }
    _readyOkCompleter = null;
    _pendingBarrierReadyOks = 0;
    _transport.send('quit');
    await _lineSub?.cancel();
    _lineSub = null;
    await _transport.dispose();
  }

  void _handleLine(String rawLine) {
    final line = rawLine.trim();
    if (line.isEmpty) return;

    if (line.startsWith('id name ')) {
      final name = line.substring('id name '.length).trim();
      if (name.isNotEmpty) {
        _reportedIdName = name;
      }
      return;
    }

    if (line == 'uciok') {
      if (_uciOkCompleter != null && !_uciOkCompleter!.isCompleted) {
        _uciOkCompleter!.complete();
      }
      return;
    }

    if (line == 'readyok') {
      if (_initialized && _pendingBarrierReadyOks > 0) {
        _pendingBarrierReadyOks--;
        if (_pendingBarrierReadyOks > 0) {
          // Stale `readyok` from a previously cancelled stop-barrier; keep
          // waiting for the current barrier's `readyok`.
          return;
        }
      }
      if (_readyOkCompleter != null && !_readyOkCompleter!.isCompleted) {
        _readyOkCompleter!.complete();
      }
      return;
    }

    final parser = _activeParser;
    final completer = _evalCompleter;
    if (parser == null || completer == null || completer.isCompleted) {
      return;
    }

    parser.parseLine(line);
    if (parser.isComplete) {
      _activeParser = null;
      _evalCompleter = null;
      completer.complete(parser.buildResult());
    }
  }

  void _handleTransportError(Object error, StackTrace stackTrace) {
    _initialized = false;
    _initFuture = null;
    _needsStopBarrier = false;
    _waitingForStopBarrier = false;
    _pendingBarrierReadyOks = 0;

    final uciOk = _uciOkCompleter;
    _uciOkCompleter = null;
    if (uciOk != null && !uciOk.isCompleted) {
      uciOk.completeError(error, stackTrace);
    }

    final readyOk = _readyOkCompleter;
    _readyOkCompleter = null;
    if (readyOk != null && !readyOk.isCompleted) {
      readyOk.completeError(error, stackTrace);
    }

    final evalCompleter = _evalCompleter;
    _evalCompleter = null;
    _activeParser = null;
    if (evalCompleter != null && !evalCompleter.isCompleted) {
      evalCompleter.completeError(error, stackTrace);
    }
  }

  static bool _isWhiteToMoveFromFen(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) return true;
    return parts[1] == 'w';
  }
}

/// Fast deterministic `dartchess`-based heuristic engine implementing
/// [ChessEngine]. Used on Flutter Web, desktop tests, and as a fallback when
/// native Stockfish FFI binaries are unavailable.
class HeuristicFallbackEngine implements ChessEngine {
  HeuristicFallbackEngine({this.yieldBetweenCalls = true});

  final bool yieldBetweenCalls;
  bool _cancelled = false;

  /// Always `true` for the 2-ply heuristic fallback engine.
  bool get isFallback => true;

  /// Honest human-readable label for the heuristic engine.
  String get engineLabel => 'Heuristic Fallback (2-ply)';

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    _cancelled = false;
    if (yieldBetweenCalls) {
      await Future<void>.delayed(Duration.zero);
    }
    if (_cancelled) {
      throw const EngineCancelledException();
    }
    return evaluatePositionSync(fen);
  }

  @override
  void cancelCurrent() {
    _cancelled = true;
  }

  @override
  Future<void> dispose() async {
    _cancelled = true;
  }

  /// Synchronously evaluates [fen] and returns MultiPV #1 and #2 lines.
  static EngineEval evaluatePositionSync(String fen) {
    return evaluatePositionSyncRules(fen);
  }
}

/// Metadata helpers on any [ChessEngine] instance without requiring mock
/// implementations to override extra getters.
extension ChessEngineMetadata on ChessEngine {
  /// Whether this engine is running the lightweight 2-ply heuristic fallback.
  bool get isFallback {
    final self = this;
    if (self is StockfishIsolateEngine) return self.isFallback;
    if (self is HeuristicFallbackEngine) return self.isFallback;
    return false;
  }

  /// Human-readable engine label.
  String get engineLabel {
    final self = this;
    if (self is StockfishIsolateEngine) return self.engineLabel;
    if (self is HeuristicFallbackEngine) return self.engineLabel;
    return runtimeType.toString();
  }
}
