import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/coach/piper_tts_backend.dart';
import '../../domain/coach/piper_tts_service.dart';
import '../../domain/coach/piper_voice_manager.dart';
import '../../domain/coach/speech_sanitizer.dart';
import 'app_providers.dart';

/// Lifecycle status of the offline Piper TTS Voice Coach.
enum VoiceCoachStatus {
  notDownloaded,
  downloading,
  extracting,
  ready,
  synthesizing,
  speaking,
  error,
}

/// Immutable UI state for the offline Piper TTS Voice Coach.
class VoiceCoachState {
  const VoiceCoachState({
    this.status = VoiceCoachStatus.notDownloaded,
    this.downloadProgress = 0.0,
    this.autoSpeak = true,
    this.errorMessage,
    this.activeText,
  });

  final VoiceCoachStatus status;
  final double downloadProgress;
  final bool autoSpeak;
  final String? errorMessage;
  final String? activeText;

  bool get isInstalled =>
      status == VoiceCoachStatus.ready ||
      status == VoiceCoachStatus.synthesizing ||
      status == VoiceCoachStatus.speaking;

  bool get isBusyDownload =>
      status == VoiceCoachStatus.downloading ||
      status == VoiceCoachStatus.extracting;

  bool get isActiveSpeech =>
      status == VoiceCoachStatus.synthesizing ||
      status == VoiceCoachStatus.speaking;

  VoiceCoachState copyWith({
    VoiceCoachStatus? status,
    double? downloadProgress,
    bool? autoSpeak,
    String? errorMessage,
    bool clearError = false,
    String? activeText,
    bool clearActiveText = false,
  }) {
    return VoiceCoachState(
      status: status ?? this.status,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      autoSpeak: autoSpeak ?? this.autoSpeak,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      activeText: clearActiveText ? null : (activeText ?? this.activeText),
    );
  }
}

/// Provides the Piper voice pack manager.
final piperVoiceManagerProvider = Provider<PiperVoiceManager>((ref) {
  return PiperVoiceManager();
});

/// Provides the platform offline voice synthesizer.
final voiceSynthesizerProvider = Provider<VoiceSynthesizer>((ref) {
  final synthesizer = createPlatformVoiceSynthesizer();
  ref.onDispose(() => unawaited(synthesizer.dispose()));
  return synthesizer;
});

/// Provides the platform audio player for synthesized WAV playback.
final voiceAudioPlayerProvider = Provider<VoiceAudioPlayer>((ref) {
  final player = createPlatformVoiceAudioPlayer();
  ref.onDispose(() => unawaited(player.dispose()));
  return player;
});

/// Manages downloading, synthesizing, playing, stopping, and removing the
/// offline Piper TTS Voice Coach (`en_US-hfc_female-medium`).
class VoiceCoachController extends StateNotifier<VoiceCoachState> {
  VoiceCoachController({
    required PiperVoiceManager voiceManager,
    required VoiceSynthesizer synthesizer,
    required VoiceAudioPlayer audioPlayer,
    AppDatabase? database,
  })  : _voiceManager = voiceManager,
        _synthesizer = synthesizer,
        _audioPlayer = audioPlayer,
        _database = database,
        super(const VoiceCoachState()) {
    _completeSub = _audioPlayer.onComplete.listen(_handlePlaybackComplete);
    unawaited(_checkInstalledOnStartup());
    unawaited(_loadAutoSpeakPreference());
  }

  /// SQLite `AppSettings` key persisting the user's Voice Coach auto-speak toggle.
  static const String autoSpeakSettingKey = 'voice_coach_auto_speak';

  /// Maximum number of synthesized sentence WAV clips kept in RAM.
  static const int maxWavCacheEntries = 32;

  final PiperVoiceManager _voiceManager;
  final VoiceSynthesizer _synthesizer;
  final VoiceAudioPlayer _audioPlayer;
  final AppDatabase? _database;

  StreamSubscription<void>? _completeSub;
  PiperVoicePaths? _installedPaths;
  bool _downloadCancelRequested = false;
  bool _autoSpeakUserModified = false;
  int _speechGeneration = 0;

