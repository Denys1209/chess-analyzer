import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/engine/game_analyzer.dart';
import '../providers/app_providers.dart';
import '../theme/app_palette.dart';
import '../widgets/account_sheet.dart';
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
    final active = ref.read(activeUsernameProvider);
    final query = active.isNotEmpty ? active : _usernameController.text;
    await ref.read(syncControllerProvider.notifier).syncLatest(query);
  }

  Future<void> _onAccountPillPressed() async {
    final active = ref.read(activeUsernameProvider);
    final selected = await showAccountSheet(
      context,
      currentUsername: active,
    );
    if (selected != null && selected.trim().isNotEmpty && mounted) {
      final normalized = selected.trim();
      _usernameController.text = normalized;
      await ref.read(syncControllerProvider.notifier).syncLatest(normalized);
    }
  }

  Future<void> _onRefresh() async {
    final active = ref.read(activeUsernameProvider);
    final query = active.isNotEmpty ? active : _usernameController.text;
    if (query.trim().isEmpty) return;
    await ref.read(syncControllerProvider.notifier).syncLatest(query);
  }

  Future<void> _showBatchReviewSheet(int unreviewedCount) async {
    if (unreviewedCount <= 0) return;
    final palette = AppPalette.of(context);
    final selection =
        await showModalBottomSheet<({int count, AnalysisSpeed speed})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _BatchReviewSheet(unreviewedCount: unreviewedCount),
    );
    if (selection != null && selection.count > 0 && mounted) {
      final active = ref.read(activeUsernameProvider);
      final username = active.isNotEmpty
          ? active
          : _usernameController.text.trim().toLowerCase();
      if (username.isEmpty) return;
      unawaited(
        ref.read(analysisControllerProvider.notifier).analyzeLatestUnreviewed(
              username: username,
              count: selection.count,
              speed: selection.speed,
            ),
      );
    }
  }

  Future<void> _confirmDeleteGame(Game game) async {
    final palette = AppPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: palette.surface,
        title: const Text('Delete Game?'),
        content: Text(
          'Remove ${game.whitePlayer} vs ${game.blackPlayer} and its local analysis from this device?',
          style: TextStyle(color: palette.textSubtle),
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
              backgroundColor: palette.errorRose,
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

    final palette = AppPalette.of(context);
    final syncState = ref.watch(syncControllerProvider);
    final activeUsername = ref.watch(activeUsernameProvider);
    final hasActiveUser = activeUsername.trim().isNotEmpty;
    final gamesAsync = ref.watch(syncedGamesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: palette.emerald.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: palette.emerald.withValues(alpha: 0.4),
                ),
              ),
              child: Icon(
                Icons.grid_view_rounded,
                size: 18,
                color: palette.emeraldLight,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                hasActiveUser ? 'Games' : 'Chess Analyzer',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ],
        ),
        actions: hasActiveUser
            ? [
                Center(
                  child: _AccountPill(
                    username: activeUsername,
                    onTap: _onAccountPillPressed,
                  ),
                ),
                const SizedBox(width: 8),
                Center(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      key: const Key('sync_button'),
                      onPressed: syncState.isLoading ? null : _onSyncPressed,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.emerald,
                        foregroundColor: const Color(0xFF022C22),
                        disabledBackgroundColor:
                            palette.emerald.withValues(alpha: 0.55),
                        disabledForegroundColor: const Color(0xFF022C22),
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: syncState.isLoading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF022C22),
                              ),
                            )
                          : const Icon(Icons.sync_rounded, size: 18),
                      label: Text(
                        syncState.isLoading ? 'Syncing' : 'Sync',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ]
            : null,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            children: [
              if (!hasActiveUser)
                _UsernameSyncBar(
                  controller: _usernameController,
                  isLoading: syncState.isLoading,
                  onSync: _onSyncPressed,
                )
              else
                const SizedBox(height: 8),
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
              gamesAsync.maybeWhen(
                data: (games) {
                  if (games.isEmpty) return const SizedBox.shrink();
                  final unreviewedCount = games
                      .where((g) => g.analysisStatus != 'done')
                      .length;
                  return _BatchReviewBar(
                    totalGames: games.length,
                    unreviewedCount: unreviewedCount,
                    onPressed: () => _showBatchReviewSheet(unreviewedCount),
                  );
                },
                orElse: () => const SizedBox.shrink(),
              ),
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
                        style: TextStyle(color: palette.errorText),
                      ),
                    ),
                  ),
                  data: (games) {
                    if (games.isEmpty) {
                      return RefreshIndicator(
                        onRefresh: _onRefresh,
                        color: palette.emerald,
                        backgroundColor: palette.surface,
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
                      color: palette.emerald,
                      backgroundColor: palette.surface,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final useTwoColumns = constraints.maxWidth >= 760;
                          final rowCount = useTwoColumns
                              ? (games.length / 2).ceil()
                              : games.length;
                          final totalItems =
                              rowCount + (syncState.hasMoreArchives ? 1 : 0);

                          return ListView.builder(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                            itemCount: totalItems,
                            itemBuilder: (context, index) {
                              if (index == rowCount) {
                                return Padding(
                                  padding:
                                      const EdgeInsets.only(top: 8, bottom: 12),
                                  child: Center(
                                    child: OutlinedButton.icon(
                                      key: const Key('load_older_button'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(48, 48),
                                      ),
                                      onPressed: syncState.isLoadingOlder
                                          ? null
                                          : () => ref
                                              .read(
                                                syncControllerProvider.notifier,
                                              )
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

                              if (useTwoColumns) {
                                final leftIdx = index * 2;
                                final rightIdx = leftIdx + 1;
                                final leftGame = games[leftIdx];
                                final rightGame = rightIdx < games.length
                                    ? games[rightIdx]
                                    : null;
                                return Padding(
                                  key: Key('game_grid_row_$index'),
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          child: _GameCardItem(
                                            game: leftGame,
                                            onDelete: () =>
                                                _confirmDeleteGame(leftGame),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: rightGame != null
                                              ? _GameCardItem(
                                                  game: rightGame,
                                                  onDelete: () =>
                                                      _confirmDeleteGame(
                                                    rightGame,
                                                  ),
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }

                              final game = games[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _GameCardItem(
                                  game: game,
                                  onDelete: () => _confirmDeleteGame(game),
                                ),
                              );
                            },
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
                        color: Color(0xFF022C22),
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
    super.key,
    required this.message,
    required this.isError,
    this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final bgColor = isError
        ? palette.errorDarkBg
        : palette.emeraldDarkBg.withValues(alpha: 0.55);
    final borderColor = isError ? palette.errorRose : palette.emerald;
    final textColor = isError ? palette.errorText : palette.emeraldText;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor.withValues(alpha: 0.5)),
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
    final palette = AppPalette.of(context);
    final hasUser = activeUsername.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: palette.emerald.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.cloud_download_outlined,
              size: 28,
              color: palette.emeraldLight,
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
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasUser
                ? 'Tap Sync or pull down to fetch standard chess games from Chess.com.'
                : 'Enter your Chess.com username above and tap Sync to store your recent games locally for offline Stockfish review.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: palette.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Isolates analysis progress and error rebuilds so ply ticks only rebuild this
/// section.
class _AnalysisProgressSection extends ConsumerWidget {
  const _AnalysisProgressSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final analysisState = ref.watch(analysisControllerProvider);
    final progress = analysisState.progress;
    final errorMessage = analysisState.errorMessage;
    if (progress == null && errorMessage == null) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (errorMessage != null)
          _FeedbackBanner(
            key: const Key('analysis_error_banner'),
            message: errorMessage,
            isError: true,
            onDismiss: () =>
                ref.read(analysisControllerProvider.notifier).clearError(),
          ),
        if (progress != null)
          _AnalysisProgressBanner(
            progress: progress,
            queueIndex: analysisState.queueIndex,
            queueTotal: analysisState.queueTotal,
            speed: analysisState.speed,
            onCancel: () =>
                ref.read(analysisControllerProvider.notifier).cancelAnalysis(),
          ),
      ],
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
      analysisControllerProvider.select((s) => s.isBusy),
    );
    final isAnalyzingThisGame = ref.watch(
      analysisControllerProvider.select((s) => s.progress?.gameId == game.id),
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
                  builder: (_) => ReviewScreen(
                    game: game,
                    showOverviewOnOpen: true,
                  ),
                ),
              );
            }
          : null,
      onDelete: isAnalyzingThisGame ? null : onDelete,
    );
  }
}

/// Action bar on HomeScreen for launching a sequential Batch Review queue.
class _BatchReviewBar extends ConsumerWidget {
  const _BatchReviewBar({
    required this.totalGames,
    required this.unreviewedCount,
    required this.onPressed,
  });

  final int totalGames;
  final int unreviewedCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);
    final isAnalysisBusy = ref.watch(
      analysisControllerProvider.select((s) => s.isBusy),
    );
    final isEnabled = !isAnalysisBusy && unreviewedCount > 0;
    final tooltipMessage = isAnalysisBusy
        ? 'Analysis in progress'
        : unreviewedCount == 0
            ? 'All synced games are already reviewed'
            : 'Review latest unreviewed games sequentially';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$totalGames ${totalGames == 1 ? 'game' : 'games'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: palette.textSubtle,
                  ),
                ),
                Text(
                  unreviewedCount > 0
                      ? '$unreviewedCount of $totalGames unreviewed'
                      : 'All $totalGames games reviewed',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Tooltip(
            message: tooltipMessage,
            child: FilledButton.tonalIcon(
              key: const Key('batch_review_button'),
              onPressed: isEnabled ? onPressed : null,
              style: FilledButton.styleFrom(
                backgroundColor: palette.emerald.withValues(alpha: 0.16),
                foregroundColor: palette.emeraldLight,
                disabledBackgroundColor: palette.surface,
                disabledForegroundColor: palette.disabled,
                side: BorderSide(
                  color: isEnabled
                      ? palette.emerald.withValues(alpha: 0.45)
                      : palette.border,
                ),
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
              icon: const Icon(Icons.playlist_play_rounded, size: 20),
              label: Text(
                unreviewedCount > 0
                    ? 'Batch Review ($unreviewedCount)'
                    : 'Batch Review',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Modal bottom sheet allowing the user to pick how many unreviewed games to
/// queue for sequential Stockfish review.
class _BatchReviewSheet extends StatefulWidget {
  const _BatchReviewSheet({required this.unreviewedCount});

  final int unreviewedCount;

  @override
  State<_BatchReviewSheet> createState() => _BatchReviewSheetState();
}

class _BatchReviewSheetState extends State<_BatchReviewSheet> {
  static const List<int> _presets = [3, 5, 10, 20];

  late final TextEditingController _countController;
  int? _parsedCount;
  AnalysisSpeed _selectedSpeed = AnalysisSpeed.balanced;

  @override
  void initState() {
    super.initState();
    final initial = math.min(10, widget.unreviewedCount);
    _parsedCount = initial;
    _countController = TextEditingController(text: '$initial');
  }

  @override
  void dispose() {
    _countController.dispose();
    super.dispose();
  }

  void _selectPreset(int preset) {
    final clamped = preset.clamp(1, widget.unreviewedCount);
    setState(() {
      _parsedCount = clamped;
      _countController.text = '$clamped';
      _countController.selection = TextSelection.fromPosition(
        TextPosition(offset: _countController.text.length),
      );
    });
  }

  void _onInputChanged(String value) {
    setState(() {
      _parsedCount = int.tryParse(value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final parsed = _parsedCount;
    final isValid = parsed != null && parsed >= 1;
    final effectiveCount =
        isValid ? parsed.clamp(1, widget.unreviewedCount) : 0;
    final isOverLimit = parsed != null && parsed > widget.unreviewedCount;

    final String? errorText = !isValid
        ? 'Enter a number between 1 and ${widget.unreviewedCount}'
        : null;
    final String? helperText = isOverLimit
        ? 'Clamped to ${widget.unreviewedCount} available unreviewed ${widget.unreviewedCount == 1 ? 'game' : 'games'}'
        : null;

    final ctaLabel = !isValid
        ? 'Review Games'
        : effectiveCount == 1
            ? 'Review Last 1 Game'
            : 'Review Last $effectiveCount Games';

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            key: const Key('batch_review_sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Review Unreviewed Games',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${widget.unreviewedCount} unreviewed ${widget.unreviewedCount == 1 ? 'game' : 'games'} available (already reviewed games are skipped)',
                style: TextStyle(
                  fontSize: 13,
                  color: palette.textMuted,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _presets.map((preset) {
                  final clampedPreset = preset.clamp(1, widget.unreviewedCount);
                  final isSelected =
                      isValid && effectiveCount == clampedPreset &&
                          (preset <= widget.unreviewedCount ||
                              parsed == preset);
                  return ChoiceChip(
                    key: Key('batch_preset_$preset'),
                    label: Text('$preset'),
                    selected: isSelected,
                    onSelected: (_) => _selectPreset(preset),
                    selectedColor: palette.emerald.withValues(alpha: 0.22),
                    backgroundColor: palette.surfaceElevated,
                    side: BorderSide(
                      color: isSelected ? palette.emerald : palette.border,
                    ),
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? palette.emeraldLight
                          : palette.textSecondary,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('batch_count_input'),
                controller: _countController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: _onInputChanged,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: palette.surfaceDeep,
                  labelText: 'Number of games (1–${widget.unreviewedCount})',
                  errorText: errorText,
                  helperText: helperText,
                  helperStyle: TextStyle(color: palette.amberLight),
                  prefixIcon: const Icon(Icons.tag_rounded, size: 18),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Analysis Speed',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < AnalysisSpeed.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _SpeedOptionCard(
                        key: Key('batch_speed_${AnalysisSpeed.values[i].name}'),
                        speed: AnalysisSpeed.values[i],
                        isSelected: _selectedSpeed == AnalysisSpeed.values[i],
                        onTap: () => setState(
                          () => _selectedSpeed = AnalysisSpeed.values[i],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const Key('start_batch_review_button'),
                  onPressed: isValid
                      ? () => Navigator.of(context).pop(
                            (count: effectiveCount, speed: _selectedSpeed),
                          )
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.emerald,
                    foregroundColor: palette.background,
                    disabledBackgroundColor: palette.border,
                    disabledForegroundColor: palette.disabled,
                    minimumSize: const Size(double.infinity, 48),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(
                    ctaLabel,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Selectable speed preset card inside [_BatchReviewSheet].
class _SpeedOptionCard extends StatelessWidget {
  const _SpeedOptionCard({
    super.key,
    required this.speed,
    required this.isSelected,
    required this.onTap,
  });

  final AnalysisSpeed speed;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: isSelected
          ? palette.emerald.withValues(alpha: 0.18)
          : palette.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isSelected ? palette.emerald : palette.border,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  speed.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color:
                        isSelected ? palette.emeraldLight : palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  speed.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: isSelected ? palette.emeraldText : palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Foreground progress banner displayed while a game or batch queue is being
/// analyzed.
class _AnalysisProgressBanner extends StatelessWidget {
  const _AnalysisProgressBanner({
    required this.progress,
    required this.onCancel,
    this.queueIndex,
    this.queueTotal,
    this.speed,
  });

  final AnalysisProgress progress;
  final VoidCallback onCancel;
  final int? queueIndex;
  final int? queueTotal;
  final AnalysisSpeed? speed;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final pct = (progress.fraction * 100).round();
    final isBatch = queueTotal != null && queueTotal! > 1;
    final currentGameIdx = (queueIndex ?? 1).clamp(1, queueTotal ?? 1);
    final overallFraction = isBatch
        ? (((currentGameIdx - 1) + progress.fraction) / queueTotal!)
            .clamp(0.0, 1.0)
            .toDouble()
        : (progress.totalPlies > 0 ? progress.fraction : null);

    return Container(
      key: const Key('analysis_progress_banner'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: palette.sky.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: palette.sky.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: palette.sky,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isBatch) ...[
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Batch Review · Game $currentGameIdx of $queueTotal',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: palette.sky,
                              ),
                            ),
                          ),
                          if (speed != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              key: const Key('analysis_speed_badge'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: palette.sky.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: palette.sky.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                speed!.label,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: palette.sky,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                    ],
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Analyzing ply ${progress.currentPly} / ${progress.totalPlies} ($pct%)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isBatch ? 12 : 13,
                              fontWeight:
                                  isBatch ? FontWeight.w500 : FontWeight.w600,
                              color: isBatch
                                  ? palette.textSecondary
                                  : palette.textPrimary,
                            ),
                          ),
                        ),
                        if (!isBatch && speed != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            key: const Key('analysis_speed_badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: palette.sky.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: palette.sky.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              speed!.label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: palette.sky,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                key: const Key('cancel_analysis_button'),
                onPressed: onCancel,
                style: TextButton.styleFrom(
                  foregroundColor: palette.errorText,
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
              value: overallFraction,
              minHeight: 5,
              backgroundColor: palette.surface,
              valueColor: AlwaysStoppedAnimation<Color>(palette.sky),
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
    final palette = AppPalette.of(context);
    final outcome = userOutcomeLabel(game);
    final (outcomeTextColor, outcomeTintColor) = switch (outcome) {
      'WIN' => (palette.emeraldLight, palette.emerald),
      'LOSS' => (palette.errorText, palette.errorRose),
      _ => (palette.amberLight, palette.amber),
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
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _ResultBadge(
                        label: outcome,
                        textColor: outcomeTextColor,
                        tintColor: outcomeTintColor,
                      ),
                      const SizedBox(width: 8),
                      _MetaChip(
                        icon: timeClassIcon,
                        label: _capitalize(game.timeClass),
                      ),
                      const Spacer(),
                      _AnalysisStatusBadge(status: game.analysisStatus),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _PlayerRow(
                    isWhite: true,
                    name: game.whitePlayer,
                    rating: game.whiteRating,
                    isCurrentUser: game.userColor == 'white',
                    isWinner: game.result == '1-0',
                    accuracy: game.whiteAccuracy,
                  ),
                  const SizedBox(height: 4),
                  _PlayerRow(
                    isWhite: false,
                    name: game.blackPlayer,
                    rating: game.blackRating,
                    isCurrentUser: game.userColor == 'black',
                    isWinner: game.result == '0-1',
                    accuracy: game.blackAccuracy,
                  ),
                  const SizedBox(height: 6),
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
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textMuted,
                            ),
                          ),
                        )
                      else
                        Expanded(
                          child: Text(
                            'Standard Chess',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Text(
                        formatPlayedDate(game.playedAt),
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (game.analysisStatus == 'done')
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      if (onDelete != null)
                        IconButton(
                          key: Key('delete_game_${game.id}'),
                          onPressed: onDelete,
                          tooltip: 'Delete game',
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 20),
                          color: palette.textMuted,
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                        ),
                      const Spacer(),
                      if (onReview != null)
                        FilledButton.tonalIcon(
                          key: Key('review_game_${game.id}'),
                          onPressed: onReview,
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                palette.emerald.withValues(alpha: 0.16),
                            foregroundColor: palette.emeraldLight,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            minimumSize: const Size(48, 48),
                            tapTargetSize: MaterialTapTargetSize.padded,
                          ),
                          icon: const Icon(Icons.rate_review_outlined,
                              size: 16),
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
                )
              else if (game.analysisStatus == 'pending' ||
                  game.analysisStatus == 'failed')
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      if (onDelete != null)
                        IconButton(
                          key: Key('delete_game_${game.id}'),
                          onPressed: onDelete,
                          tooltip: 'Delete game',
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 20),
                          color: palette.textMuted,
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                        ),
                      const Spacer(),
                      FilledButton.tonalIcon(
                        key: Key('analyze_game_${game.id}'),
                        onPressed: isAnalysisBusy || onAnalyze == null
                            ? null
                            : onAnalyze,
                        style: FilledButton.styleFrom(
                          backgroundColor:
                              palette.emerald.withValues(alpha: 0.16),
                          foregroundColor: palette.emeraldLight,
                          disabledBackgroundColor:
                              palette.border.withValues(alpha: 0.45),
                          disabledForegroundColor: palette.disabled,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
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
                )
              else if (isAnalyzingThisGame)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: palette.sky,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Running engine...',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.sky,
                        ),
                      ),
                    ],
                  ),
                ),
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
    final palette = AppPalette.of(context);
    final isLowAccuracy = accuracy != null && accuracy! < 75.0;
    final accuracyTextColor =
        isLowAccuracy ? palette.errorText : palette.emeraldLight;
    final accuracyTintColor =
        isLowAccuracy ? palette.blunderRed : palette.emerald;

    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: isWhite ? palette.textPrimary : palette.surfaceDeep,
                  borderRadius: BorderRadius.circular(2.5),
                  border: Border.all(
                    color: isWhite ? palette.disabled : palette.border,
                    width: 1,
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
                    fontWeight:
                        isCurrentUser ? FontWeight.w700 : FontWeight.w500,
                    color:
                        isCurrentUser ? palette.textPrimary : palette.textSubtle,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '($rating)',
                style: TextStyle(
                  fontSize: 13,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: palette.textMuted,
                ),
              ),
              if (isWinner) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.emoji_events_rounded,
                  size: 14,
                  color: palette.amberLight,
                ),
              ],
            ],
          ),
        ),
        if (accuracy != null) ...[
          const SizedBox(width: 8),
          Container(
            constraints: const BoxConstraints(minWidth: 54),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: accuracyTintColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: accuracyTintColor.withValues(alpha: 0.38),
              ),
            ),
            child: Text(
              '${accuracy!.toStringAsFixed(1)}%',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: accuracyTextColor,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _AccountPill extends StatelessWidget {
  const _AccountPill({
    required this.username,
    required this.onTap,
  });

  final String username;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('home_account_pill'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: 44,
            maxWidth: 148,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: palette.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultBadge extends StatelessWidget {
  const _ResultBadge({
    required this.label,
    required this.textColor,
    required this.tintColor,
  });

  final String label;
  final Color textColor;
  final Color tintColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tintColor.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: tintColor.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: textColor,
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
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: palette.textMuted),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: palette.textSubtle,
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
    final palette = AppPalette.of(context);
    final (label, color) = switch (status) {
      'done' => ('Analyzed', palette.emerald),
      'running' => ('Analyzing', palette.sky),
      'failed' => ('Failed', palette.errorRose),
      _ => ('Pending', palette.textMuted),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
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
