import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import 'piper_tts_service.dart';
import 'piper_voice_manager.dart';

/// Creates the native [SherpaPiperSynthesizer] backed by a dedicated
/// background `Isolate`.
VoiceSynthesizer createBackendVoiceSynthesizer() => SherpaPiperSynthesizer();

/// Creates the native [AudioPlayersVoicePlayer] backed by `audioplayers`.
VoiceAudioPlayer createBackendVoiceAudioPlayer() => AudioPlayersVoicePlayer();

/// Long-lived background `Isolate` Piper TTS synthesizer powered by
/// `sherpa_onnx`.
///
/// Loads `OfflineTts` once per session inside the worker isolate so every
/// [synthesizeToWav] call runs completely off the UI thread.
class SherpaPiperSynthesizer implements VoiceSynthesizer {
  Isolate? _isolate;
  ReceivePort? _receivePort;
  StreamSubscription<dynamic>? _portSub;
  SendPort? _workerSendPort;
  PiperVoicePaths? _initializedPaths;

  int _nextRequestId = 1;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  Future<void>? _initInFlight;

  @override
  Future<void> ensureInitialized(PiperVoicePaths paths) async {
    if (_workerSendPort != null && _initializedPaths == paths) {
      return;
    }
    if (_initInFlight != null) {
      await _initInFlight;
      if (_workerSendPort != null && _initializedPaths == paths) {
        return;
      }
    }

    final initFuture = _initializeInternal(paths);
    _initInFlight = initFuture;
    try {
      await initFuture;
    } finally {
      if (identical(_initInFlight, initFuture)) {
        _initInFlight = null;
      }
    }
  }

  Future<void> _initializeInternal(PiperVoicePaths paths) async {
    if (_isolate != null && _initializedPaths != paths) {
      await dispose();
    }

    final readyCompleter = Completer<SendPort>();
    final receivePort = ReceivePort();
    _receivePort = receivePort;

    _portSub = receivePort.listen((dynamic message) {
      if (message is SendPort) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete(message);
        }
        return;
      }
      if (message is Map<String, Object?>) {
        final id = message['id'] as int?;
        if (id == null) return;
        final completer = _pending.remove(id);
        if (completer == null || completer.isCompleted) return;
        final error = message['error'] as String?;
        if (error != null) {
          completer.completeError(Exception(error));
        } else {
          completer.complete(message['result']);
        }
      }
    });

    _isolate = await Isolate.spawn<SendPort>(
      _piperWorkerEntry,
      receivePort.sendPort,
      debugName: 'piper_tts_worker',
    );

    _workerSendPort = await readyCompleter.future;

    await _sendRequest(<String, Object?>{
      'cmd': 'init',
      'modelPath': paths.modelPath,
      'tokensPath': paths.tokensPath,
      'dataDir': paths.dataDir,
    });
    _initializedPaths = paths;
  }

  @override
  Future<Uint8List> synthesizeToWav(String text, {double speed = 1.0}) async {
    if (_workerSendPort == null) {
      throw StateError('SherpaPiperSynthesizer is not initialized.');
    }
    final result = await _sendRequest(<String, Object?>{
      'cmd': 'synthesize',
      'text': text,
      'speed': speed,
    });
    if (result is TransferableTypedData) {
      return result.materialize().asUint8List();
    }
    if (result is Uint8List) {
      return result;
    }
    throw StateError('Unexpected synthesis response from Piper worker.');
  }

  Future<Object?> _sendRequest(Map<String, Object?> payload) {
    final sendPort = _workerSendPort;
    if (sendPort == null) {
      return Future<Object?>.error(
        StateError('Piper TTS worker is not running.'),
      );
    }
    final id = _nextRequestId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    sendPort.send(<String, Object?>{
      ...payload,
      'id': id,
    });
    return completer.future;
  }

  @override
  Future<void> dispose() async {
    final sendPort = _workerSendPort;
    if (sendPort != null) {
      try {
        await _sendRequest(const <String, Object?>{'cmd': 'dispose'})
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        // Best-effort graceful shutdown before killing isolate.
      }
    }

    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          StateError('Piper TTS synthesizer was disposed.'),
        );
      }
    }
    _pending.clear();

    await _portSub?.cancel();
    _portSub = null;
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _workerSendPort = null;
    _initializedPaths = null;
  }
}

