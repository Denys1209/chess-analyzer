import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chess_analyzer/app.dart';
import 'package:chess_analyzer/data/db/app_database.dart';
import 'package:chess_analyzer/domain/coach/opening_catalog.dart';
import 'package:chess_analyzer/domain/coach/piper_tts_service.dart';
import 'package:chess_analyzer/domain/coach/piper_voice_manager.dart';
import 'package:chess_analyzer/domain/coach/template_realizer.dart';
import 'package:chess_analyzer/domain/models/motif_fact.dart';
import 'package:chess_analyzer/presentation/providers/app_providers.dart';
import 'package:chess_analyzer/presentation/providers/voice_coach_provider.dart';
import 'package:chess_analyzer/presentation/screens/learning_screen.dart';
import 'package:chess_analyzer/presentation/screens/opening_trainer_screen.dart';
import 'package:chess_analyzer/presentation/widgets/review_board.dart';
import 'package:drift/backends.dart' show DelegatedDatabase;
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const String _startFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const String _afterA3Fen =
    'rnbqkbnr/pppppppp/8/8/8/P7/1PPPPPPP/RNBQKBNR b KQkq - 0 1';

const PiperVoicePaths _kFakeVoicePaths = PiperVoicePaths(
  voiceDir: '/tmp/piper_voices/vits-piper-en_US-hfc_female-medium',
  modelPath:
      '/tmp/piper_voices/vits-piper-en_US-hfc_female-medium/en_US-hfc_female-medium.onnx',
  tokensPath:
      '/tmp/piper_voices/vits-piper-en_US-hfc_female-medium/tokens.txt',
  dataDir:
      '/tmp/piper_voices/vits-piper-en_US-hfc_female-medium/espeak-ng-data',
);

class _FakePiperVoiceManager extends PiperVoiceManager {
  _FakePiperVoiceManager({this.installed = true});

  bool installed;

  @override
  Future<PiperVoicePaths?> getInstalledPaths() async {
    return installed ? _kFakeVoicePaths : null;
  }
}

class _FakeVoiceSynthesizer implements VoiceSynthesizer {
  final List<String> synthesizedTexts = <String>[];

  @override
  Future<void> ensureInitialized(PiperVoicePaths paths) async {}

  @override
  Future<Uint8List> synthesizeToWav(String text, {double speed = 1.0}) async {
    synthesizedTexts.add(text);
    return encodePcm16Wav(Float32List.fromList(<double>[0.1, -0.1]), 22050);
  }

  @override
  Future<void> dispose() async {}
}

class _FakeVoiceAudioPlayer implements VoiceAudioPlayer {
  final StreamController<void> _completeController =
      StreamController<void>.broadcast();
  int playCount = 0;
  int stopCount = 0;

  @override
  Stream<void> get onComplete => _completeController.stream;

