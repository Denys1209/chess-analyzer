import 'dart:async';
import 'dart:convert';

import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/data/remote/chesscom_api_client.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _gamePayload({
  required String url,
  String rules = 'chess',
  String? pgn =
      '[Event "Live Chess"]\n[ECO "C50"]\n[ECOUrl "https://www.chess.com/openings/Italian-Game-Giuoco-Piano-3.Bc4-Bc5"]\n[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 1-0',
  String whiteUser = 'Hikaru',
  int whiteRating = 3250,
  String whiteResult = 'win',
  String blackUser = 'Opponent',
  int blackRating = 3100,
  String blackResult = 'resigned',
  String timeControl = '180+1',
  String timeClass = 'blitz',
  int endTime = 1730000000,
}) {
  return {
    'url': url,
    'rules': rules,
    if (pgn != null) 'pgn': pgn,
    'time_control': timeControl,
    'time_class': timeClass,
    'end_time': endTime,
    'white': {
      'username': whiteUser,
      'rating': whiteRating,
      'result': whiteResult,
    },
    'black': {
      'username': blackUser,
      'rating': blackRating,
      'result': blackResult,
    },
  };
}

void main() {
  group('ChessComApiClient', () {
    test('sends required User-Agent header and fetches newest 2 archives first',
        () async {
      final requestedUrls = <String>[];
      final receivedUserAgents = <String?>[];

      final mockClient = MockClient((request) async {
        requestedUrls.add(request.url.toString());
        receivedUserAgents.add(request.headers['User-Agent']);

        if (request.url.path.endsWith('/games/archives')) {
          return http.Response(
            jsonEncode({
              'archives': [
                'https://api.chess.com/pub/player/hikaru/games/2026/09',
                'https://api.chess.com/pub/player/hikaru/games/2026/10',
                'https://api.chess.com/pub/player/hikaru/games/2026/11',
              ],
            }),
            200,
          );
        }

        if (request.url.path.endsWith('/2026/11')) {
          return http.Response(
            jsonEncode({
              'games': [
                _gamePayload(
                  url: 'https://www.chess.com/game/live/101',
                  endTime: 1732000000,
                ),
                // Should be filtered out: non-standard rules
                _gamePayload(
                  url: 'https://www.chess.com/game/live/102',
                  rules: 'chess960',
                ),
                // Should be filtered out: missing PGN
                _gamePayload(
                  url: 'https://www.chess.com/game/live/103',
                  pgn: '   ',
                ),
              ],
            }),
            200,
          );
        }

        if (request.url.path.endsWith('/2026/10')) {
          return http.Response(
            jsonEncode({
              'games': [
                _gamePayload(
                  url: 'https://www.chess.com/game/live/100',
                  whiteUser: 'MagnusCarlsen',
                  whiteResult: 'agreed',
                  blackUser: 'hikaru',
                  blackResult: 'agreed',
                  timeClass: 'rapid',
                  endTime: 1731000000,
                ),
              ],
            }),
            200,
          );
        }

        if (request.url.path.endsWith('/2026/09')) {
          return http.Response(
            jsonEncode({
              'games': [
                _gamePayload(
                  url: 'https://www.chess.com/game/live/99',
                  endTime: 1730000000,
                ),
              ],
            }),
            200,
          );
        }

        return http.Response('Not found', 404);
      });

      final api = ChessComApiClient(
        httpClient: mockClient,
        sendUserAgentHeader: true,
      );

      final page1 = await api.fetchGames('Hikaru');
      expect(
        receivedUserAgents,
        everyElement(equals(ChessComApiClient.userAgent)),
      );
      expect(requestedUrls, [
        'https://api.chess.com/pub/player/hikaru/games/archives',
        'https://api.chess.com/pub/player/hikaru/games/2026/11',
        'https://api.chess.com/pub/player/hikaru/games/2026/10',
      ]);

      expect(page1.games.length, 2);
      expect(page1.fetchedArchiveCount, 2);
      expect(page1.totalArchiveCount, 3);
      expect(page1.nextArchiveOffset, 2);
      expect(page1.hasMoreArchives, isTrue);

      final firstGame = page1.games[0];
      expect(firstGame.username.value, 'hikaru');
      expect(firstGame.userColor.value, 'white');
      expect(firstGame.result.value, '1-0');
      expect(firstGame.ecoCode.value, 'C50');
      expect(firstGame.openingName.value, 'Italian Game Giuoco Piano');

      final secondGame = page1.games[1];
      expect(secondGame.userColor.value, 'black');
      expect(secondGame.result.value, '1/2-1/2');
      expect(secondGame.timeClass.value, 'rapid');

      // Load older page (offset = 2)
      final page2 = await api.fetchGames('hikaru', archiveOffset: 2);
      expect(page2.games.length, 1);
      expect(page2.nextArchiveOffset, 3);
      expect(page2.hasMoreArchives, isFalse);
    });

    test('syncUserGames persists to Drift and ignores duplicates on re-sync',
        () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/games/archives')) {
          return http.Response(
            jsonEncode({
              'archives': [
                'https://api.chess.com/pub/player/hikaru/games/2026/11',
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'games': [
              _gamePayload(
                url: 'https://www.chess.com/game/live/201',
                endTime: 1732000100,
              ),
              _gamePayload(
                url: 'https://www.chess.com/game/live/202',
                endTime: 1732000200,
              ),
            ],
          }),
          200,
        );
      });

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final api = ChessComApiClient(
        httpClient: mockClient,
        sendUserAgentHeader: true,
      );

      final firstSync = await api.syncUserGames(db, 'Hikaru');
      expect(firstSync.fetchedGamesCount, 2);
      expect(firstSync.newlyInsertedCount, 2);
      expect(firstSync.hasMoreArchives, isFalse);

      final secondSync = await api.syncUserGames(db, 'hikaru');
      expect(secondSync.fetchedGamesCount, 2);
      expect(secondSync.newlyInsertedCount, 0);

      final stored = await db.getGamesForUser('hikaru');
      expect(stored.length, 2);
    });

    test('handles API errors (404, 429, 500, invalid JSON, empty username)',
        () async {
      final client404 = ChessComApiClient(
        httpClient: MockClient((_) async => http.Response('Not found', 404)),
        sendUserAgentHeader: true,
      );
      await expectLater(
        () => client404.fetchArchives('nonexistent_user'),
        throwsA(
          isA<ChessComApiException>()
              .having((e) => e.statusCode, 'statusCode', 404),
        ),
      );

      final client429 = ChessComApiClient(
        httpClient: MockClient((_) async => http.Response('Too many', 429)),
        sendUserAgentHeader: true,
        retryDelay: (_) async {},
      );
      await expectLater(
        () => client429.fetchArchives('hikaru'),
        throwsA(
          isA<ChessComApiException>()
              .having((e) => e.statusCode, 'statusCode', 429),
        ),
      );

      final client500 = ChessComApiClient(
        httpClient: MockClient((_) async => http.Response('Error', 500)),
        sendUserAgentHeader: true,
        retryDelay: (_) async {},
      );
      await expectLater(
        () => client500.fetchArchives('hikaru'),
        throwsA(
          isA<ChessComApiException>()
              .having((e) => e.statusCode, 'statusCode', 500),
        ),
      );

      final clientBadJson = ChessComApiClient(
        httpClient: MockClient((_) async => http.Response('not-json', 200)),
        sendUserAgentHeader: true,
      );
      await expectLater(
        () => clientBadJson.fetchArchives('hikaru'),
        throwsA(isA<ChessComApiException>()),
      );

      await expectLater(
        () => client404.fetchArchives('   '),
        throwsA(isA<ChessComApiException>()),
      );
    });

    test('resolveResult and extractOpeningName cover edge cases', () {
      expect(
        ChessComApiClient.resolveResult(
          whiteResult: 'checkmated',
          blackResult: 'win',
        ),
        '0-1',
      );
      expect(
        ChessComApiClient.resolveResult(
          whiteResult: 'unknown',
          blackResult: 'unknown',
          pgnResult: '1-0',
        ),
        '1-0',
      );
      expect(
        ChessComApiClient.extractOpeningName(
          openingHeader: 'French Defense',
          ecoUrl: 'https://www.chess.com/openings/Ignored',
        ),
        'French Defense',
      );
      expect(
        ChessComApiClient.extractOpeningName(
          ecoUrl:
              'https://www.chess.com/openings/Sicilian-Defense-Najdorf-Variation-6.Bg5',
        ),
        'Sicilian Defense Najdorf Variation',
      );
      expect(ChessComApiClient.extractOpeningName(), isNull);
    });

    test('retries HTTP 429 and 5xx with exponential backoff up to maxRetries',
        () async {
      var attempts = 0;
      final recordedDelays = <Duration>[];
      final mockClient = MockClient((request) async {
        attempts++;
        if (attempts == 1) return http.Response('Rate limited', 429);
        if (attempts == 2) return http.Response('Service unavailable', 503);
        return http.Response(
          jsonEncode({
            'archives': [
              'https://api.chess.com/pub/player/hikaru/games/2026/11',
            ],
          }),
          200,
        );
      });

      final api = ChessComApiClient(
        httpClient: mockClient,
        sendUserAgentHeader: true,
        maxRetries: 2,
        retryDelay: (delay) async {
          recordedDelays.add(delay);
        },
      );

      final archives = await api.fetchArchives('hikaru');
      expect(archives, hasLength(1));
      expect(attempts, 3);
      expect(
        recordedDelays,
        [const Duration(milliseconds: 500), const Duration(milliseconds: 1000)],
      );
    });

    test('throws ChessComApiException when request exceeds timeout', () async {
      final neverCompletes = Completer<http.Response>();
      final mockClient = MockClient((_) => neverCompletes.future);

      final api = ChessComApiClient(
        httpClient: mockClient,
        sendUserAgentHeader: true,
        requestTimeout: const Duration(milliseconds: 1),
      );

      await expectLater(
        () => api.fetchArchives('hikaru'),
        throwsA(
          isA<ChessComApiException>().having(
            (e) => e.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
    });

    test('validates archiveOffset and monthsToFetch arguments', () async {
      final api = ChessComApiClient(
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        sendUserAgentHeader: true,
      );

      await expectLater(
        () => api.fetchGames('hikaru', archiveOffset: -1),
        throwsArgumentError,
      );
      await expectLater(
        () => api.fetchGames('hikaru', monthsToFetch: 0),
        throwsArgumentError,
      );
      await expectLater(
        () => api.fetchGames('hikaru', monthsToFetch: -2),
        throwsArgumentError,
      );
    });

    test('returns empty ChessComFetchResult when player has no archives',
        () async {
      final api = ChessComApiClient(
        httpClient: MockClient(
          (_) async => http.Response(jsonEncode({'archives': []}), 200),
        ),
        sendUserAgentHeader: true,
      );

      final result = await api.fetchGames('brandnewplayer');
      expect(result.games, isEmpty);
      expect(result.fetchedArchiveCount, 0);
      expect(result.totalArchiveCount, 0);
      expect(result.nextArchiveOffset, 0);
      expect(result.hasMoreArchives, isFalse);
    });

    test('rejects archive URLs that are not HTTPS on api.chess.com', () async {
      expect(
        ChessComApiClient.isValidArchiveUrl(
          'https://api.chess.com/pub/player/hikaru/games/2026/11',
        ),
        isTrue,
      );
      expect(
        ChessComApiClient.isValidArchiveUrl(
          'http://api.chess.com/pub/player/hikaru/games/2026/11',
        ),
        isFalse,
      );
      expect(
        ChessComApiClient.isValidArchiveUrl(
          'https://evil.example.com/pub/player/hikaru/games/2026/11',
        ),
        isFalse,
      );

      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/games/archives')) {
          return http.Response(
            jsonEncode({
              'archives': [
                'https://evil.example.com/pub/player/hikaru/games/2026/11',
              ],
            }),
            200,
          );
        }
        fail('Should never fetch an untrusted archive host');
      });

      final api = ChessComApiClient(
        httpClient: mockClient,
        sendUserAgentHeader: true,
      );

      await expectLater(
        () => api.fetchGames('hikaru'),
        throwsA(
          isA<ChessComApiException>().having(
            (e) => e.message,
            'message',
            contains('Invalid Chess.com archive URL'),
          ),
        ),
      );
    });
  });
}
