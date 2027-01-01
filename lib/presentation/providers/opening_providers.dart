import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/opening_catalog.dart';
import '../../domain/models/opening_models.dart';
import 'app_providers.dart';

/// Fallback username key used to persist offline opening progress when no
/// Chess.com account is currently synced.
const String kOfflineOpeningUsername = '__offline__';

/// Resolves the storage key used for `opening_progress` rows.
String resolveOpeningProgressUsername(String activeUsername) {
  final normalized = activeUsername.trim().toLowerCase();
  return normalized.isEmpty ? kOfflineOpeningUsername : normalized;
}

/// Loads and caches the bundled offline opening repertoire catalog.
final openingCatalogProvider = FutureProvider<OpeningCatalog>((ref) async {
  return OpeningCatalog.loadFromAssets();
});

/// Reactive map of saved opening progress keyed by `lineId` for the active user
/// (or offline local profile if no Chess.com account is synced yet).
final openingProgressProvider =
    StreamProvider<Map<String, OpeningProgressData>>((ref) {
  final activeUsername = ref.watch(activeUsernameProvider);
  final userKey = resolveOpeningProgressUsername(activeUsername);
  final db = ref.watch(appDatabaseProvider);
  return db.watchOpeningProgress(userKey).map((rows) {
    return <String, OpeningProgressData>{
      for (final row in rows) row.lineId: row,
    };
  });
});

/// Computes the active user's biggest opening leak from analyzed Chess.com
/// games (`ply <= 20`). Re-evaluates whenever `insightsSummaryProvider` updates.
final topOpeningLeakProvider = FutureProvider<OpeningLeakSummary?>((ref) async {
  final activeUsername = ref.watch(activeUsernameProvider).trim().toLowerCase();
  if (activeUsername.isEmpty) return null;

  // Watch syncedGamesProvider so new analyses invalidate this provider cleanly.
  ref.watch(syncedGamesProvider);
  final db = ref.watch(appDatabaseProvider);
  return db.getTopOpeningLeak(activeUsername);
});