  @override
  Future<void> playWavBytes(Uint8List wavBytes) async {
    playCount++;
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  Future<void> dispose() async {
    await _completeController.close();
  }
}

TemplateRealizer _testRealizer() {
  return TemplateRealizer(const {
    'blunder:missed_fork': [
      '{played} missed a winning fork; {best} was much stronger.',
    ],
    'default:default': [
      '{played} was played; {best} was stronger.',
    ],
  });
}

Future<void> _seedBlunderPuzzle(AppDatabase db) async {
  await db.insertGamesIgnoreDuplicates([
    GamesCompanion.insert(
      chesscomUrl: 'https://www.chess.com/game/live/autospeak-1',
      username: 'hikaru',
      pgn: '1. a3 *',
      whitePlayer: 'hikaru',
      blackPlayer: 'opponent',
      whiteRating: 1500,
      blackRating: 1500,
      userColor: 'white',
      result: '0-1',
      timeClass: 'blitz',
      timeControl: '180',
      playedAt: 1700000000,
    ),
  ]);
  final stored = (await db.getGamesForUser('hikaru')).single;
  await db.saveGameAnalysis(
    gameId: stored.id,
    whiteAccuracy: 70.0,
    blackAccuracy: 85.0,
    moveEntries: [
      MovesCompanion.insert(
        gameId: stored.id,
        ply: 1,
        sanMove: 'a3',
        uciMove: 'a2a3',
        fenBefore: _startFen,
        fenAfter: _afterA3Fen,
        bestMoveUci: const Value('e2e4'),
        bestMoveSan: const Value('e4'),
        classification: 'blunder',
        winPctDrop: 25.0,
        moveAccuracy: 15.0,
        motifFactsJson: Value(
          const MotifFact(
            motif: MotifType.missedFork,
            piece: 'Knight',
            square: 'e4',
          ).toJsonString(),
        ),
      ),
    ],
  );
}

void main() {
  group('VoiceCoach auto-speak default & persistence', () {
    test('VoiceCoachState.autoSpeak defaults to true', () {
      const state = VoiceCoachState();
      expect(state.autoSpeak, isTrue);
    });

    test('persists autoSpeak in SQLite AppSettings and restores on startup',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      final manager = _FakePiperVoiceManager(installed: true);
      final synth = _FakeVoiceSynthesizer();
      final player = _FakeVoiceAudioPlayer();
      addTearDown(() async {
        await player.dispose();
        await (db.executor as DelegatedDatabase).delegate.close();
      });

      final controller1 = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
        database: db,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller1.state.autoSpeak, isTrue);

      // Start speaking, then toggle autoSpeak OFF — should stop speech & persist 'false'.
      await controller1.speak('Play e4 to control the center.');
      expect(controller1.state.status, VoiceCoachStatus.speaking);

      controller1.toggleAutoSpeak();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller1.state.autoSpeak, isFalse);
      expect(controller1.state.status, VoiceCoachStatus.ready);
      expect(
        await db.getSetting(VoiceCoachController.autoSpeakSettingKey),
        'false',
      );
      controller1.dispose();

      // New controller instance should restore persisted autoSpeak == false.
      final controller2 = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
        database: db,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller2.state.autoSpeak, isFalse);

      // Toggling back ON persists 'true'.
      controller2.toggleAutoSpeak();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller2.state.autoSpeak, isTrue);
      expect(
        await db.getSetting(VoiceCoachController.autoSpeakSettingKey),
        'true',
      );
      controller2.dispose();
    });

    test(
        'speak(toggleIfSame: false) never toggles off on same text and interrupts cleanly on new text',
        () async {
      final manager = _FakePiperVoiceManager(installed: true);
      final synth = _FakeVoiceSynthesizer();
      final player = _FakeVoiceAudioPlayer();

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(Duration.zero);

      await controller.speak('Look for a double attack.', toggleIfSame: false);
      expect(controller.state.status, VoiceCoachStatus.speaking);
      expect(synth.synthesizedTexts, <String>['Look for a double attack.']);

      // Repeating with toggleIfSame: false should keep speaking without toggling off.
      await controller.speak('Look for a double attack.', toggleIfSame: false);
      expect(controller.state.status, VoiceCoachStatus.speaking);
      expect(synth.synthesizedTexts.length, 1);

      // Speaking new text smoothly interrupts and speaks the new line.
      await controller.speak('Great find!', toggleIfSame: false);
      expect(controller.state.status, VoiceCoachStatus.speaking);
      expect(controller.state.activeText, 'Great find!');
      expect(
        synth.synthesizedTexts,
        <String>['Look for a double attack.', 'Great find!'],
      );
    });
  });

  group('LearningScreen auto-speak', () {
    late AppDatabase db;
    late _FakeVoiceSynthesizer synth;
    late _FakeVoiceAudioPlayer player;
    late VoiceCoachController voiceController;
    var dbClosed = false;

    setUp(() {
      dbClosed = false;
      db = AppDatabase(NativeDatabase.memory());
      synth = _FakeVoiceSynthesizer();
      player = _FakeVoiceAudioPlayer();
      voiceController = VoiceCoachController(
        voiceManager: _FakePiperVoiceManager(installed: true),
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        await player.dispose();
        if (!dbClosed) {
          await (db.executor as DelegatedDatabase).delegate.close();
        }
      });
    });

    Future<void> pumpLearning(
      WidgetTester tester, {
      bool isActiveTab = true,
    }) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            activeUsernameProvider.overrideWith((ref) => 'hikaru'),
            templateRealizerProvider
                .overrideWith((ref) async => _testRealizer()),
            voiceCoachProvider.overrideWith((ref) => voiceController),
          ],
          child: MaterialApp(
            theme: ChessAnalyzerApp.buildDarkTheme(),
            home: LearningScreen(isActiveTab: isActiveTab),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> cleanup(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 20));
      await db.close();
      dbClosed = true;
    }

    testWidgets(
        'auto-speaks on Hint, Incorrect move, and Solved when autoSpeak is ON',
        (tester) async {
      await _seedBlunderPuzzle(db);
      await pumpLearning(tester);

      // Nothing spoken yet while waiting with no hint.
      expect(synth.synthesizedTexts, isEmpty);

      // 1. Tap Hint -> speaks conceptual hint.
      await tester.ensureVisible(find.byKey(const Key('puzzle_hint_button')));
      await tester.tap(find.byKey(const Key('puzzle_hint_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        synth.synthesizedTexts.any((t) => t.contains('double attack')),
        isTrue,
      );

      // 2. Play an incorrect move (the blunder a2a3) -> speaks refutation/feedback.
      final board = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      board.onMovePlayed?.call('a2a3');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        synth.synthesizedTexts.any((t) => t.contains('blunder you played')),
        isTrue,
      );

      // 3. Play the correct move (e2e4) -> speaks praise + Coach explanation.
      final boardAfterWrong = tester.widget<ReviewBoard>(
        find.byKey(const Key('puzzle_board')),
      );
      boardAfterWrong.onMovePlayed?.call('e2e4');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        synth.synthesizedTexts.any(
          (t) => t.contains('Correct!') && t.contains('winning fork'),
        ),
        isTrue,
      );

      await cleanup(tester);
    });

    testWidgets('auto-speaks Coach explanation when solution is Revealed',
        (tester) async {
      await _seedBlunderPuzzle(db);
      await pumpLearning(tester);

      await tester
          .ensureVisible(find.byKey(const Key('puzzle_show_solution_button')));
      await tester.tap(find.byKey(const Key('puzzle_show_solution_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        synth.synthesizedTexts.any((t) => t.contains('winning fork')),
        isTrue,
      );

      await cleanup(tester);
    });

    testWidgets('does NOT auto-speak when autoSpeak is OFF or tab is inactive',
        (tester) async {
      await _seedBlunderPuzzle(db);

      // Case A: autoSpeak OFF
      voiceController.toggleAutoSpeak();
      expect(voiceController.state.autoSpeak, isFalse);
      await pumpLearning(tester, isActiveTab: true);

      await tester.ensureVisible(find.byKey(const Key('puzzle_hint_button')));
      await tester.tap(find.byKey(const Key('puzzle_hint_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(synth.synthesizedTexts, isEmpty);

      // Case B: autoSpeak ON but isActiveTab is false
      voiceController.toggleAutoSpeak();
      expect(voiceController.state.autoSpeak, isTrue);
      await pumpLearning(tester, isActiveTab: false);

      await tester
          .ensureVisible(find.byKey(const Key('puzzle_show_solution_button')));
      await tester.tap(find.byKey(const Key('puzzle_show_solution_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(synth.synthesizedTexts, isEmpty);

      await cleanup(tester);
    });
  });

  group('OpeningTrainerScreen auto-speak', () {
    late OpeningCatalog catalog;

    setUpAll(() {
      final jsonStr =
          File('lib/data/assets/opening_lines.json').readAsStringSync();
      catalog = OpeningCatalog.fromJsonString(jsonStr);
    });

    testWidgets(
        'auto-speaks each step idea in Learn mode and stops speech on dispose',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final synth = _FakeVoiceSynthesizer();
      final player = _FakeVoiceAudioPlayer();
      final voiceController = VoiceCoachController(
        voiceManager: _FakePiperVoiceManager(installed: true),
        synthesizer: synth,
        audioPlayer: player,
      );
      var dbClosed = false;
      addTearDown(() async {
        await player.dispose();
        if (!dbClosed) {
          await (db.executor as DelegatedDatabase).delegate.close();
        }
      });

      final course = catalog.courses.first;
      final line = course.lines.first;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            activeUsernameProvider.overrideWith((ref) => 'hikaru'),
            voiceCoachProvider.overrideWith((ref) => voiceController),
          ],
          child: MaterialApp(
            theme: ChessAnalyzerApp.buildDarkTheme(),
            home: OpeningTrainerScreen(
              course: course,
              initialMode: OpeningTrainerMode.learn,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Step 0 idea auto-spoken on entry, and Step 1 lookahead prefetched.
      expect(player.playCount, 1);
      expect(synth.synthesizedTexts.length, 2);
      expect(
        synth.synthesizedTexts[0],
        contains(line.steps[0].idea.substring(0, 12)),
      );
      expect(
        synth.synthesizedTexts[1],
        contains(line.steps[1].idea.substring(0, 12)),
      );

      // Step forward to Step 1 -> plays Step 1 from LRU cache & prefetches Step 2.
      await tester.ensureVisible(find.byKey(const Key('trainer_next_btn')));
      await tester.tap(find.byKey(const Key('trainer_next_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(player.playCount, 2);
      expect(synth.synthesizedTexts.length, 3);
      expect(
        synth.synthesizedTexts[2],
        contains(line.steps[2].idea.substring(0, 12)),
      );

      final stopCountBeforeDispose = player.stopCount;

      // Dispose screen -> stops voice coach playback.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 20));
      expect(player.stopCount, greaterThan(stopCountBeforeDispose));

      await db.close();
      dbClosed = true;
    });
  });
}
