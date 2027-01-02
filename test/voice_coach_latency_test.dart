import 'dart:async';
import 'dart:typed_data';

import 'package:chess_analyzer/domain/coach/piper_tts_service.dart';
import 'package:chess_analyzer/domain/coach/piper_voice_manager.dart';
import 'package:chess_analyzer/domain/coach/speech_sanitizer.dart';
import 'package:chess_analyzer/presentation/providers/voice_coach_provider.dart';
import 'package:flutter_test/flutter_test.dart';

const PiperVoicePaths _kFakePaths = PiperVoicePaths(
  voiceDir: '/tmp/piper_voices/vits-piper-en_US-hfc_female-medium',
  modelPath:
      '/tmp/piper_voices/vits-piper-en_US-hfc_female-medium/en_US-hfc_female-medium.onnx',
  tokensPath:
      '/tmp/piper_voices/vits-piper-en_US-hfc_female-medium/tokens.txt',
  dataDir:
      '/tmp/piper_voices/vits-piper-en_US-hfc_female-medium/espeak-ng-data',
);

class _FakeVoiceManager extends PiperVoiceManager {
  _FakeVoiceManager({this.installed = true});

  bool installed;

  @override
  Future<PiperVoicePaths?> getInstalledPaths() async {
    return installed ? _kFakePaths : null;
  }

  @override
  Future<PiperVoicePaths> downloadAndInstall({
    void Function(double progress)? onProgress,
    void Function()? onExtracting,
    bool Function()? isCancelled,
  }) async {
    onProgress?.call(0.5);
    onExtracting?.call();
    installed = true;
    return _kFakePaths;
  }

  @override
  Future<void> deleteVoice() async {
    installed = false;
  }
}

class _ControllableSynthesizer implements VoiceSynthesizer {
  int initCallCount = 0;
  bool throwOnInit = false;
  final List<String> synthesizedTexts = <String>[];
  final Map<String, Completer<Uint8List>> gates =
      <String, Completer<Uint8List>>{};

  static Uint8List wavForTag(int tag) {
    return encodePcm16Wav(
      Float32List.fromList(<double>[tag / 100.0, -tag / 100.0]),
      22050,
    );
  }

  @override
  Future<void> ensureInitialized(PiperVoicePaths paths) async {
    initCallCount++;
    if (throwOnInit) {
      throw StateError('Simulated prewarm failure');
    }
  }

  @override
  Future<Uint8List> synthesizeToWav(String text, {double speed = 1.0}) async {
    synthesizedTexts.add(text);
    final gate = gates[text];
    if (gate != null) {
      return gate.future;
    }
    return wavForTag(synthesizedTexts.length);
  }

  @override
  Future<void> dispose() async {}
}

class _ControllableAudioPlayer implements VoiceAudioPlayer {
  final StreamController<void> _completeController =
      StreamController<void>.broadcast();
  final List<Uint8List> playedBuffers = <Uint8List>[];
  int stopCount = 0;

  @override
  Stream<void> get onComplete => _completeController.stream;

  void emitComplete() {
    if (!_completeController.isClosed) {
      _completeController.add(null);
    }
  }

  @override
  Future<void> playWavBytes(Uint8List wavBytes) async {
    playedBuffers.add(wavBytes);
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

void main() {
  group('SpeechSanitizer.splitIntoSentences', () {
    test('returns empty list for blank input', () {
      expect(SpeechSanitizer.splitIntoSentences(''), isEmpty);
      expect(SpeechSanitizer.splitIntoSentences('   \n\t  '), isEmpty);
    });

    test('passes single sentence through as 1-element list', () {
      expect(
        SpeechSanitizer.splitIntoSentences(
          'Control the center and develop your knights quickly.',
        ),
        <String>['Control the center and develop your knights quickly.'],
      );
    });

    test('splits multi-sentence text while preserving punctuation', () {
      const text =
          'Control the center early. Can Black equalize easily? Develop your knights before castling!';
      expect(
        SpeechSanitizer.splitIntoSentences(text),
        <String>[
          'Control the center early.',
          'Can Black equalize easily?',
          'Develop your knights before castling!',
        ],
      );
    });

    test('merges tiny leading and trailing fragments (< 12 chars) with neighbor',
        () {
      expect(
        SpeechSanitizer.splitIntoSentences(
          'Correct! White missed a winning fork on e4.',
        ),
        <String>['Correct! White missed a winning fork on e4.'],
      );

      expect(
        SpeechSanitizer.splitIntoSentences(
          'Develop your knight to f3. Nice!',
        ),
        <String>['Develop your knight to f3. Nice!'],
      );

      expect(
        SpeechSanitizer.splitIntoSentences('Wait. Oh! Good.'),
        <String>['Wait. Oh! Good.'],
      );
    });
  });

  group('VoiceCoachController startup & post-download pre-warming', () {
    test('pre-warms synthesizer automatically on startup when installed',
        () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.status, VoiceCoachStatus.ready);
      expect(synth.initCallCount, greaterThanOrEqualTo(1));
    });

    test('swallows pre-warm errors without breaking startup ready state',
        () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer()..throwOnInit = true;
      final player = _ControllableAudioPlayer();

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.status, VoiceCoachStatus.ready);
      expect(synth.initCallCount, 1);
    });

