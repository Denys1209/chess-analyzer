import 'stockfish_isolate.dart';
import 'stockfish_backend_native.dart'
    if (dart.library.html) 'stockfish_backend_web.dart';

/// Creates the platform-appropriate [ChessEngine] instance.
///
/// On native platforms (Android/iOS/Desktop), spawns [StockfishIsolateEngine]
/// backed by a dedicated background `Isolate` UCI worker.
/// On Flutter Web, returns [HeuristicFallbackEngine].
ChessEngine createPlatformChessEngine() => createBackendChessEngine();
