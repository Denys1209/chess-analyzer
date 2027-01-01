import 'dart:typed_data';

import 'package:chess_analyzer/domain/coach/piper_tts_service.dart';
import 'package:chess_analyzer/domain/coach/speech_sanitizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SpeechSanitizer.sanitizeForSpeech', () {
    test('strips chess classification and UI symbols', () {
      const raw =
          '?? Blunder! ★ Best was knight takes on f7 ✓ (▼ 2.4 → ▲ 0.3) • ✕ ?! !!';
      final cleaned = SpeechSanitizer.sanitizeForSpeech(raw);
      expect(cleaned, isNot(contains('??')));
      expect(cleaned, isNot(contains('?!')));
      expect(cleaned, isNot(contains('!!')));
      expect(cleaned, isNot(contains('✕')));
      expect(cleaned, isNot(contains('★')));
      expect(cleaned, isNot(contains('✓')));
      expect(cleaned, isNot(contains('▼')));
      expect(cleaned, isNot(contains('▲')));
      expect(cleaned, isNot(contains('→')));
      expect(cleaned, isNot(contains('•')));
      expect(cleaned, contains('Blunder!'));
      expect(cleaned, contains('knight takes on f7'));
    });

    test('preserves natural humanized English prose cleanly', () {
      const prose =
          'Your knight takes on f7, winning a pawn and forking the king and rook.';
      expect(SpeechSanitizer.sanitizeForSpeech(prose), prose);
    });

    test('expands standalone SAN and castling moves gently', () {
      final result = SpeechSanitizer.sanitizeForSpeech(
        '14... Nf3+ was much stronger than O-O or Qxd5#.',
      );
      expect(result, contains('knight to f3, check'));
      expect(result, contains('castles kingside'));
      expect(result, contains('queen takes on d5, checkmate'));
      expect(result, isNot(contains('14...')));
    });

    test('returns empty string when nothing speakable remains', () {
      expect(SpeechSanitizer.sanitizeForSpeech(''), '');
      expect(SpeechSanitizer.sanitizeForSpeech('   '), '');
      expect(SpeechSanitizer.sanitizeForSpeech('?? ★ ✓ ▼ ▲ → • ()'), '');
    });
  });

  group('encodePcm16Wav', () {
    test('writes valid 44-byte RIFF WAVE PCM16 header and clamped samples', () {
      final samples = Float32List.fromList(<double>[-1.5, -1.0, 0.0, 0.5, 1.5]);
      const sampleRate = 22050;

      final wav = encodePcm16Wav(samples, sampleRate);
      expect(wav.length, 44 + samples.length * 2);

      // Verify ASCII headers: RIFF, WAVE, fmt , data
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(wav.sublist(12, 16)), 'fmt ');
      expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');

      final view = ByteData.view(wav.buffer);
      expect(view.getUint32(4, Endian.little), 36 + samples.length * 2);
      expect(view.getUint32(16, Endian.little), 16); // PCM fmt chunk size
      expect(view.getUint16(20, Endian.little), 1); // PCM format
      expect(view.getUint16(22, Endian.little), 1); // mono
      expect(view.getUint32(24, Endian.little), sampleRate);
      expect(view.getUint32(28, Endian.little), sampleRate * 2);
      expect(view.getUint16(32, Endian.little), 2); // block align
      expect(view.getUint16(34, Endian.little), 16); // bits per sample
      expect(view.getUint32(40, Endian.little), samples.length * 2);

      // Verify clamped Int16 sample values
      expect(view.getInt16(44, Endian.little), -32767);
      expect(view.getInt16(46, Endian.little), -32767);
      expect(view.getInt16(48, Endian.little), 0);
      expect(view.getInt16(50, Endian.little), (0.5 * 32767).round());
      expect(view.getInt16(52, Endian.little), 32767);
    });
  });
}