    test('pre-warms synthesizer right after downloadVoice finishes', () async {
      final manager = _FakeVoiceManager(installed: false);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.status, VoiceCoachStatus.notDownloaded);
      expect(synth.initCallCount, 0);

      await controller.downloadVoice();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.status, VoiceCoachStatus.ready);
      expect(synth.initCallCount, 1);
    });
  });

  group('VoiceCoachController sentence pipelining', () {
    test(
        'plays sentence 0 while sentence 1 synthesizes in parallel, then chains cleanly to ready',
        () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      const sentence1 = 'Control the center with your pawns.';
      const sentence2 = 'Then develop both knights toward the middle.';
      final sentence2Gate = Completer<Uint8List>();
      synth.gates[sentence2] = sentence2Gate;

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Speak 2-sentence commentary: sentence 0 must start playing BEFORE sentence 1 completes.
      await controller.speak('$sentence1 $sentence2');
      expect(controller.state.status, VoiceCoachStatus.speaking);
      expect(player.playedBuffers.length, 1);
      // Sentence 1 synthesis was already kicked off in parallel!
      expect(synth.synthesizedTexts, <String>[sentence1, sentence2]);

      // Finish sentence 0 playback before sentence 1 synthesis resolves:
      // status MUST remain speaking (not prematurely reset to ready!).
      player.emitComplete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(controller.state.status, VoiceCoachStatus.speaking);
      expect(player.playedBuffers.length, 1);

      // Now sentence 1 synthesis finishes -> plays immediately!
      sentence2Gate.complete(_ControllableSynthesizer.wavForTag(2));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.status, VoiceCoachStatus.speaking);
      expect(player.playedBuffers.length, 2);

      // Final sentence completes -> transitions cleanly back to ready.
      player.emitComplete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(controller.state.status, VoiceCoachStatus.ready);
      expect(controller.state.activeText, isNull);
    });

    test('stop() mid-sentence-0 cancels sentence 1 cleanly', () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      const sentence1 = 'White missed a tactical shot on f7.';
      const sentence2 = 'The bishop sacrifice would win the queen.';
      final sentence2Gate = Completer<Uint8List>();
      synth.gates[sentence2] = sentence2Gate;

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));
      await controller.speak('$sentence1 $sentence2');
      expect(player.playedBuffers.length, 1);

      // User stops mid-sentence-0.
      await controller.stop();
      expect(controller.state.status, VoiceCoachStatus.ready);

      // Even after sentence 1 resolves and stale onComplete fires, sentence 1 must NEVER play.
      sentence2Gate.complete(_ControllableSynthesizer.wavForTag(9));
      player.emitComplete();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(player.playedBuffers.length, 1);
      expect(controller.state.status, VoiceCoachStatus.ready);
    });

    test('new speak() mid-sentence-0 cancels stale sentence 1 cleanly',
        () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      const oldSentence1 = 'Old commentary first sentence here.';
      const oldSentence2 = 'Old commentary second sentence should never play.';
      const newSentence = 'Brand new move commentary plays now.';
      final oldSentence2Gate = Completer<Uint8List>();
      synth.gates[oldSentence2] = oldSentence2Gate;

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));
      await controller.speak('$oldSentence1 $oldSentence2');
      expect(player.playedBuffers.length, 1);

      // Interrupt with a new speak() call.
      await controller.speak(newSentence);
      expect(player.playedBuffers.length, 2);
      expect(controller.state.activeText, newSentence);

      // Stale sentence 2 finishes synthesizing — must NEVER play.
      oldSentence2Gate.complete(_ControllableSynthesizer.wavForTag(42));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(player.playedBuffers.length, 2);
      expect(controller.state.activeText, newSentence);
    });
  });

  group('VoiceCoachController LRU cache, prefetch & in-flight deduplication',
      () {
    test('speaking the same sentence twice only synthesizes once', () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));

      const line = 'Castle kingside to keep your king safe.';
      await controller.speak(line);
      player.emitComplete();
      await Future<void>.delayed(const Duration(milliseconds: 10));

      await controller.speak(line);
      expect(synth.synthesizedTexts, <String>[line]);
      expect(player.playedBuffers.length, 2);
    });

    test(
        'prefetch populates cache without mutating status and speak hits cache with 0 extra synthesis',
        () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.status, VoiceCoachStatus.ready);

      const nextLine = 'Prepare a strong central push with d4.';
      controller.prefetch(nextLine);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Status remained ready and nothing played.
      expect(controller.state.status, VoiceCoachStatus.ready);
      expect(player.playedBuffers, isEmpty);
      expect(synth.synthesizedTexts, <String>[nextLine]);

      // Speaking nextLine now hits the LRU cache (0 additional synthesis calls).
      await controller.speak(nextLine);
      expect(controller.state.status, VoiceCoachStatus.speaking);
      expect(player.playedBuffers.length, 1);
      expect(synth.synthesizedTexts, <String>[nextLine]);
    });

    test(
        'speak() while prefetch() is still in flight awaits the single in-flight Future',
        () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      const nextLine = 'Develop the bishop to its most active diagonal.';
      final gate = Completer<Uint8List>();
      synth.gates[nextLine] = gate;

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));

      controller.prefetch(nextLine);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(synth.synthesizedTexts, <String>[nextLine]);

      // User taps Next while prefetch is still running!
      final speakFuture = controller.speak(nextLine);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      // Must NOT have triggered a duplicate synthesis!
      expect(synth.synthesizedTexts, <String>[nextLine]);

      gate.complete(_ControllableSynthesizer.wavForTag(7));
      await speakFuture;

      expect(synth.synthesizedTexts, <String>[nextLine]);
      expect(player.playedBuffers.length, 1);
      expect(controller.state.status, VoiceCoachStatus.speaking);
    });

    test('evicts least-recently-used entry when cache exceeds 32 entries',
        () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));

      String sentenceFor(int i) =>
          'Unique chess commentary sentence entry_${i}_end for move review.';

      // Populate 32 distinct entries: entry_0 .. entry_31.
      for (var i = 0; i < VoiceCoachController.maxWavCacheEntries; i++) {
        await controller.speak(sentenceFor(i));
        player.emitComplete();
        await Future<void>.delayed(Duration.zero);
      }
      expect(synth.synthesizedTexts.length, 32);

      // Touch entry_0 so it becomes most-recently-used (making entry_1 the LRU).
      await controller.speak(sentenceFor(0));
      player.emitComplete();
      await Future<void>.delayed(Duration.zero);
      expect(synth.synthesizedTexts.length, 32);

      // Insert entry_32 -> should evict entry_1 (NOT entry_0).
      await controller.speak(sentenceFor(32));
      player.emitComplete();
      await Future<void>.delayed(Duration.zero);
      expect(synth.synthesizedTexts.length, 33);

      // entry_0 is still cached (no new synthesis).
      await controller.speak(sentenceFor(0));
      player.emitComplete();
      await Future<void>.delayed(Duration.zero);
      expect(synth.synthesizedTexts.length, 33);

      // entry_1 was evicted -> requires re-synthesis.
      await controller.speak(sentenceFor(1));
      player.emitComplete();
      await Future<void>.delayed(Duration.zero);
      expect(synth.synthesizedTexts.length, 34);
    });

    test('deleteVoice clears the LRU cache', () async {
      final manager = _FakeVoiceManager(installed: true);
      final synth = _ControllableSynthesizer();
      final player = _ControllableAudioPlayer();

      final controller = VoiceCoachController(
        voiceManager: manager,
        synthesizer: synth,
        audioPlayer: player,
      );
      addTearDown(() async {
        controller.dispose();
        await player.dispose();
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));

      const line = 'Control the open file with your rook.';
      await controller.speak(line);
      player.emitComplete();
      await Future<void>.delayed(Duration.zero);
      expect(synth.synthesizedTexts.length, 1);

      await controller.deleteVoice();
      expect(controller.state.status, VoiceCoachStatus.notDownloaded);

      // Re-download and speak the same line -> must re-synthesize (cache cleared).
      await controller.downloadVoice();
      await controller.speak(line);
      expect(synth.synthesizedTexts.length, 2);
    });
  });
}
