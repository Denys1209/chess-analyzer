import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import 'piper_tts_service.dart';
import 'piper_voice_manager.dart';

/// Creates the web stub [VoiceSynthesizer].
VoiceSynthesizer createBackendVoiceSynthesizer() => _WebUnsupportedSynthesizer();

/// Creates the web [VoiceAudioPlayer] using `BytesSource`.
VoiceAudioPlayer createBackendVoiceAudioPlayer() => _WebVoiceAudioPlayer();

class _WebUnsupportedSynthesizer implements VoiceSynthesizer {
  @override
  Future<void> ensureInitialized(PiperVoicePaths paths) async {
    throw UnsupportedError('Offline Piper TTS is not supported on Web.');
  }

  @override
  Future<Uint8List> synthesizeToWav(String text, {double speed = 1.0}) async {
    throw UnsupportedError('Offline Piper TTS is not supported on Web.');
  }

  @override
  Future<void> dispose() async {}
}

class _WebVoiceAudioPlayer implements VoiceAudioPlayer {
  _WebVoiceAudioPlayer();

  AudioPlayer? _player;
  final StreamController<void> _completeController =
      StreamController<void>.broadcast();
  StreamSubscription<void>? _completeSub;

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final created = AudioPlayer();
    _player = created;
    _completeSub = created.onPlayerComplete.listen((_) {
      if (!_completeController.isClosed) {
        _completeController.add(null);
      }
    });
    return created;
  }

  @override
  Stream<void> get onComplete => _completeController.stream;

  @override
  Future<void> playWavBytes(Uint8List wavBytes) async {
    final player = _ensurePlayer();
    await player.stop();
    await player.play(BytesSource(wavBytes));
  }

  @override
  Future<void> stop() async {
    final player = _player;
    if (player == null) return;
    await player.stop();
  }

  @override
  Future<void> dispose() async {
    await _completeSub?.cancel();
    _completeSub = null;
    final player = _player;
    _player = null;
    if (player != null) {
      await player.dispose();
    }
    await _completeController.close();
  }
}
