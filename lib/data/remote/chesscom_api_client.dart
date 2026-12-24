import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../db/app_database.dart';

/// Exception thrown when a Chess.com Public API request fails.
class ChessComApiException implements Exception {
  ChessComApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode != null
      ? 'ChessComApiException($statusCode): $message'
      : 'ChessComApiException: $message';
}

/// Result of fetching one or more monthly archives from Chess.com.
class ChessComFetchResult {
  const ChessComFetchResult({
    required this.games,
    required this.fetchedArchiveCount,
    required this.totalArchiveCount,
    required this.nextArchiveOffset,
    required this.hasMoreArchives,
  });

  final List<GamesCompanion> games;
  final int fetchedArchiveCount;
  final int totalArchiveCount;
  final int nextArchiveOffset;
  final bool hasMoreArchives;
}

/// Summary returned after syncing fetched games into local SQLite storage.
class SyncSummary {
  const SyncSummary({
    required this.fetchedGamesCount,
    required this.newlyInsertedCount,
    required this.fetchedArchiveCount,
    required this.totalArchiveCount,
    required this.nextArchiveOffset,
    required this.hasMoreArchives,
  });

  final int fetchedGamesCount;
  final int newlyInsertedCount;
  final int fetchedArchiveCount;
  final int totalArchiveCount;
  final int nextArchiveOffset;
  final bool hasMoreArchives;
}

/// Client for the Chess.com Public API (`api.chess.com/pub`).
class ChessComApiClient {
  ChessComApiClient({
    http.Client? httpClient,
    this.baseUrl = 'https://api.chess.com/pub',
    bool? sendUserAgentHeader,
    Duration requestTimeout = const Duration(seconds: 15),
    int maxRetries = 2,
    Future<void> Function(Duration delay)? retryDelay,
  })  : _httpClient = httpClient ?? http.Client(),
        _sendUserAgentHeader = sendUserAgentHeader ?? !kIsWeb,
        _requestTimeout = requestTimeout,
        _maxRetries = maxRetries,
        _retryDelay = retryDelay ?? Future<void>.delayed;

  static const String userAgent = 'ChessReviewApp/1.0 (contact: local-user)';
  static const String allowedArchiveHost = 'api.chess.com';

  final http.Client _httpClient;
  final String baseUrl;
  final bool _sendUserAgentHeader;
  final Duration _requestTimeout;
  final int _maxRetries;
  final Future<void> Function(Duration delay) _retryDelay;

