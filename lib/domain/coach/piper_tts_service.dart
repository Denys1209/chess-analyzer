import 'dart:async';
import 'dart:typed_data';

import 'piper_voice_manager.dart';

/// Encodes mono floating-point audio samples in `[-1.0, 1.0]` into a standard
/// 16-bit signed PCM RIFF WAVE byte buffer.
Uint8List encodePcm16Wav(Float32List samples, int sampleRate) {
  const numChannels = 1;
  const bitsPerSample = 16;
  const bytesPerSample = bitsPerSample ~/ 8;
  final dataSize = samples.length * bytesPerSample;
  final byteRate = sampleRate * numChannels * bytesPerSample;
  const blockAlign = numChannels * bytesPerSample;
  final totalSize = 44 + dataSize;

  final bytes = Uint8List(totalSize);
  final view = ByteData.view(bytes.buffer);

  // RIFF chunk descriptor
  bytes.setRange(0, 4, const <int>[0x52, 0x49, 0x46, 0x46]); // 'RIFF'
  view.setUint32(4, 36 + dataSize, Endian.little);
  bytes.setRange(8, 12, const <int>[0x57, 0x41, 0x56, 0x45]); // 'WAVE'

  // fmt sub-chunk
  bytes.setRange(12, 16, const <int>[0x66, 0x6D, 0x74, 0x20]); // 'fmt '
  view.setUint32(16, 16, Endian.little); // Subchunk1Size (16 for PCM)
  view.setUint16(20, 1, Endian.little); // AudioFormat (1 = PCM)
  view.setUint16(22, numChannels, Endian.little);
  view.setUint32(24, sampleRate, Endian.little);
  view.setUint32(28, byteRate, Endian.little);
  view.setUint16(32, blockAlign, Endian.little);
  view.setUint16(34, bitsPerSample, Endian.little);

  // data sub-chunk
  bytes.setRange(36, 40, const <int>[0x64, 0x61, 0x74, 0x61]); // 'data'
  view.setUint32(40, dataSize, Endian.little);

  // Convert Float32 [-1.0, 1.0] -> Int16 little-endian
  var offset = 44;
  for (var i = 0; i < samples.length; i++) {
    final s = samples[i].clamp(-1.0, 1.0);
    final int16 = (s * 32767.0).round().clamp(-32768, 32767);
    view.setInt16(offset, int16, Endian.little);
    offset += 2;
  }

  return bytes;
}

/// Abstract offline voice synthesizer interface so unit and widget tests can
/// run without loading native `sherpa_onnx` libraries.
abstract class VoiceSynthesizer {
  /// Ensures the underlying TTS model at [paths] is initialized.
  Future<void> ensureInitialized(PiperVoicePaths paths);

  /// Synthesizes [text] into 16-bit PCM WAV bytes off the UI thread.
  Future<Uint8List> synthesizeToWav(String text, {double speed = 1.0});

  /// Releases native TTS resources and terminates any background worker.
  Future<void> dispose();
}

/// Abstract audio playback interface for synthesized WAV bytes so tests can
/// verify playback and cancellation without platform audio channels.
abstract class VoiceAudioPlayer {
  /// Fires whenever audio playback finishes naturally.
  Stream<void> get onComplete;

  /// Plays the given WAV [wavBytes], replacing any currently playing audio.
  Future<void> playWavBytes(Uint8List wavBytes);

  /// Stops audio playback immediately.
  Future<void> stop();

  /// Releases underlying audio player resources.
  Future<void> dispose();
}
