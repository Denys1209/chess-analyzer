import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../data/remote/chesscom_api_client.dart';
import '../../domain/coach/eco_book.dart';
import '../../domain/coach/motif_detector.dart';
import '../../domain/coach/template_realizer.dart';
import '../../domain/engine/game_analyzer.dart';
import '../../domain/engine/stockfish_backend.dart';
import '../../domain/engine/stockfish_isolate.dart';
import '../../domain/models/insights_models.dart';

/// Provides the local Drift SQLite database instance.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Provides the Chess.com Public API client.
final chessComApiClientProvider = Provider<ChessComApiClient>((ref) {
  final client = ChessComApiClient();
  ref.onDispose(client.dispose);
  return client;
});

/// Provides the platform chess evaluation engine (Stockfish Isolate on native,
/// heuristic fallback on Web).
final chessEngineProvider = Provider<ChessEngine>((ref) {
  final engine = createPlatformChessEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

/// Provides the PGN mainline parser runner (uses `Isolate.run` on native).
final pgnParseRunnerProvider = Provider<PgnParseRunner>((ref) {
  return GameAnalyzer.parsePgnOffMainThread;
});

/// Loads and caches the bundled ECO opening book asset.
final ecoBookProvider = FutureProvider<EcoBook>((ref) async {
  try {
    return await EcoBook.loadFromAssets();
  } catch (_) {
    return EcoBook.empty();
  }
});

/// Provides the deterministic 3-timeline tactical & positional motif detector.
final motifDetectorProvider = Provider<MotifDetector>((ref) {
  return const MotifDetector();
});

/// Loads and caches the plain-English coach template realizer.
final templateRealizerProvider = FutureProvider<TemplateRealizer>((ref) async {
  return TemplateRealizer.fromAsset();
});

/// Currently selected Chess.com username (normalized to lowercase).
final activeUsernameProvider = StateProvider<String>((ref) => '');

/// Restores the last active username from SQLite `AppSettings` on startup so
/// locally synced games load immediately when offline.
final sessionBootstrapProvider = FutureProvider<String?>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final saved = await db.getLastUsername();
  if (saved != null &&
      saved.isNotEmpty &&
      ref.read(activeUsernameProvider).isEmpty) {
    ref.read(activeUsernameProvider.notifier).state = saved;
  }
  return saved;
});

/// Immutable UI state for Chess.com game synchronization & archive pagination.
class SyncState {
  const SyncState({
    this.isLoading = false,
    this.isLoadingOlder = false,
    this.errorMessage,
    this.statusMessage,
    this.lastSyncedUsername = '',
    this.nextArchiveOffset = 0,
    this.totalArchiveCount = 0,
    this.hasMoreArchives = false,
  });

  final bool isLoading;
  final bool isLoadingOlder;
  final String? errorMessage;
  final String? statusMessage;
  final String lastSyncedUsername;
  final int nextArchiveOffset;
  final int totalArchiveCount;
  final bool hasMoreArchives;

  SyncState copyWith({
    bool? isLoading,
    bool? isLoadingOlder,
    String? errorMessage,
    bool clearError = false,
    String? statusMessage,
    bool clearStatus = false,
    String? lastSyncedUsername,
    int? nextArchiveOffset,
    int? totalArchiveCount,
    bool? hasMoreArchives,
  }) {
    return SyncState(
      isLoading: isLoading ?? this.isLoading,
      isLoadingOlder: isLoadingOlder ?? this.isLoadingOlder,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      lastSyncedUsername: lastSyncedUsername ?? this.lastSyncedUsername,
      nextArchiveOffset: nextArchiveOffset ?? this.nextArchiveOffset,
      totalArchiveCount: totalArchiveCount ?? this.totalArchiveCount,
      hasMoreArchives: hasMoreArchives ?? this.hasMoreArchives,
    );
  }
}

/// Manages syncing games from Chess.com into the local Drift database.
class SyncController extends StateNotifier<SyncState> {
  SyncController(this._ref) : super(const SyncState());

  final Ref _ref;
  int _syncGeneration = 0;