  /// Validates that an archive URL uses HTTPS on `api.chess.com`.
  static bool isValidArchiveUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    return uri.scheme == 'https' &&
        uri.host.toLowerCase() == allowedArchiveHost;
  }

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        if (_sendUserAgentHeader) 'User-Agent': userAgent,
      };

  /// Fetches the list of monthly archive URLs for [username].
  Future<List<String>> fetchArchives(String username) async {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty) {
      throw ChessComApiException('Username cannot be empty.');
    }

    final uri = Uri.parse(
      '$baseUrl/player/${Uri.encodeComponent(normalized)}/games/archives',
    );

    final response = await _getWithErrorHandling(uri);
    final decoded = _decodeJsonMap(response.body);
    final rawArchives = decoded['archives'];
    if (rawArchives is! List) {
      return const [];
    }

    return rawArchives.whereType<String>().toList(growable: false);
  }

  /// Fetches standard chess games with valid PGNs from Chess.com monthly archives.
  ///
  /// Archives are iterated from newest to oldest. By default, fetches the latest
  /// 2 monthly archives (`archiveOffset = 0`, `monthsToFetch = 2`).
  Future<ChessComFetchResult> fetchGames(
    String username, {
    int archiveOffset = 0,
    int monthsToFetch = 2,
  }) async {
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty) {
      throw ChessComApiException('Username cannot be empty.');
    }
    if (archiveOffset < 0 || monthsToFetch <= 0) {
      throw ArgumentError(
        'archiveOffset must be >= 0 and monthsToFetch must be > 0.',
      );
    }

    final archives = await fetchArchives(normalized);
    final totalArchives = archives.length;
    if (totalArchives == 0 || archiveOffset >= totalArchives) {
      return ChessComFetchResult(
        games: const [],
        fetchedArchiveCount: 0,
        totalArchiveCount: totalArchives,
        nextArchiveOffset: archiveOffset,
        hasMoreArchives: false,
      );
    }

    // Chess.com returns archives chronologically (oldest -> newest).
    final newestFirst = archives.reversed.toList(growable: false);
    final targetArchives =
        newestFirst.skip(archiveOffset).take(monthsToFetch).toList();

    final parsedGames = <GamesCompanion>[];
    for (final archiveUrl in targetArchives) {
      if (!isValidArchiveUrl(archiveUrl)) {
        throw ChessComApiException(
          'Invalid Chess.com archive URL: $archiveUrl',
        );
      }
      final response = await _getWithErrorHandling(Uri.parse(archiveUrl));
      final decoded = _decodeJsonMap(response.body);
      final rawGames = decoded['games'];
      if (rawGames is! List) continue;

      for (final item in rawGames) {
        if (item is! Map<String, dynamic>) continue;
        final companion = parseGameJson(item, normalized);
        if (companion != null) {
          parsedGames.add(companion);
        }
      }
    }

    final nextOffset = archiveOffset + targetArchives.length;
    return ChessComFetchResult(
      games: parsedGames,
      fetchedArchiveCount: targetArchives.length,
      totalArchiveCount: totalArchives,
      nextArchiveOffset: nextOffset,
      hasMoreArchives: nextOffset < totalArchives,
    );
  }

  /// Fetches games from Chess.com and inserts new ones into [database]
  /// using `INSERT OR IGNORE` on `chesscomUrl`.
  Future<SyncSummary> syncUserGames(
    AppDatabase database,
    String username, {
    int archiveOffset = 0,
    int monthsToFetch = 2,
  }) async {
    final fetchResult = await fetchGames(
      username,
      archiveOffset: archiveOffset,
      monthsToFetch: monthsToFetch,
    );

    final inserted =
        await database.insertGamesIgnoreDuplicates(fetchResult.games);

    return SyncSummary(
      fetchedGamesCount: fetchResult.games.length,
      newlyInsertedCount: inserted,
      fetchedArchiveCount: fetchResult.fetchedArchiveCount,
      totalArchiveCount: fetchResult.totalArchiveCount,
      nextArchiveOffset: fetchResult.nextArchiveOffset,
      hasMoreArchives: fetchResult.hasMoreArchives,
    );
  }

  /// Parses a single Chess.com archive game JSON object into a [GamesCompanion].
  ///
  /// Returns `null` if the game is not standard chess (`rules != "chess"`) or
  /// does not include a non-empty `pgn` field.
  static GamesCompanion? parseGameJson(
    Map<String, dynamic> json,
    String normalizedUsername,
  ) {
    final rules = json['rules']?.toString().toLowerCase();
    if (rules != 'chess') return null;

    final pgn = json['pgn']?.toString();
    if (pgn == null || pgn.trim().isEmpty) return null;

    final url = json['url']?.toString().trim();
    if (url == null || url.isEmpty) return null;

    final white = json['white'];
    final black = json['black'];
    if (white is! Map<String, dynamic> || black is! Map<String, dynamic>) {
      return null;
    }

    final whitePlayer = white['username']?.toString().trim() ?? '';
    final blackPlayer = black['username']?.toString().trim() ?? '';
    if (whitePlayer.isEmpty || blackPlayer.isEmpty) return null;

    final whiteRating = (white['rating'] as num?)?.toInt() ?? 0;
    final blackRating = (black['rating'] as num?)?.toInt() ?? 0;

    final userColor = whitePlayer.toLowerCase() == normalizedUsername
        ? 'white'
        : 'black';

    final pgnHeaders = parsePgnHeaders(pgn);
    final result = resolveResult(
      whiteResult: white['result']?.toString(),
      blackResult: black['result']?.toString(),
      pgnResult: pgnHeaders['Result'],
    );

    final timeControl = json['time_control']?.toString() ?? '';
    final timeClass = (json['time_class']?.toString() ?? 'rapid').toLowerCase();
    final playedAt = (json['end_time'] as num?)?.toInt() ?? 0;

    final ecoCode = pgnHeaders['ECO']?.trim().isNotEmpty == true
        ? pgnHeaders['ECO']!.trim()
        : null;

    final openingName = extractOpeningName(
      ecoUrl: pgnHeaders['ECOUrl'] ?? json['eco']?.toString(),
      openingHeader: pgnHeaders['Opening'],
    );

    return GamesCompanion.insert(
      chesscomUrl: url,
      username: normalizedUsername,
      userColor: userColor,
      whitePlayer: whitePlayer,
      blackPlayer: blackPlayer,
      whiteRating: whiteRating,
      blackRating: blackRating,
      result: result,
      timeControl: timeControl,
      timeClass: timeClass,
      openingName: Value(openingName),
      ecoCode: Value(ecoCode),
      playedAt: playedAt,
      pgn: pgn,
    );
  }

  /// Extracts PGN tag pairs such as `[ECO "B20"]` and `[ECOUrl "..."]`.
  static Map<String, String> parsePgnHeaders(String pgn) {
    final headers = <String, String>{};
    final pattern = RegExp(r'^\[([A-Za-z0-9_]+)\s+"([^"]*)"\]', multiLine: true);
    for (final match in pattern.allMatches(pgn)) {
      final key = match.group(1);
      final value = match.group(2);
      if (key != null && value != null) {
        headers[key] = value;
      }
    }
    return headers;
  }

  /// Resolves a normalized PGN result (`"1-0"`, `"0-1"`, or `"1/2-1/2"`).
  static String resolveResult({
    String? whiteResult,
    String? blackResult,
    String? pgnResult,
  }) {
    final w = whiteResult?.toLowerCase();
    final b = blackResult?.toLowerCase();

    if (w == 'win') return '1-0';
    if (b == 'win') return '0-1';

    const drawResults = {
      'agreed',
      'repetition',
      'stalemate',
      'insufficient',
      '50move',
      'timevsinsufficient',
    };
    if ((w != null && drawResults.contains(w)) ||
        (b != null && drawResults.contains(b))) {
      return '1/2-1/2';
    }

    if (pgnResult == '1-0' || pgnResult == '0-1' || pgnResult == '1/2-1/2') {
      return pgnResult!;
    }

    return '1/2-1/2';
  }

  /// Extracts a human-readable opening name from a Chess.com `ECOUrl` or PGN `Opening` header.
  static String? extractOpeningName({
    String? ecoUrl,
    String? openingHeader,
  }) {
    if (openingHeader != null && openingHeader.trim().isNotEmpty) {
      return openingHeader.trim();
    }

    if (ecoUrl == null || ecoUrl.trim().isEmpty) return null;

    final uri = Uri.tryParse(ecoUrl.trim());
    final segments = uri?.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments == null || segments.isEmpty) return null;

    final slug = Uri.decodeComponent(segments.last);
    if (slug.isEmpty) return null;

    // Strip trailing move sequence like "...-3.Nf3-Nc6" or "-2...d6"
    final cleanedSlug = slug.replaceAll(
      RegExp(r'-\d+\.{1,3}[A-Za-z0-9+#=-].*$'),
      '',
    );

    final readable = cleanedSlug.replaceAll('-', ' ').trim();
    return readable.isEmpty ? null : readable;
  }

  Future<http.Response> _getWithErrorHandling(Uri uri) async {
    for (var attempt = 0; attempt <= _maxRetries; attempt++) {
      http.Response response;
      try {
        response = await _httpClient
            .get(uri, headers: _headers)
            .timeout(_requestTimeout);
      } on TimeoutException {
        throw ChessComApiException(
          'Request to Chess.com timed out after ${_requestTimeout.inSeconds}s.',
        );
      } catch (e) {
        throw ChessComApiException('Network request failed: $e');
      }

      if (response.statusCode == 404) {
        throw ChessComApiException(
          'Player or archive not found on Chess.com.',
          statusCode: 404,
        );
      }

      final isRetryable =
          response.statusCode == 429 || response.statusCode >= 500;
      if (isRetryable && attempt < _maxRetries) {
        final backoff = Duration(milliseconds: 500 * (1 << attempt));
        await _retryDelay(backoff);
        continue;
      }

      if (response.statusCode == 429) {
        throw ChessComApiException(
          'Rate limited by Chess.com. Please try again shortly.',
          statusCode: 429,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ChessComApiException(
          'Chess.com API returned HTTP ${response.statusCode}.',
          statusCode: response.statusCode,
        );
      }

      return response;
    }

    throw ChessComApiException('Chess.com request failed after retries.');
  }

  Map<String, dynamic> _decodeJsonMap(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      throw ChessComApiException('Unexpected JSON response format.');
    } on FormatException catch (e) {
      throw ChessComApiException('Invalid JSON response: ${e.message}');
    }
  }

  void dispose() {
    _httpClient.close();
  }
}
