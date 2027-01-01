import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../data/remote/chesscom_api_client.dart';
import '../../domain/coach/eco_book.dart';
import '../../domain/coach/motif_detector.dart';
import '../../domain/coach/template_realizer.dart';
import '../../domain/engine/background_analysis_service.dart';
import '../../domain/engine/game_analyzer.dart';
import '../../domain/engine/stockfish_backend.dart';
import '../../domain/engine/stockfish_isolate.dart';
import '../../domain/models/analysis_speed.dart';
import '../../domain/models/insights_models.dart';
import '../../domain/models/puzzle_filter.dart';

export '../../domain/models/analysis_speed.dart';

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

/// Active bottom-navigation tab index (`0` = Games, `1` = Learning, `2` = Insights).
final activeNavTabProvider = StateProvider<int>((ref) => 0);

/// Optional tactical motif filter pre-selected when jumping from Insights to Learning.
final learningMotifFilterProvider = StateProvider<String?>((ref) => null);

/// Optional ECO opening filter pre-selected when jumping from Insights to Learning.
final learningEcoFilterProvider = StateProvider<String?>((ref) => null);

/// Active custom filter criteria for the Learning tab's puzzle trainer.
final puzzleFilterProvider = StateProvider<PuzzleFilterCriteria>(
  (ref) => const PuzzleFilterCriteria(),
);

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

      if (!mounted || generation != _syncGeneration) return;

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

/// Immutable UI state for foreground game analysis execution, cancellation,
/// batch queue progress, and error reporting.
class AnalysisState {
  const AnalysisState({
    this.progress,
    this.isCancelling = false,
    this.errorMessage,
    this.queueIndex,
    this.queueTotal,
    this.speed,
  });

  final AnalysisProgress? progress;
  final bool isCancelling;
  final String? errorMessage;

  /// 1-based index of the game currently being analyzed in a batch queue
  /// (`null` for single-game analysis).
  final int? queueIndex;

  /// Total number of games in the active batch queue (`null` for single-game
  /// analysis).
  final int? queueTotal;

  /// Active analysis speed preset while an analysis or batch queue is running.
  final AnalysisSpeed? speed;

  /// Whether an analysis is currently running or tearing down after cancel.
  bool get isBusy => progress != null || isCancelling;

  /// Whether a multi-game batch review queue is currently running.
  bool get isBatchRunning => queueTotal != null && queueTotal! > 1;

  AnalysisState copyWith({
    AnalysisProgress? progress,
    bool clearProgress = false,
    bool? isCancelling,
    String? errorMessage,
    bool clearError = false,
    int? queueIndex,
    int? queueTotal,
    bool clearQueue = false,
    AnalysisSpeed? speed,
    bool clearSpeed = false,
  }) {
    return AnalysisState(
      progress: clearProgress ? null : (progress ?? this.progress),
      isCancelling: isCancelling ?? this.isCancelling,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      queueIndex: clearQueue ? null : (queueIndex ?? this.queueIndex),
      queueTotal: clearQueue ? null : (queueTotal ?? this.queueTotal),
      speed: clearSpeed ? null : (speed ?? this.speed),
    );
  }
}

/// Provides the platform background keep-alive service (Android Foreground
/// Service) so Stockfish analysis continues when switching to another app.
final backgroundAnalysisServiceProvider =
    Provider<BackgroundAnalysisService>((ref) {
  return MethodChannelBackgroundAnalysisService();
});

/// Manages foreground/background game analysis execution, sequential batch
/// review queues, progress reporting, and immediate cancellation.
class AnalysisController extends StateNotifier<AnalysisState> {
  AnalysisController(this._ref)
      : _bgService = _ref.read(backgroundAnalysisServiceProvider),
        super(const AnalysisState()) {
    _bgService.setCancelHandler(cancelAnalysis);
  }

  final Ref _ref;
  final BackgroundAnalysisService _bgService;
  GameAnalyzer? _activeAnalyzer;
  bool _isStarting = false;
  bool _cancelRequested = false;
  bool _batchCancelled = false;

  static bool _shouldPushNotificationUpdate(AnalysisProgress progress) {
    return progress.currentPly <= 1 ||
        progress.currentPly == progress.totalPlies ||
        progress.currentPly % 4 == 0;
  }

