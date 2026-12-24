import 'stockfish_isolate.dart';

/// Web engine factory using [HeuristicFallbackEngine] (since `dart:isolate`
/// and native FFI Stockfish binaries are unavailable on Flutter Web).
ChessEngine createBackendChessEngine() {
  return HeuristicFallbackEngine(yieldBetweenCalls: true);
}
