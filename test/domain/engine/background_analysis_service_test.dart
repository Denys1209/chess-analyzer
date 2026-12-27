import 'dart:async';

import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/eco_book.dart';
import 'package:chess_analyzer/domain/engine/background_analysis_service.dart';
import 'package:chess_analyzer/domain/engine/stockfish_isolate.dart';
import 'package:chess_analyzer/domain/models/engine_eval.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingBackgroundService implements BackgroundAnalysisService {
  final List<String> events = <String>[];
  VoidCallback? cancelHandler;

  @override
  void setCancelHandler(VoidCallback? onCancel) {
    cancelHandler = onCancel;
  }

  @override
  Future<void> start({
    required String title,
    required String body,
    int current = 0,
    int max = 0,
  }) async {
    events.add('start:$title');
  }

  @override
  Future<void> updateProgress({
    required String title,
    required String body,
    required int current,
    required int max,
  }) async {
    events.add('update:$title:$current/$max');
  }

  @override
  Future<void> stop() async {
    events.add('stop');
  }

  void simulateOsNotificationCancel() {
    cancelHandler?.call();
  }
}

class _GatedFakeEngine implements ChessEngine {
  _GatedFakeEngine({this.gate});

  final Completer<void>? gate;
  final Completer<void> firstEvalStarted = Completer<void>();
  bool _cancelled = false;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEval> evaluate(
    String fen, {
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    _cancelled = false;
    if (!firstEvalStarted.isCompleted) {
      firstEvalStarted.complete();
    }
    if (gate != null) {
      await gate!.future;
    }
    if (_cancelled) {
      throw const EngineCancelledException();
    }
    return const EngineEval(
      bestMoveUci: 'e2e4',
      primary: EngineLine(rank: 1, cpWhite: 20, pvUci: ['e2e4']),
    );
  }

  @override
  void cancelCurrent() {
    _cancelled = true;
    if (gate != null && !gate!.isCompleted) {
      gate!.complete();
    }
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  group('BackgroundAnalysisService integration', () {
    test('starts, updates progress, and stops on single and batch analysis',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/bg1',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Carlsen',
          whiteRating: 3200,
          blackRating: 3200,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500001,
          pgn: '1. e4 e5 2. Nf3 Nc6 1-0',
        ),
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/bg2',
          username: 'hikaru',
          userColor: 'black',
          whitePlayer: 'Firouzja',
          blackPlayer: 'Hikaru',
          whiteRating: 3180,
          blackRating: 3200,
          result: '0-1',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500002,
          pgn: '1. d4 d5 2. c4 e6 0-1',
        ),
      ]);
      final games = await db.getGamesForUser('hikaru');
      final bg = _RecordingBackgroundService();

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
          chessEngineProvider.overrideWithValue(_GatedFakeEngine()),
          backgroundAnalysisServiceProvider.overrideWithValue(bg),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(analysisControllerProvider.notifier)
          .analyzeBatch(games, speed: AnalysisSpeed.fast);

      expect(bg.events.first, 'start:Batch Review · Game 1 of 2');
      expect(
        bg.events.any((e) => e.startsWith('update:Batch Review · Game 2 of 2')),
        isTrue,
      );
      expect(bg.events.last, 'stop');
    });

    test('OS notification Cancel callback immediately cancels active analysis',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.insertGamesIgnoreDuplicates([
        GamesCompanion.insert(
          chesscomUrl: 'https://www.chess.com/game/live/bg3',
          username: 'hikaru',
          userColor: 'white',
          whitePlayer: 'Hikaru',
          blackPlayer: 'Nepo',
          whiteRating: 3200,
          blackRating: 3150,
          result: '1-0',
          timeControl: '180',
          timeClass: 'blitz',
          playedAt: 1732500003,
          pgn: '1. e4 e5 2. Nf3 Nc6 1-0',
        ),
      ]);
      final game = (await db.getGamesForUser('hikaru')).single;
      final bg = _RecordingBackgroundService();
      final gate = Completer<void>();
      final engine = _GatedFakeEngine(gate: gate);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          ecoBookProvider.overrideWith((ref) async => EcoBook.empty()),
          chessEngineProvider.overrideWithValue(engine),
          backgroundAnalysisServiceProvider.overrideWithValue(bg),
        ],
      );
      addTearDown(container.dispose);

      final future = container
          .read(analysisControllerProvider.notifier)
          .analyzeGame(game);

      await engine.firstEvalStarted.future;
      bg.simulateOsNotificationCancel();
      await future;

      expect(bg.events.first, startsWith('start:Analyzing Hikaru vs Nepo'));
      expect(bg.events.last, 'stop');
      final updated = (await db.getGamesForUser('hikaru')).single;
      expect(updated.analysisStatus, 'pending');
    });
  });
}
