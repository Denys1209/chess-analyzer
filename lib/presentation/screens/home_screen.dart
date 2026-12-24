import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/engine/game_analyzer.dart';
import '../providers/app_providers.dart';
import 'review_screen.dart';

/// Home screen for syncing and browsing Chess.com games offline.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final TextEditingController _usernameController;

  @override
  void initState() {
    super.initState();
    _usernameController = TextEditingController(
      text: ref.read(activeUsernameProvider),
    );
  }

  @override
  void dispose() {
    _usernameController.dispose();
    super.dispose();
  }

  Future<void> _onSyncPressed() async {
    FocusScope.of(context).unfocus();
    await ref
        .read(syncControllerProvider.notifier)
        .syncLatest(_usernameController.text);
  }

  Future<void> _onRefresh() async {
    final active = ref.read(activeUsernameProvider);
    final query = active.isNotEmpty ? active : _usernameController.text;
    if (query.trim().isEmpty) return;
    await ref.read(syncControllerProvider.notifier).syncLatest(query);
  }

  Future<void> _confirmDeleteGame(Game game) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('Delete Game?'),
        content: Text(
          'Remove ${game.whitePlayer} vs ${game.blackPlayer} and its local analysis from this device?',
          style: const TextStyle(color: Color(0xFFCBD5E1)),
        ),
        actions: [
          TextButton(
            key: const Key('cancel_delete_button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_delete_button'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF43F5E),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(appDatabaseProvider).deleteGame(game.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Trigger offline session restoration from AppSettings.
    ref.watch(sessionBootstrapProvider);
    ref.listen<String>(activeUsernameProvider, (previous, next) {
      if (next.isNotEmpty && _usernameController.text.trim().isEmpty) {
        _usernameController.text = next;
      }
    });

    final syncState = ref.watch(syncControllerProvider);
    final activeUsername = ref.watch(activeUsernameProvider);
    final gamesAsync = ref.watch(syncedGamesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withOpacity(0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFF10B981).withOpacity(0.4),
                ),
              ),
              child: const Icon(
                Icons.grid_view_rounded,
                size: 18,
                color: Color(0xFF34D399),
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'Chess Analyzer',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ],
        ),
        actions: [
          gamesAsync.maybeWhen(
            data: (games) => games.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        child: Text(
                          '${games.length} ${games.length == 1 ? 'game' : 'games'}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            children: [
              _UsernameSyncBar(
                controller: _usernameController,
                isLoading: syncState.isLoading,
                onSync: _onSyncPressed,
              ),
              if (syncState.errorMessage != null)
                _FeedbackBanner(
                  message: syncState.errorMessage!,
                  isError: true,
                  onDismiss: () =>
                      ref.read(syncControllerProvider.notifier).clearError(),
                ),
              if (syncState.statusMessage != null &&
                  syncState.errorMessage == null)
                _FeedbackBanner(
                  message: syncState.statusMessage!,
                  isError: false,
                ),
              const _AnalysisProgressSection(),
              Expanded(
                child: gamesAsync.when(
                  loading: () => const Center(
                    child: CircularProgressIndicator(),
                  ),
                  error: (error, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Failed to load local games: $error',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFFFDA4AF)),
                      ),
                    ),
                  ),
                  data: (games) {
                    if (games.isEmpty) {
                      return RefreshIndicator(
                        onRefresh: _onRefresh,
                        color: const Color(0xFF10B981),
                        backgroundColor: const Color(0xFF1E293B),
                        child: ListView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(24),
                          children: [
                            const SizedBox(height: 32),
                            _EmptyGamesState(
                              activeUsername: activeUsername,
                              isLoading: syncState.isLoading,
                            ),
                          ],
                        ),
                      );
                    }

                    return RefreshIndicator(
                      onRefresh: _onRefresh,
                      color: const Color(0xFF10B981),
                      backgroundColor: const Color(0xFF1E293B),
                      child: ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount:
                            games.length + (syncState.hasMoreArchives ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == games.length) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 8, bottom: 12),
                              child: Center(
                                child: OutlinedButton.icon(
                                  key: const Key('load_older_button'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                  ),
                                  onPressed: syncState.isLoadingOlder
                                      ? null
                                      : () => ref
                                          .read(syncControllerProvider.notifier)
                                          .loadOlder(),
                                  icon: syncState.isLoadingOlder
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.history_rounded),
                                  label: Text(
                                    syncState.isLoadingOlder
                                        ? 'Loading older archives...'
                                        : 'Load Older',
                                  ),
                                ),
                              ),
                            );
                          }

                          final game = games[index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _GameCardItem(
                              game: game,
                              onDelete: () => _confirmDeleteGame(game),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UsernameSyncBar extends StatelessWidget {
  const _UsernameSyncBar({
    required this.controller,
    required this.isLoading,
    required this.onSync,
  });

  final TextEditingController controller;
  final bool isLoading;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('username_input'),
              controller: controller,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) {
                if (!isLoading) onSync();
              },
              decoration: const InputDecoration(
                hintText: 'Chess.com username (e.g. hikaru)',
                prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              key: const Key('sync_button'),
              onPressed: isLoading ? null : onSync,
              icon: isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.sync_rounded, size: 18),
              label: Text(isLoading ? 'Syncing' : 'Sync'),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({
    required this.message,
    required this.isError,
    this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final bgColor = isError
        ? const Color(0xFF4C0519)
        : const Color(0xFF064E3B).withOpacity(0.55);
    final borderColor =
        isError ? const Color(0xFFF43F5E) : const Color(0xFF10B981);
    final textColor =
        isError ? const Color(0xFFFECDD3) : const Color(0xFFA7F3D0);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor.withOpacity(0.5)),
      ),
      child: Row(
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 18,
            color: borderColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: textColor),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              key: const Key('dismiss_feedback_button'),
              onPressed: onDismiss,
              tooltip: 'Dismiss',
              icon: const Icon(Icons.close_rounded, size: 18),
              color: textColor,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
        ],
      ),
    );
  }
}