  /// Starts analyzing [game] in the foreground, updating state with live
  /// [AnalysisProgress] events.
  Future<void> analyzeGame(
    Game game, {
    AnalysisSpeed speed = AnalysisSpeed.balanced,
  }) async {
    if (_isStarting || _activeAnalyzer != null || state.isBusy) return;

    // Set synchronous lock BEFORE any await to prevent double-start races.
    _isStarting = true;
    _cancelRequested = false;
    _batchCancelled = false;

    if (mounted) {
      state = AnalysisState(
        progress: AnalysisProgress(
          gameId: game.id,
          currentPly: 0,
          totalPlies: 1,
        ),
        isCancelling: false,
        errorMessage: null,
        speed: speed,
      );
    }

    final bgService = _ref.read(backgroundAnalysisServiceProvider);
    final gameTitle = '${game.whitePlayer} vs ${game.blackPlayer}';
    GameAnalyzer? analyzer;
    try {
      await bgService.start(
        title: 'Analyzing $gameTitle',
        body: 'Preparing Stockfish (${speed.label})...',
      );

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
        depth: speed.depth,
        movetimeMs: speed.movetimeMs,
        onProgress: (progress) {
          if (mounted && !_cancelRequested) {
            state = state.copyWith(progress: progress);
            if (_shouldPushNotificationUpdate(progress)) {
              unawaited(
                bgService.updateProgress(
                  title: 'Analyzing $gameTitle',
                  body:
                      'Ply ${progress.currentPly} / ${progress.totalPlies} (${speed.label})',
                  current: progress.currentPly,
                  max: progress.totalPlies,
                ),
              );
            }
          }
        },
      );

      if (mounted && !_cancelRequested) {
        _ref.invalidate(gameMovesProvider(game.id));
      }
    } catch (e) {
      // Status is already persisted as 'failed' in AppDatabase by GameAnalyzer.
      if (mounted && !_cancelRequested) {
        state = state.copyWith(
          errorMessage: 'Analysis failed: $e',
        );
      }
    } finally {
      if (analyzer != null) {
        await analyzer.dispose();
        if (identical(_activeAnalyzer, analyzer)) {
          _activeAnalyzer = null;
        }
      }
      await bgService.stop();
      _isStarting = false;
      _cancelRequested = false;
      _batchCancelled = false;
      if (mounted) {
        state = state.copyWith(
          clearProgress: true,
          clearQueue: true,
          clearSpeed: true,
          isCancelling: false,
        );
      }
    }
  }

  /// Queries up to [count] most recent unreviewed games for [username] and
  /// analyzes them sequentially in the foreground.
  Future<void> analyzeLatestUnreviewed({
    required String username,
    required int count,
    AnalysisSpeed speed = AnalysisSpeed.balanced,
  }) async {
    if (_isStarting || _activeAnalyzer != null || state.isBusy) return;

    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty || count <= 0) return;

    // Set synchronous lock BEFORE any await to prevent double-start races.
    _isStarting = true;
    _cancelRequested = false;
    _batchCancelled = false;

    try {
      final db = _ref.read(appDatabaseProvider);
      final unreviewed = await db.getLatestUnreviewedGames(
        normalized,
        limit: count,
      );
      if (!mounted || _cancelRequested || _batchCancelled || unreviewed.isEmpty) {
        return;
      }
      await _runBatchLocked(unreviewed, speed: speed);
    } catch (e) {
      if (mounted && !_cancelRequested && !_batchCancelled) {
        state = state.copyWith(
          errorMessage: 'Batch review failed: $e',
        );
      }
    } finally {
      _isStarting = false;
      _cancelRequested = false;
      _batchCancelled = false;
      if (mounted) {
        state = state.copyWith(
          clearProgress: true,
          clearQueue: true,
          clearSpeed: true,
          isCancelling: false,
        );
      }
    }
  }

  /// Analyzes [games] sequentially in the foreground, defensively skipping any
  /// game whose `analysisStatus == 'done'`.
  Future<void> analyzeBatch(
    List<Game> games, {
    AnalysisSpeed speed = AnalysisSpeed.balanced,
  }) async {
    if (_isStarting || _activeAnalyzer != null || state.isBusy) return;

    final queue =
        games.where((g) => g.analysisStatus != 'done').toList(growable: false);
    if (queue.isEmpty) return;

    // Set synchronous lock BEFORE any await to prevent double-start races.
    _isStarting = true;
    _cancelRequested = false;
    _batchCancelled = false;

    try {
      await _runBatchLocked(queue, speed: speed);
    } finally {
      _isStarting = false;
      _cancelRequested = false;
      _batchCancelled = false;
      if (mounted) {
        state = state.copyWith(
          clearProgress: true,
          clearQueue: true,
          clearSpeed: true,
          isCancelling: false,
        );
      }
    }
  }

  Future<void> _runBatchLocked(
    List<Game> rawGames, {
    AnalysisSpeed speed = AnalysisSpeed.balanced,
  }) async {
    final queue = rawGames
        .where((g) => g.analysisStatus != 'done')
        .toList(growable: false);
    if (queue.isEmpty) return;

    if (mounted) {
      state = AnalysisState(
        progress: AnalysisProgress(
          gameId: queue.first.id,
          currentPly: 0,
          totalPlies: 1,
        ),
        isCancelling: false,
        errorMessage: null,
        queueIndex: 1,
        queueTotal: queue.length,
        speed: speed,
      );
    }

    final bgService = _ref.read(backgroundAnalysisServiceProvider);
    try {
      await bgService.start(
        title: 'Batch Review · Game 1 of ${queue.length}',
        body: 'Starting (${speed.label})...',
      );

      final db = _ref.read(appDatabaseProvider);
      final engine = _ref.read(chessEngineProvider);
      final ecoBook = await _ref.read(ecoBookProvider.future);

      if (!mounted || _cancelRequested || _batchCancelled) {
        return;
      }

      var failedCount = 0;
      String? lastError;

      for (var i = 0; i < queue.length; i++) {
        if (!mounted || _cancelRequested || _batchCancelled) {
          break;
        }

        final game = queue[i];
        final queueIndex = i + 1;
        final batchTitle = 'Batch Review · Game $queueIndex of ${queue.length}';

        if (mounted) {
          state = state.copyWith(
            progress: AnalysisProgress(
              gameId: game.id,
              currentPly: 0,
              totalPlies: 1,
            ),
            queueIndex: queueIndex,
            queueTotal: queue.length,
            speed: speed,
          );
        }

        unawaited(
          bgService.updateProgress(
            title: batchTitle,
            body:
                '${game.whitePlayer} vs ${game.blackPlayer} (${speed.label})',
            current: 0,
            max: 0,
          ),
        );

        GameAnalyzer? analyzer;
        try {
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
            depth: speed.depth,
            movetimeMs: speed.movetimeMs,
            onProgress: (progress) {
              if (mounted && !_cancelRequested && !_batchCancelled) {
                state = state.copyWith(
                  progress: progress,
                  queueIndex: queueIndex,
                  queueTotal: queue.length,
                  speed: speed,
                );
                if (_shouldPushNotificationUpdate(progress)) {
                  unawaited(
                    bgService.updateProgress(
                      title: batchTitle,
                      body:
                          '${game.whitePlayer} vs ${game.blackPlayer} · Ply ${progress.currentPly}/${progress.totalPlies} (${speed.label})',
                      current: progress.currentPly,
                      max: progress.totalPlies,
                    ),
                  );
                }
              }
            },
          );

          if (mounted && !_cancelRequested && !_batchCancelled) {
            _ref.invalidate(gameMovesProvider(game.id));
          }
        } catch (e) {
          if (!_cancelRequested && !_batchCancelled) {
            failedCount++;
            lastError = '$e';
          }
        } finally {
          if (analyzer != null) {
            await analyzer.dispose();
            if (identical(_activeAnalyzer, analyzer)) {
              _activeAnalyzer = null;
            }
          }
        }
      }

      if (mounted &&
          !_cancelRequested &&
          !_batchCancelled &&
          failedCount > 0) {
        final summary = failedCount == 1
            ? '1 game failed during batch review: $lastError'
            : '$failedCount of ${queue.length} games failed during batch review. Last error: $lastError';
        state = state.copyWith(errorMessage: summary);
      }
    } finally {
      await bgService.stop();
    }
  }

  /// Immediately cancels the active game or batch analysis if one is running.
  ///
  /// Keeps [AnalysisState.isBusy] true via [AnalysisState.isCancelling] until
  /// teardown finishes in the `finally` block.
  void cancelAnalysis() {
    if (!_isStarting && _activeAnalyzer == null) return;
    _cancelRequested = true;
    _batchCancelled = true;
    _activeAnalyzer?.cancel();
    if (mounted) {
      state = state.copyWith(
        clearProgress: true,
        clearQueue: true,
        clearSpeed: true,
        isCancelling: true,
      );
    }
  }

  /// Clears any surfaced analysis error message.
  void clearError() {
    if (!mounted) return;
    state = state.copyWith(clearError: true);
  }

  @override
  void dispose() {
    _cancelRequested = true;
    _batchCancelled = true;
    _activeAnalyzer?.cancel();
    _bgService.setCancelHandler(null);
    unawaited(_bgService.stop());
    super.dispose();
  }
}

final analysisControllerProvider =
    StateNotifierProvider<AnalysisController, AnalysisState>((ref) {
  return AnalysisController(ref);
});
