import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../data/remote/chesscom_api_client.dart';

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

/// Currently selected Chess.com username (normalized to lowercase).
final activeUsernameProvider = StateProvider<String>((ref) => '');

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

  /// Syncs the most recent 2 monthly archives for [rawUsername].
  Future<void> syncLatest(String rawUsername, {int monthsToFetch = 2}) async {
    final username = rawUsername.trim().toLowerCase();
    if (username.isEmpty) {
      state = state.copyWith(
        errorMessage: 'Please enter a Chess.com username.',
        clearStatus: true,
      );
      return;
    }

    _ref.read(activeUsernameProvider.notifier).state = username;
    state = state.copyWith(
      isLoading: true,
      isLoadingOlder: false,
      clearError: true,
      clearStatus: true,
      lastSyncedUsername: username,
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

      final isSameUser = state.lastSyncedUsername == username;
      final nextOffset = isSameUser &&
              state.nextArchiveOffset > summary.nextArchiveOffset
          ? state.nextArchiveOffset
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
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.message,
      );
    } catch (e) {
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
        archiveOffset: state.nextArchiveOffset,
        monthsToFetch: monthsToFetch,
      );

      state = state.copyWith(
        isLoadingOlder: false,
        nextArchiveOffset: summary.nextArchiveOffset,
        totalArchiveCount: summary.totalArchiveCount,
        hasMoreArchives: summary.hasMoreArchives,
        statusMessage: _formatSyncMessage(summary, isOlder: true),
      );
    } on ChessComApiException catch (e) {
      state = state.copyWith(
        isLoadingOlder: false,
        errorMessage: e.message,
      );
    } catch (e) {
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