  /// Syncs the most recent 2 monthly archives for [rawUsername].
  Future<void> syncLatest(String rawUsername, {int monthsToFetch = 2}) async {
    final username = rawUsername.trim().toLowerCase();
    if (username.isEmpty) {
      if (!mounted) return;
      state = state.copyWith(
        errorMessage: 'Please enter a Chess.com username.',
        clearStatus: true,
      );
      return;
    }

    final generation = ++_syncGeneration;
    final isSwitchingUser = state.lastSyncedUsername != username;
    final previousOffset = isSwitchingUser ? 0 : state.nextArchiveOffset;

    _ref.read(activeUsernameProvider.notifier).state = username;
    if (!mounted) return;
    state = state.copyWith(
      isLoading: true,
      isLoadingOlder: false,
      clearError: true,
      clearStatus: true,
      lastSyncedUsername: username,
      nextArchiveOffset: isSwitchingUser ? 0 : state.nextArchiveOffset,
      totalArchiveCount: isSwitchingUser ? 0 : state.totalArchiveCount,
      hasMoreArchives: isSwitchingUser ? false : state.hasMoreArchives,
    );

    try {
      final db = _ref.read(appDatabaseProvider);
      final api = _ref.read(chessComApiClientProvider);
      final summary = await api.syncUserGames(
        db,
        username,
        archiveOffset: 0,
        monthsToFetch: monthsToFetch,
      );

      await db.setLastUsername(username);

      if (!mounted || generation != _syncGeneration) return;

      final nextOffset = !isSwitchingUser &&
              previousOffset > summary.nextArchiveOffset
          ? previousOffset
          : summary.nextArchiveOffset;

      state = state.copyWith(
        isLoading: false,
        lastSyncedUsername: username,
        nextArchiveOffset: nextOffset,
        totalArchiveCount: summary.totalArchiveCount,
        hasMoreArchives: nextOffset < summary.totalArchiveCount,
        statusMessage: _formatSyncMessage(summary),
      );
    } on ChessComApiException catch (e) {
      if (!mounted || generation != _syncGeneration) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.message,
      );
    } catch (e) {
      if (!mounted || generation != _syncGeneration) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unexpected sync error: $e',
      );
    }
  }

  /// Loads the next batch of older monthly archives for the active user.
  Future<void> loadOlder({int monthsToFetch = 2}) async {
    final username = state.lastSyncedUsername.isNotEmpty
        ? state.lastSyncedUsername
        : _ref.read(activeUsernameProvider);

    if (username.isEmpty ||
        state.isLoading ||
        state.isLoadingOlder ||
        !state.hasMoreArchives) {
      return;
    }

    final generation = _syncGeneration;
    final offset = state.nextArchiveOffset;

    if (!mounted) return;
    state = state.copyWith(
      isLoadingOlder: true,
      clearError: true,
    );

    try {
      final db = _ref.read(appDatabaseProvider);
      final api = _ref.read(chessComApiClientProvider);
      final summary = await api.syncUserGames(
        db,
        username,
        archiveOffset: offset,
        monthsToFetch: monthsToFetch,
      );

      if (!mounted || generation != _syncGeneration) return;

      state = state.copyWith(
        isLoadingOlder: false,
        nextArchiveOffset: summary.nextArchiveOffset,
        totalArchiveCount: summary.totalArchiveCount,
        hasMoreArchives: summary.hasMoreArchives,
        statusMessage: _formatSyncMessage(summary, isOlder: true),
      );
    } on ChessComApiException catch (e) {
      if (!mounted || generation != _syncGeneration) return;
      state = state.copyWith(
        isLoadingOlder: false,
        errorMessage: e.message,
      );
    } catch (e) {
      if (!mounted || generation != _syncGeneration) return;
      state = state.copyWith(
        isLoadingOlder: false,
        errorMessage: 'Unexpected error loading older games: $e',
      );
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  String _formatSyncMessage(SyncSummary summary, {bool isOlder = false}) {
    if (summary.totalArchiveCount == 0) {
      return 'No game archives found for this player.';
    }
    final action = isOlder ? 'Loaded older archive' : 'Synced';
    final gameWord = summary.newlyInsertedCount == 1 ? 'new game' : 'new games';
    return '$action: ${summary.newlyInsertedCount} $gameWord '
        '(${summary.nextArchiveOffset}/${summary.totalArchiveCount} months)';
  }
}

final syncControllerProvider =
    StateNotifierProvider<SyncController, SyncState>((ref) {
  return SyncController(ref);
});

/// Reactive stream of locally stored games for the active username.
final syncedGamesProvider = StreamProvider<List<Game>>((ref) {
  final username = ref.watch(activeUsernameProvider);
  if (username.isEmpty) {
    return Stream.value(const <Game>[]);
  }
  final db = ref.watch(appDatabaseProvider);
  return db.watchGamesForUser(username);
});

/// Loads all analyzed moves for a given [gameId], ordered by `ply` ascending.
final gameMovesProvider =
    FutureProvider.autoDispose.family<List<Move>, int>((ref, gameId) async {
  final db = ref.watch(appDatabaseProvider);
  return db.getMovesForGame(gameId);
});

/// Reactive stream of aggregated Insights analytics and personal mistake
/// puzzles for the active username.
final insightsSummaryProvider = StreamProvider<InsightsSummary>((ref) {
  final username = ref.watch(activeUsernameProvider);
  if (username.isEmpty) {
    return Stream.value(InsightsSummary.empty);
  }
  final db = ref.watch(appDatabaseProvider);
  return db.watchInsightsSummary(username);
});

/// Manages foreground game analysis execution, progress reporting, and
/// immediate cancellation.
class AnalysisController extends StateNotifier<AnalysisProgress?> {
  AnalysisController(this._ref) : super(null);

  final Ref _ref;
  GameAnalyzer? _activeAnalyzer;
  bool _isStarting = false;
  bool _cancelRequested = false;

  /// Starts analyzing [game] in the foreground, updating state with live
  /// [AnalysisProgress] events.
  Future<void> analyzeGame(Game game) async {
    if (_isStarting || _activeAnalyzer != null) return;

    // Set synchronous lock BEFORE any await to prevent double-start races.
    _isStarting = true;
    _cancelRequested = false;

    if (mounted) {
      state = AnalysisProgress(
        gameId: game.id,
        currentPly: 0,
        totalPlies: 1,
      );
    }

    GameAnalyzer? analyzer;
    try {
      final db = _ref.read(appDatabaseProvider);
      final engine = _ref.read(chessEngineProvider);
      final ecoBook = await _ref.read(ecoBookProvider.future);

      if (!mounted || _cancelRequested) {
        return;
      }

      analyzer = GameAnalyzer(
        database: db,
        engine: engine,
        ecoBook: ecoBook,
        motifDetector: _ref.read(motifDetectorProvider),
        pgnParseRunner: _ref.read(pgnParseRunnerProvider),
      );
      _activeAnalyzer = analyzer;

      await analyzer.analyzeGame(
        game,
        onProgress: (progress) {
          if (mounted) {
            state = progress;
          }
        },
      );

      if (mounted) {
        _ref.invalidate(gameMovesProvider(game.id));
      }
    } catch (_) {
      // Status is already persisted as 'failed' in AppDatabase by GameAnalyzer.
    } finally {
      if (analyzer != null) {
        await analyzer.dispose();
        if (identical(_activeAnalyzer, analyzer)) {
          _activeAnalyzer = null;
        }
      }
      _isStarting = false;
      _cancelRequested = false;
      if (mounted) {
        state = null;
      }
    }
  }

  /// Immediately cancels the active game analysis if one is running.
  void cancelAnalysis() {
    _cancelRequested = true;
    _activeAnalyzer?.cancel();
    if (mounted) {
      state = null;
    }
  }

  @override
  void dispose() {
    _cancelRequested = true;
    _activeAnalyzer?.cancel();
    super.dispose();
  }
}

final analysisControllerProvider =
    StateNotifierProvider<AnalysisController, AnalysisProgress?>((ref) {
  return AnalysisController(ref);
});