  final LinkedHashMap<String, Uint8List> _wavCache =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Completer<Uint8List>> _inFlightSynth =
      <String, Completer<Uint8List>>{};
  bool _isPipeliningSpeech = false;
  Completer<void>? _activeChunkComplete;

  Future<void> _prewarmSynthesizer(PiperVoicePaths paths) async {
    try {
      await _synthesizer.ensureInitialized(paths);
    } catch (_) {
      // Best-effort background pre-warm; never break startup or download state.
    }
  }

  void _cancelPendingChunkCompleter() {
    _isPipeliningSpeech = false;
    final completer = _activeChunkComplete;
    _activeChunkComplete = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Uint8List? _getCachedWav(String sentence) {
    final existing = _wavCache.remove(sentence);
    if (existing != null) {
      _wavCache[sentence] = existing;
    }
    return existing;
  }

  void _putCachedWav(String sentence, Uint8List wavBytes) {
    if (wavBytes.isEmpty) return;
    _wavCache.remove(sentence);
    _wavCache[sentence] = wavBytes;
    while (_wavCache.length > maxWavCacheEntries) {
      _wavCache.remove(_wavCache.keys.first);
    }
  }

  Future<Uint8List> _getOrSynthesizeSentence(
    PiperVoicePaths paths,
    String sentence,
  ) {
    final cached = _getCachedWav(sentence);
    if (cached != null) {
      return Future<Uint8List>.value(cached);
    }

    final inFlight = _inFlightSynth[sentence];
    if (inFlight != null) {
      return inFlight.future;
    }

    final completer = Completer<Uint8List>();
    _inFlightSynth[sentence] = completer;
    unawaited(_synthesizeIntoCompleter(paths, sentence, completer));
    return completer.future;
  }

  Future<void> _synthesizeIntoCompleter(
    PiperVoicePaths paths,
    String sentence,
    Completer<Uint8List> completer,
  ) async {
    try {
      await _synthesizer.ensureInitialized(paths);
      final wavBytes = await _synthesizer.synthesizeToWav(sentence);
      if (mounted && _installedPaths != null && wavBytes.isNotEmpty) {
        _putCachedWav(sentence, wavBytes);
      }
      if (!completer.isCompleted) {
        completer.complete(wavBytes);
      }
    } catch (e, st) {
      if (!completer.isCompleted) {
        completer.completeError(e, st);
      }
    } finally {
      if (identical(_inFlightSynth[sentence], completer)) {
        _inFlightSynth.remove(sentence);
      }
    }
  }

  Future<void> _loadAutoSpeakPreference() async {
    final db = _database;
    if (db == null) return;
    try {
      final raw = await db.getSetting(autoSpeakSettingKey);
      if (!mounted || _autoSpeakUserModified || raw == null) return;
      final normalized = raw.trim().toLowerCase();
      if (normalized == 'false' || normalized == '0') {
        if (state.autoSpeak) {
          state = state.copyWith(autoSpeak: false);
        }
      } else if (normalized == 'true' || normalized == '1') {
        if (!state.autoSpeak) {
          state = state.copyWith(autoSpeak: true);
        }
      }
    } catch (_) {
      // Keep default autoSpeak (true) if settings lookup fails.
    }
  }

  Future<void> _checkInstalledOnStartup() async {
    try {
      final paths = await _voiceManager.getInstalledPaths();
      if (!mounted) return;
      if (paths != null) {
        _installedPaths = paths;
        if (state.status == VoiceCoachStatus.notDownloaded) {
          state = state.copyWith(
            status: VoiceCoachStatus.ready,
            downloadProgress: 1.0,
            clearError: true,
          );
        }
        unawaited(_prewarmSynthesizer(paths));
      }
    } catch (_) {
      // Keep default notDownloaded state if storage probe fails (e.g. in tests).
    }
  }

  void _handlePlaybackComplete(void _) {
    if (!mounted) return;
    final chunkCompleter = _activeChunkComplete;
    if (chunkCompleter != null && !chunkCompleter.isCompleted) {
      _activeChunkComplete = null;
      chunkCompleter.complete();
      return;
    }
    if (_isPipeliningSpeech) {
      return;
    }
    if (state.status == VoiceCoachStatus.speaking) {
      state = state.copyWith(
        status: _installedPaths != null
            ? VoiceCoachStatus.ready
            : VoiceCoachStatus.notDownloaded,
        clearActiveText: true,
      );
    }
  }

  /// Downloads and extracts the `en_US-hfc_female-medium` voice pack with live
  /// progress updates.
  Future<void> downloadVoice() async {
    if (state.isBusyDownload) return;
    _downloadCancelRequested = false;
    state = state.copyWith(
      status: VoiceCoachStatus.downloading,
      downloadProgress: 0.0,
      clearError: true,
      clearActiveText: true,
    );

    try {
      final paths = await _voiceManager.downloadAndInstall(
        onProgress: (progress) {
          if (!mounted || _downloadCancelRequested) return;
          state = state.copyWith(
            status: VoiceCoachStatus.downloading,
            downloadProgress: progress,
          );
        },
        onExtracting: () {
          if (!mounted || _downloadCancelRequested) return;
          state = state.copyWith(
            status: VoiceCoachStatus.extracting,
            downloadProgress: 1.0,
          );
        },
        isCancelled: () => _downloadCancelRequested || !mounted,
      );

      if (!mounted || _downloadCancelRequested) return;
      _installedPaths = paths;
      state = state.copyWith(
        status: VoiceCoachStatus.ready,
        downloadProgress: 1.0,
        clearError: true,
      );
      unawaited(_prewarmSynthesizer(paths));
    } on VoiceDownloadCancelledException {
      if (!mounted) return;
      state = state.copyWith(
        status: _installedPaths != null
            ? VoiceCoachStatus.ready
            : VoiceCoachStatus.notDownloaded,
        downloadProgress: _installedPaths != null ? 1.0 : 0.0,
        clearError: true,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        status: VoiceCoachStatus.error,
        downloadProgress: 0.0,
        errorMessage: 'Voice download failed: $e',
      );
    }
  }

  /// Cancels an active voice pack download.
  void cancelDownload() {
    if (!state.isBusyDownload) return;
    _downloadCancelRequested = true;
    state = state.copyWith(
      status: _installedPaths != null
          ? VoiceCoachStatus.ready
          : VoiceCoachStatus.notDownloaded,
      downloadProgress: _installedPaths != null ? 1.0 : 0.0,
      clearError: true,
    );
  }

  /// Quietly pre-synthesizes the opening sentence of [rawText] into the
  /// in-memory LRU cache without mutating UI status or interrupting speech.
  void prefetch(String rawText) {
    if (!mounted ||
        !state.autoSpeak ||
        !state.isInstalled ||
        state.isBusyDownload) {
      return;
    }
    final paths = _installedPaths;
    if (paths == null) return;

    final sanitized = SpeechSanitizer.sanitizeForSpeech(rawText);
    if (sanitized.isEmpty) return;

    final sentences = SpeechSanitizer.splitIntoSentences(sanitized);
    if (sentences.isEmpty) return;

    final firstSentence = sentences.first;
    if (_wavCache.containsKey(firstSentence) ||
        _inFlightSynth.containsKey(firstSentence)) {
      return;
    }

    unawaited(_runPrefetch(paths, firstSentence));
  }

  Future<void> _runPrefetch(PiperVoicePaths paths, String sentence) async {
    try {
      await _getOrSynthesizeSentence(paths, sentence);
    } catch (_) {
      // Best-effort lookahead; never interrupt speech or surface errors.
    }
  }

  /// Sanitizes [rawText], synthesizes it off the UI thread with Piper TTS
  /// using sentence-level pipelining & LRU caching, and plays the audio.
  ///
  /// - If the voice pack is not downloaded, returns cleanly without error.
  /// - When [toggleIfSame] is `true` (default, manual tap), calling [speak]
  ///   again with the same sanitized text toggles playback off.
  /// - When [toggleIfSame] is `false` (auto-speak), calling [speak] with the
  ///   same sanitized text while already active returns without toggling off.
  Future<void> speak(String rawText, {bool toggleIfSame = true}) async {
    final sanitized = SpeechSanitizer.sanitizeForSpeech(rawText);
    if (sanitized.isEmpty) return;

    if (state.isBusyDownload) return;

    // Ensure we know whether the voice is installed if startup check is still racing.
    _installedPaths ??= await _voiceManager.getInstalledPaths();
    if (!mounted) return;

    final paths = _installedPaths;
    if (paths == null) {
      if (state.status != VoiceCoachStatus.notDownloaded &&
          state.status != VoiceCoachStatus.error) {
        state = state.copyWith(
          status: VoiceCoachStatus.notDownloaded,
          clearActiveText: true,
        );
      }
      return;
    }

    // Handle repeated speak calls for the exact same sanitized text.
    if (state.isActiveSpeech && state.activeText == sanitized) {
      if (toggleIfSame) {
        await stop();
      }
      return;
    }

    final sentences = SpeechSanitizer.splitIntoSentences(sanitized);
    if (sentences.isEmpty) return;

    final wasActiveSpeech = state.isActiveSpeech;
    final generation = ++_speechGeneration;
    _cancelPendingChunkCompleter();

    if (wasActiveSpeech) {
      try {
        await _audioPlayer.stop();
      } catch (_) {
        // Ignore stop errors before starting new speech.
      }
    }

    if (!mounted || generation != _speechGeneration) return;
    state = state.copyWith(
      status: VoiceCoachStatus.synthesizing,
      activeText: sanitized,
      clearError: true,
    );

    try {
      final firstWav = await _getOrSynthesizeSentence(paths, sentences.first);
      if (!mounted || generation != _speechGeneration) return;

      if (sentences.length == 1) {
        if (firstWav.isEmpty) {
          state = state.copyWith(
            status: VoiceCoachStatus.ready,
            clearActiveText: true,
          );
          return;
        }

        _isPipeliningSpeech = false;
        state = state.copyWith(
          status: VoiceCoachStatus.speaking,
          activeText: sanitized,
          clearError: true,
        );
        await _audioPlayer.playWavBytes(firstWav);
        return;
      }

      // Multi-sentence pipelining: kick off sentence 1 while sentence 0 plays.
      final nextWavFuture = _getOrSynthesizeSentence(paths, sentences[1]);
      unawaited(nextWavFuture.then<void>((_) {}, onError: (_) {}));

      final firstChunkDone = Completer<void>();
      if (firstWav.isEmpty) {
        firstChunkDone.complete();
      } else {
        _activeChunkComplete = firstChunkDone;
        _isPipeliningSpeech = true;
        state = state.copyWith(
          status: VoiceCoachStatus.speaking,
          activeText: sanitized,
          clearError: true,
        );
        await _audioPlayer.playWavBytes(firstWav);
        if (!mounted || generation != _speechGeneration) {
          _cancelPendingChunkCompleter();
          return;
        }
      }

      unawaited(
        _continueSentencePipeline(
          paths: paths,
          sanitizedText: sanitized,
          sentences: sentences,
          generation: generation,
          firstChunkDone: firstChunkDone,
          secondSentenceFuture: nextWavFuture,
        ),
      );
    } catch (e) {
      _cancelPendingChunkCompleter();
      if (!mounted || generation != _speechGeneration) return;
      state = state.copyWith(
        status: VoiceCoachStatus.error,
        errorMessage: 'Voice synthesis failed: $e',
        clearActiveText: true,
      );
    }
  }

  Future<void> _continueSentencePipeline({
    required PiperVoicePaths paths,
    required String sanitizedText,
    required List<String> sentences,
    required int generation,
    required Completer<void> firstChunkDone,
    required Future<Uint8List> secondSentenceFuture,
  }) async {
    var currentChunkDone = firstChunkDone;
    var nextWavFuture = secondSentenceFuture;

    try {
      for (var i = 1; i < sentences.length; i++) {
        await currentChunkDone.future;
        if (!mounted || generation != _speechGeneration) return;

        final wavBytes = await nextWavFuture;
        if (!mounted || generation != _speechGeneration) return;

        final hasMore = i + 1 < sentences.length;
        if (hasMore) {
          nextWavFuture = _getOrSynthesizeSentence(paths, sentences[i + 1]);
          unawaited(nextWavFuture.then<void>((_) {}, onError: (_) {}));
        }

        if (wavBytes.isEmpty) {
          if (!hasMore) {
            _isPipeliningSpeech = false;
            state = state.copyWith(
              status: VoiceCoachStatus.ready,
              clearActiveText: true,
            );
            return;
          }
          currentChunkDone = Completer<void>()..complete();
          continue;
        }

        if (hasMore) {
          currentChunkDone = Completer<void>();
          _activeChunkComplete = currentChunkDone;
          _isPipeliningSpeech = true;
        } else {
          _activeChunkComplete = null;
          _isPipeliningSpeech = false;
        }

        if (state.status != VoiceCoachStatus.speaking) {
          state = state.copyWith(
            status: VoiceCoachStatus.speaking,
            activeText: sanitizedText,
            clearError: true,
          );
        }

        await _audioPlayer.playWavBytes(wavBytes);
        if (!mounted || generation != _speechGeneration) return;
      }
    } catch (e) {
      _cancelPendingChunkCompleter();
      if (!mounted || generation != _speechGeneration) return;
      state = state.copyWith(
        status: VoiceCoachStatus.error,
        errorMessage: 'Voice synthesis failed: $e',
        clearActiveText: true,
      );
    }
  }

  /// Stops audio playback immediately and cancels any in-flight synthesis.
  Future<void> stop() async {
    _speechGeneration++;
    _cancelPendingChunkCompleter();
    try {
      await _audioPlayer.stop();
    } catch (_) {
      // Best-effort stop.
    }
    if (!mounted) return;
    if (state.isActiveSpeech) {
      state = state.copyWith(
        status: _installedPaths != null
            ? VoiceCoachStatus.ready
            : VoiceCoachStatus.notDownloaded,
        clearActiveText: true,
      );
    }
  }

  /// Toggles automatic speech for Coach comments in Game Review & Learning
  /// and persists the preference in SQLite `AppSettings`.
  void toggleAutoSpeak() {
    if (!mounted) return;
    _autoSpeakUserModified = true;
    final next = !state.autoSpeak;
    state = state.copyWith(autoSpeak: next);
    if (!next && state.isActiveSpeech) {
      unawaited(stop());
    }
    final db = _database;
    if (db != null) {
      unawaited(
        db
            .setSetting(autoSpeakSettingKey, next ? 'true' : 'false')
            .catchError((_) {}),
      );
    }
  }

  /// Stops audio, disposes the synthesizer, deletes local voice pack files,
  /// and resets state to [VoiceCoachStatus.notDownloaded].
  Future<void> deleteVoice() async {
    _speechGeneration++;
    _downloadCancelRequested = true;
    _cancelPendingChunkCompleter();
    _wavCache.clear();
    _inFlightSynth.clear();
    try {
      await _audioPlayer.stop();
    } catch (_) {
      // Best-effort stop.
    }
    try {
      await _synthesizer.dispose();
    } catch (_) {
      // Best-effort native free.
    }
    try {
      await _voiceManager.deleteVoice();
    } catch (_) {
      // Best-effort file cleanup.
    }
    _installedPaths = null;
    if (!mounted) return;
    state = state.copyWith(
      status: VoiceCoachStatus.notDownloaded,
      downloadProgress: 0.0,
      clearError: true,
      clearActiveText: true,
    );
  }

  @override
  void dispose() {
    _speechGeneration++;
    _downloadCancelRequested = true;
    _cancelPendingChunkCompleter();
    _wavCache.clear();
    _inFlightSynth.clear();
    unawaited(_completeSub?.cancel());
    _completeSub = null;
    unawaited(_audioPlayer.stop());
    super.dispose();
  }
}

/// Primary Riverpod provider for the offline Piper TTS Voice Coach.
final voiceCoachProvider =
    StateNotifierProvider<VoiceCoachController, VoiceCoachState>((ref) {
  return VoiceCoachController(
    voiceManager: ref.watch(piperVoiceManagerProvider),
    synthesizer: ref.watch(voiceSynthesizerProvider),
    audioPlayer: ref.watch(voiceAudioPlayerProvider),
    database: ref.watch(appDatabaseProvider),
  );
});
