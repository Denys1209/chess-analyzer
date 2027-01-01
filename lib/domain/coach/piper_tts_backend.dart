import 'piper_tts_backend_native.dart'
    if (dart.library.html) 'piper_tts_backend_web.dart';
import 'piper_tts_service.dart';

/// Creates the platform-appropriate [VoiceSynthesizer] instance.
///
/// On native platforms (Android/iOS/Desktop), returns [SherpaPiperSynthesizer]
/// backed by a long-lived background `Isolate`. On Web, returns an unsupported
/// stub so web builds compile cleanly.
VoiceSynthesizer createPlatformVoiceSynthesizer() =>
    createBackendVoiceSynthesizer();

/// Creates the platform-appropriate [VoiceAudioPlayer] instance.
VoiceAudioPlayer createPlatformVoiceAudioPlayer() =>
    createBackendVoiceAudioPlayer();