class _EmptyGamesState extends StatelessWidget {
  const _EmptyGamesState({
    required this.activeUsername,
    required this.isLoading,
  });

  final String activeUsername;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final hasUser = activeUsername.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withOpacity(0.14),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.cloud_download_outlined,
              size: 28,
              color: Color(0xFF34D399),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isLoading
                ? 'Syncing games for $activeUsername...'
                : hasUser
                    ? 'No synced games for "$activeUsername"'
                    : 'Offline-First Chess Review',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF8FAFC),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasUser
                ? 'Tap Sync or pull down to fetch standard chess games from Chess.com.'
                : 'Enter your Chess.com username above and tap Sync to store your recent games locally for offline Stockfish review.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              height: 1.45,
              color: Color(0xFF94A3B8),
            ),
          ),
        ],
      ),
    );
  }
}

/// Isolates analysis progress rebuilds so ply ticks only rebuild this banner.
class _AnalysisProgressSection extends ConsumerWidget {
  const _AnalysisProgressSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final analysisProgress = ref.watch(analysisControllerProvider);
    if (analysisProgress == null) {
      return const SizedBox.shrink();
    }
    return _AnalysisProgressBanner(
      progress: analysisProgress,
      onCancel: () =>
          ref.read(analysisControllerProvider.notifier).cancelAnalysis(),
    );
  }
}

/// Connects a single [GameCard] to `analysisControllerProvider` via `.select`
/// so ply ticks do not rebuild cards whose busy/active booleans did not change.
class _GameCardItem extends ConsumerWidget {
  const _GameCardItem({
    required this.game,
    required this.onDelete,
  });

  final Game game;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAnalysisBusy = ref.watch(
      analysisControllerProvider.select((p) => p != null),
    );
    final isAnalyzingThisGame = ref.watch(
      analysisControllerProvider.select((p) => p?.gameId == game.id),
    );

