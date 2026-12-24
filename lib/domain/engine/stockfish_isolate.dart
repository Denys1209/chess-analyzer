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
            mateWhite = normalizeToWhiteMate(
              rawValue,
              isWhiteToMove: isWhiteToMove,
            );
            cpWhite = null;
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
  }) : _transport = transport;

  final UciTransport _transport;
  final int threads;
  final int hashMb;
  final int multiPv;

  StreamSubscription<String>? _lineSub;
  bool _initialized = false;
  bool _disposed = false;

  Completer<void>? _uciOkCompleter;
  Completer<void>? _readyOkCompleter;
  Completer<EngineEval>? _evalCompleter;
  UciOutputParser? _activeParser;

  @override
  Future<void> initialize() async {
    if (_disposed) {
      throw StateError('Cannot initialize a disposed StockfishIsolateEngine');
    }
    if (_initialized) return;

    _lineSub = _transport.lines.listen(_handleLine);

    _uciOkCompleter = Completer<void>();
    _transport.send('uci');
    await _uciOkCompleter!.future;

    _transport.send('setoption name Threads value $threads');
    _transport.send('setoption name Hash value $hashMb');
    _transport.send('setoption name MultiPV value $multiPv');

    _readyOkCompleter = Completer<void>();
    _transport.send('isready');
    await _readyOkCompleter!.future;

    _initialized = true;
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
    }

    if (_evalCompleter != null && !_evalCompleter!.isCompleted) {
      cancelCurrent();
    }

    final isWhiteToMove = _isWhiteToMoveFromFen(fen);
    _activeParser = UciOutputParser(isWhiteToMove: isWhiteToMove);
    final completer = Completer<EngineEval>();
    _evalCompleter = completer;

    _transport.send('position fen $fen');
    _transport.send('go depth $depth movetime $movetimeMs');

    return completer.future;
  }

  @override
  void cancelCurrent() {
    final completer = _evalCompleter;
    _evalCompleter = null;
    _activeParser = null;
    if (completer != null && !completer.isCompleted) {
      _transport.send('stop');
      completer.completeError(const EngineCancelledException());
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
    if (_readyOkCompleter != null && !_readyOkCompleter!.isCompleted) {
      _readyOkCompleter!
          .completeError(const EngineCancelledException('Disposed'));
    }
    _transport.send('quit');
    await _lineSub?.cancel();
    _lineSub = null;
    await _transport.dispose();
  }

  void _handleLine(String rawLine) {
    final line = rawLine.trim();
    if (line.isEmpty) return;

    if (line == 'uciok') {
      if (_uciOkCompleter != null && !_uciOkCompleter!.isCompleted) {
        _uciOkCompleter!.complete();
      }
      return;
    }

    if (line == 'readyok') {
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