/// Top-level worker isolate entry point for `sherpa_onnx` Piper TTS.
void _piperWorkerEntry(SendPort mainSendPort) {
  final commandPort = ReceivePort();
  mainSendPort.send(commandPort.sendPort);

  sherpa_onnx.OfflineTts? tts;
  var bindingsInitialized = false;

  commandPort.listen((dynamic rawMessage) {
    if (rawMessage is! Map<String, Object?>) return;
    final id = rawMessage['id'] as int?;
    final cmd = rawMessage['cmd'] as String?;
    if (id == null || cmd == null) return;

    try {
      switch (cmd) {
        case 'init':
          if (!bindingsInitialized) {
            sherpa_onnx.initBindings();
            bindingsInitialized = true;
          }
          tts?.free();
          tts = null;

          final modelPath = rawMessage['modelPath'] as String? ?? '';
          final tokensPath = rawMessage['tokensPath'] as String? ?? '';
          final dataDir = rawMessage['dataDir'] as String? ?? '';
          final numThreads = (Platform.numberOfProcessors ~/ 2).clamp(2, 4);

          final config = sherpa_onnx.OfflineTtsConfig(
            model: sherpa_onnx.OfflineTtsModelConfig(
              vits: sherpa_onnx.OfflineTtsVitsModelConfig(
                model: modelPath,
                tokens: tokensPath,
                dataDir: dataDir,
                noiseScale: 0.667,
                noiseScaleW: 0.8,
                lengthScale: 1.0,
              ),
              numThreads: numThreads,
              provider: 'cpu',
            ),
          );
          tts = sherpa_onnx.OfflineTts(config);
          mainSendPort.send(<String, Object?>{'id': id, 'result': true});
          break;

        case 'synthesize':
          final activeTts = tts;
          if (activeTts == null) {
            mainSendPort.send(<String, Object?>{
              'id': id,
              'error': 'OfflineTts not initialized.',
            });
            return;
          }
          final text = rawMessage['text'] as String? ?? '';
          final speed = (rawMessage['speed'] as num?)?.toDouble() ?? 1.0;
          final generated = activeTts.generate(
            text: text,
            sid: 0,
            speed: speed,
          );
          final wavBytes = encodePcm16Wav(
            generated.samples,
            generated.sampleRate > 0 ? generated.sampleRate : 22050,
          );
          mainSendPort.send(<String, Object?>{
            'id': id,
            'result': TransferableTypedData.fromList(<Uint8List>[wavBytes]),
          });
          break;

        case 'dispose':
          tts?.free();
          tts = null;
          mainSendPort.send(<String, Object?>{'id': id, 'result': true});
          commandPort.close();
          break;

        default:
          mainSendPort.send(<String, Object?>{
            'id': id,
            'error': 'Unknown command: $cmd',
          });
      }
    } catch (e) {
      mainSendPort.send(<String, Object?>{
        'id': id,
        'error': '$e',
      });
    }
  });
}

/// Native audio player writing synthesized WAV bytes to a temporary file and
/// playing via `DeviceFileSource` for rock-solid Android compatibility.
class AudioPlayersVoicePlayer implements VoiceAudioPlayer {
  AudioPlayersVoicePlayer({AudioPlayer? player}) : _player = player {
    if (_player != null) {
      _attachPlayer(_player!);
    }
  }

  AudioPlayer? _player;
  final StreamController<void> _completeController =
      StreamController<void>.broadcast();
  StreamSubscription<void>? _completeSub;
  int _tempFileCounter = 0;
  Directory? _cachedTempDir;
  bool _isPlaying = false;

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final created = AudioPlayer();
    _player = created;
    _attachPlayer(created);
    return created;
  }

  void _attachPlayer(AudioPlayer player) {
    unawaited(_completeSub?.cancel());
    _completeSub = player.onPlayerComplete.listen((_) {
      _isPlaying = false;
      if (!_completeController.isClosed) {
        _completeController.add(null);
      }
    });
  }

  @override
  Stream<void> get onComplete => _completeController.stream;

  @override
  Future<void> playWavBytes(Uint8List wavBytes) async {
    final player = _ensurePlayer();
    if (_isPlaying) {
      await player.stop();
      _isPlaying = false;
    }
    final tempDir = _cachedTempDir ??= await getTemporaryDirectory();
    final fileName = 'coach_tts_${(_tempFileCounter++) % 2}.wav';
    final filePath = p.join(tempDir.path, fileName);
    final file = File(filePath);
    await file.writeAsBytes(wavBytes, flush: false);

    _isPlaying = true;
    try {
      await player.play(DeviceFileSource(filePath));
    } catch (_) {
      _isPlaying = false;
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    _isPlaying = false;
    final player = _player;
    if (player == null) return;
    await player.stop();
  }

  @override
  Future<void> dispose() async {
    _isPlaying = false;
    _cachedTempDir = null;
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