    return GameCard(
      game: game,
      isAnalysisBusy: isAnalysisBusy,
      isAnalyzingThisGame: isAnalyzingThisGame,
      onAnalyze: () =>
          ref.read(analysisControllerProvider.notifier).analyzeGame(game),
      onReview: game.analysisStatus == 'done'
          ? () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ReviewScreen(game: game),
                ),
              );
            }
          : null,
      onDelete: isAnalyzingThisGame ? null : onDelete,
    );
  }
}

/// Foreground progress banner displayed while a game is being analyzed.
class _AnalysisProgressBanner extends StatelessWidget {
  const _AnalysisProgressBanner({
    required this.progress,
    required this.onCancel,
  });

  final AnalysisProgress progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final pct = (progress.fraction * 100).round();
    return Container(
      key: const Key('analysis_progress_banner'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0C4A6E).withOpacity(0.42),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFF38BDF8).withOpacity(0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF38BDF8),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Analyzing ply ${progress.currentPly} / ${progress.totalPlies} ($pct%)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFE0F2FE),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                key: const Key('cancel_analysis_button'),
                onPressed: onCancel,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFFDA4AF),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress.totalPlies > 0 ? progress.fraction : null,
              minHeight: 5,
              backgroundColor: const Color(0xFF1E293B),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFF38BDF8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Card displaying a single synced Chess.com game.
class GameCard extends StatelessWidget {
  const GameCard({
    super.key,
    required this.game,
    this.onAnalyze,
    this.onReview,
    this.onDelete,
    this.isAnalysisBusy = false,
    this.isAnalyzingThisGame = false,
  });

  final Game game;
  final VoidCallback? onAnalyze;
  final VoidCallback? onReview;
  final VoidCallback? onDelete;
  final bool isAnalysisBusy;
  final bool isAnalyzingThisGame;

  /// Returns `'WIN'`, `'LOSS'`, or `'DRAW'` from the synced user's perspective.
  static String userOutcomeLabel(Game game) {
    if (game.result == '1/2-1/2') return 'DRAW';
    final whiteWon = game.result == '1-0';
    final userIsWhite = game.userColor == 'white';
    if ((whiteWon && userIsWhite) || (!whiteWon && !userIsWhite)) {
      return 'WIN';
    }
    return 'LOSS';
  }

