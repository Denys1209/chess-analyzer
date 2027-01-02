import 'dart:async';
import 'dart:typed_data';

import 'package:chess_analyzer/domain/coach/piper_tts_service.dart';
import 'package:chess_analyzer/domain/coach/piper_voice_manager.dart';
import 'package:chess_analyzer/presentation/providers/voice_coach_provider.dart';
import 'package:flutter_test/flutter_test.dart';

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
  _FakePiperVoiceManager({this.installed = false});

  bool installed;
  bool failDownload = false;
  bool deleteCalled = false;
  Completer<void>? downloadGate;

  @override
  Future<PiperVoicePaths?> getInstalledPaths() async {
    return installed ? _kFakeVoicePaths : null;
  }

  @override
  Future<PiperVoicePaths> downloadAndInstall({
    void Function(double progress)? onProgress,
    void Function()? onExtracting,
    bool Function()? isCancelled,
  }) async {
    onProgress?.call(0.25);
    if (downloadGate != null) {
      await downloadGate!.future;
    }
    if (isCancelled?.call() == true) {
      throw const VoiceDownloadCancelledException();
    }
    if (failDownload) {
      throw const PiperVoiceException('Network unreachable');
    }
    onProgress?.call(0.75);
    onExtracting?.call();
    installed = true;
    return _kFakeVoicePaths;
  }

  @override
  Future<void> deleteVoice() async {
    deleteCalled = true;
    installed = false;
  }
}

class _FakeVoiceSynthesizer implements VoiceSynthesizer {
  bool initialized = false;
  bool disposed = false;
  bool failSynthesis = false;
  final List<String> synthesizedTexts = <String>[];
  Completer<Uint8List>? synthesisGate;

  @override
  Future<void> ensureInitialized(PiperVoicePaths paths) async {
    initialized = true;
  }

  @override
  Future<Uint8List> synthesizeToWav(String text, {double speed = 1.0}) async {
    synthesizedTexts.add(text);
    if (failSynthesis) {
      throw Exception('ONNX runtime error');
    }
    if (synthesisGate != null) {
      return synthesisGate!.future;
    }
    return encodePcm16Wav(Float32List.fromList(<double>[0.1, -0.1]), 22050);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    initialized = false;
  }
}

class _FakeVoiceAudioPlayer implements VoiceAudioPlayer {
  final StreamController<void> _completeController =
      StreamController<void>.broadcast();
  int playCount = 0;
  int stopCount = 0;
  bool disposed = false;

  @override
  Stream<void> get onComplete => _completeController.stream;

  void emitComplete() {
    _completeController.add(null);
  }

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
    disposed = true;
    await _completeController.close();
  }
}

void main() {
  group('VoiceCoachController', () {
    test('detects pre-installed voice on startup', () async {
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
      expect(controller.state.status, VoiceCoachStatus.ready);
      expect(controller.state.downloadProgress, 1.0);
    });

    test('downloadVoice reports progress, extracting, and ready', () async {
      final manager = _FakePiperVoiceManager(installed: false);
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

      final statuses = <VoiceCoachStatus>[];
      final removeListener = controller.addListener((s) {
        statuses.add(s.status);
      });
      addTearDown(removeListener);

      await controller.downloadVoice();

      expect(statuses, contains(VoiceCoachStatus.downloading));
      expect(statuses, contains(VoiceCoachStatus.extracting));
      expect(controller.state.status, VoiceCoachStatus.ready);
      expect(controller.state.downloadProgress, 1.0);
    });

    test('cancelDownload aborts active download cleanly', () async {
      final manager = _FakePiperVoiceManager(installed: false)
        ..downloadGate = Completer<void>();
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

      final downloadFuture = controller.downloadVoice();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.status, VoiceCoachStatus.downloading);

      controller.cancelDownload();
      manager.downloadGate!.complete();
      await downloadFuture;

      expect(controller.state.status, VoiceCoachStatus.notDownloaded);
      expect(controller.state.errorMessage, isNull);
    });

    test('speak synthesizes, plays, toggles off on same text, and returns to ready on complete', () async {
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
      await controller.speak('?? Knight takes on f7 ★');

      expect(synth.initialized, isTrue);
      expect(synth.synthesizedTexts, <String>['Knight takes on f7']);
      expect(player.playCount, 1);
      expect(controller.state.status, VoiceCoachStatus.speaking);
      expect(controller.state.activeText, 'Knight takes on f7');

      // Speaking the exact same text again stops playback.
      await controller.speak('?? Knight takes on f7 ★');
      expect(controller.state.status, VoiceCoachStatus.ready);
      expect(controller.state.activeText, isNull);

      // Speak again and finish naturally via player.onComplete.
      await controller.speak('Rook takes on d8.');
      expect(controller.state.status, VoiceCoachStatus.speaking);
      player.emitComplete();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.status, VoiceCoachStatus.ready);
    });

    test('speak returns cleanly when voice is not downloaded', () async {
      final manager = _FakePiperVoiceManager(installed: false);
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

      await controller.speak('Good developing move.');
      expect(synth.synthesizedTexts, isEmpty);
      expect(player.playCount, 0);
      expect(controller.state.status, VoiceCoachStatus.notDownloaded);
    });

    test('toggleAutoSpeak and deleteVoice reset state and clean resources', () async {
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
      expect(controller.state.autoSpeak, isTrue);
      controller.toggleAutoSpeak();
      expect(controller.state.autoSpeak, isFalse);
      controller.toggleAutoSpeak();
      expect(controller.state.autoSpeak, isTrue);

      await controller.speak('Great move.');
      await controller.deleteVoice();

      expect(manager.deleteCalled, isTrue);
      expect(synth.disposed, isTrue);
      expect(controller.state.status, VoiceCoachStatus.notDownloaded);
      expect(controller.state.activeText, isNull);
    });

    test('handles download and synthesis errors gracefully', () async {
      final manager = _FakePiperVoiceManager(installed: false)
        ..failDownload = true;
      final synth = _FakeVoiceSynthesizer()..failSynthesis = true;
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

      await controller.downloadVoice();
      expect(controller.state.status, VoiceCoachStatus.error);
      expect(controller.state.errorMessage, contains('Network unreachable'));

      manager.failDownload = false;
      await controller.downloadVoice();
      expect(controller.state.status, VoiceCoachStatus.ready);

      await controller.speak('Watch out for the fork.');
      expect(controller.state.status, VoiceCoachStatus.error);
      expect(controller.state.errorMessage, contains('ONNX runtime error'));
    });
  });
}