  static String formatPlayedDate(int unixSeconds) {
    if (unixSeconds <= 0) return 'Unknown date';
    final dt = DateTime.fromMillisecondsSinceEpoch(
      unixSeconds * 1000,
      isUtc: true,
    ).toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final outcome = userOutcomeLabel(game);
    final outcomeColor = switch (outcome) {
      'WIN' => const Color(0xFF10B981),
      'LOSS' => const Color(0xFFF43F5E),
      _ => const Color(0xFFF59E0B),
    };

    final timeClassIcon = switch (game.timeClass) {
      'bullet' => Icons.bolt_rounded,
      'blitz' => Icons.local_fire_department_rounded,
      'rapid' => Icons.timer_outlined,
      'daily' => Icons.calendar_today_rounded,
      _ => Icons.schedule_rounded,
    };

    final VoidCallback? cardOnTap = switch (game.analysisStatus) {
      'done' => onReview,
      'pending' || 'failed' => isAnalysisBusy ? null : onAnalyze,
      _ => null,
    };

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('game_card_${game.id}'),
        onTap: cardOnTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _ResultBadge(label: outcome, color: outcomeColor),
                const SizedBox(width: 8),
                _MetaChip(
                  icon: timeClassIcon,
                  label: _capitalize(game.timeClass),
                ),
                const Spacer(),
                _AnalysisStatusBadge(status: game.analysisStatus),
              ],
            ),
            const SizedBox(height: 12),
            _PlayerRow(
              isWhite: true,
              name: game.whitePlayer,
              rating: game.whiteRating,
              isCurrentUser: game.userColor == 'white',
              isWinner: game.result == '1-0',
              accuracy: game.whiteAccuracy,
            ),
            const SizedBox(height: 6),
            _PlayerRow(
              isWhite: false,
              name: game.blackPlayer,
              rating: game.blackRating,
              isCurrentUser: game.userColor == 'black',
              isWinner: game.result == '0-1',
              accuracy: game.blackAccuracy,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (game.openingName != null &&
                    game.openingName!.trim().isNotEmpty)
                  Expanded(
                    child: Text(
                      game.ecoCode != null
                          ? '${game.ecoCode} · ${game.openingName}'
                          : game.openingName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  )
                else
                  const Expanded(
                    child: Text(
                      'Standard Chess',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                Text(
                  formatPlayedDate(game.playedAt),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
            if (game.analysisStatus == 'done') ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (onDelete != null)
                    IconButton(
                      key: Key('delete_game_${game.id}'),
                      onPressed: onDelete,
                      tooltip: 'Delete game',
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      color: const Color(0xFF94A3B8),
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                    ),
                  const Spacer(),
                  if (onReview != null)
                    FilledButton.tonalIcon(
                      key: Key('review_game_${game.id}'),
                      onPressed: onReview,
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            const Color(0xFF10B981).withOpacity(0.16),
                        foregroundColor: const Color(0xFF34D399),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      icon: const Icon(Icons.rate_review_outlined, size: 16),
                      label: const Text(
                        'Review',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ] else if (game.analysisStatus == 'pending' ||
                game.analysisStatus == 'failed') ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (onDelete != null)
                    IconButton(
                      key: Key('delete_game_${game.id}'),
                      onPressed: onDelete,
                      tooltip: 'Delete game',
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      color: const Color(0xFF94A3B8),
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                    ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    key: Key('analyze_game_${game.id}'),
                    onPressed:
                        isAnalysisBusy || onAnalyze == null ? null : onAnalyze,
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          const Color(0xFF10B981).withOpacity(0.16),
                      foregroundColor: const Color(0xFF34D399),
                      disabledBackgroundColor:
                          const Color(0xFF334155).withOpacity(0.45),
                      disabledForegroundColor: const Color(0xFF64748B),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      minimumSize: const Size(48, 48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    icon: const Icon(Icons.analytics_outlined, size: 16),
                    label: Text(
                      game.analysisStatus == 'failed'
                          ? 'Retry Analyze'
                          : 'Analyze',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ] else if (isAnalyzingThisGame) ...[
              const SizedBox(height: 10),
              const Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF38BDF8),
                    ),
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Running engine...',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF38BDF8),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }

  String _capitalize(String value) {
    if (value.isEmpty) return value;
    return value[0].toUpperCase() + value.substring(1);
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.isWhite,
    required this.name,
    required this.rating,
    required this.isCurrentUser,
    required this.isWinner,
    this.accuracy,
  });

  final bool isWhite;
  final String name;
  final int rating;
  final bool isCurrentUser;
  final bool isWinner;
  final double? accuracy;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: isWhite ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: const Color(0xFF64748B),
              width: 1.2,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isCurrentUser ? FontWeight.w700 : FontWeight.w500,
              color: isCurrentUser
                  ? const Color(0xFFF8FAFC)
                  : const Color(0xFFCBD5E1),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '($rating)',
          style: const TextStyle(
            fontSize: 13,
            color: Color(0xFF94A3B8),
          ),
        ),
        if (isWinner) ...[
          const SizedBox(width: 6),
          const Icon(
            Icons.emoji_events_rounded,
            size: 14,
            color: Color(0xFFFBBF24),
          ),
        ],
        const Spacer(),
        if (accuracy != null)
          Text(
            '${accuracy!.toStringAsFixed(1)}%',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF34D399),
            ),
          ),
      ],
    );
  }
}

class _ResultBadge extends StatelessWidget {
  const _ResultBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: color,
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: const Color(0xFF94A3B8)),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFFCBD5E1),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnalysisStatusBadge extends StatelessWidget {
  const _AnalysisStatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'done' => ('Analyzed', const Color(0xFF10B981)),
      'running' => ('Analyzing', const Color(0xFF38BDF8)),
      'failed' => ('Failed', const Color(0xFFF43F5E)),
      _ => ('Pending', const Color(0xFF94A3B8)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
