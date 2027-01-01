import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolved local file paths for an installed Piper TTS voice pack.
class PiperVoicePaths {
  const PiperVoicePaths({
    required this.voiceDir,
    required this.modelPath,
    required this.tokensPath,
    required this.dataDir,
  });

  final String voiceDir;
  final String modelPath;
  final String tokensPath;
  final String dataDir;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PiperVoicePaths &&
            voiceDir == other.voiceDir &&
            modelPath == other.modelPath &&
            tokensPath == other.tokensPath &&
            dataDir == other.dataDir;
  }

  @override
  int get hashCode => Object.hash(voiceDir, modelPath, tokensPath, dataDir);
}

/// Exception thrown when a voice pack download or extraction is cancelled.
class VoiceDownloadCancelledException implements Exception {
  const VoiceDownloadCancelledException();

  @override
  String toString() => 'Voice download cancelled.';
}

/// Exception thrown when downloading or extracting the Piper voice pack fails.
class PiperVoiceException implements Exception {
  const PiperVoiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Manages downloading, extracting, verifying, and removing the offline
/// `en_US-hfc_female-medium` Piper TTS voice pack.
class PiperVoiceManager {
  PiperVoiceManager({
    http.Client? httpClient,
    Future<Directory> Function()? documentsDirectoryProvider,
  })  : _httpClient = httpClient,
        _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  static const String voiceId = 'en_US-hfc_female-medium';
  static const String voiceDisplayName = 'Piper · US Female (Medium)';
  static const String archiveFolderName =
      'vits-piper-en_US-hfc_female-medium';
  static const String modelFileName = 'en_US-hfc_female-medium.onnx';
  static const String tokensFileName = 'tokens.txt';
  static const String espeakDataDirName = 'espeak-ng-data';
  static const String downloadUrl =
      'https://github.com/Denys1209/chess-analyzer/releases/download/voice-assets-v1/vits-piper-en_US-hfc_female-medium-int8-en.tar.bz2';

  final http.Client? _httpClient;
  final Future<Directory> Function() _documentsDirectoryProvider;

  Future<Directory> _voicesRootDir() async {
    final docs = await _documentsDirectoryProvider();
    return Directory(p.join(docs.path, 'piper_voices'));
  }

  Future<PiperVoicePaths> _expectedPaths() async {
    final root = await _voicesRootDir();
    final voiceDir = p.join(root.path, archiveFolderName);
    return PiperVoicePaths(
      voiceDir: voiceDir,
      modelPath: p.join(voiceDir, modelFileName),
      tokensPath: p.join(voiceDir, tokensFileName),
      dataDir: p.join(voiceDir, espeakDataDirName),
    );
  }

  static bool _verifyInstalledSync(PiperVoicePaths paths) {
    final modelFile = File(paths.modelPath);
    final tokensFile = File(paths.tokensPath);
    final dataDir = Directory(paths.dataDir);
    if (!modelFile.existsSync() || !tokensFile.existsSync()) {
      return false;
    }
    if (!dataDir.existsSync()) {
      return false;
    }
    if (modelFile.lengthSync() <= 0 || tokensFile.lengthSync() <= 0) {
      return false;
    }
    return dataDir.listSync(followLinks: false).isNotEmpty;
  }

  /// Returns the installed [PiperVoicePaths] if all required voice files exist
  /// and are non-empty, or `null` otherwise.
  Future<PiperVoicePaths?> getInstalledPaths() async {
    try {
      final paths = await _expectedPaths();
      return _verifyInstalledSync(paths) ? paths : null;
    } catch (_) {
      return null;
    }
  }

  /// Streams the `.tar.bz2` voice archive from GitHub Releases, extracts it in
  /// a background `Isolate` with Zip-Slip path protection, verifies required
  /// files, and removes the temporary archive.
  Future<PiperVoicePaths> downloadAndInstall({
    void Function(double progress)? onProgress,
    void Function()? onExtracting,
    bool Function()? isCancelled,
  }) async {
    final rootDir = await _voicesRootDir();
    if (!rootDir.existsSync()) {
      rootDir.createSync(recursive: true);
    }

    final expected = await _expectedPaths();
    final tempArchivePath = p.join(
      rootDir.path,
      '$archiveFolderName.tar.bz2.part',
    );
    final tempArchiveFile = File(tempArchivePath);

    final ownsClient = _httpClient == null;
    final client = _httpClient ?? http.Client();
    IOSink? sink;

    try {
      if (isCancelled?.call() == true) {
        throw const VoiceDownloadCancelledException();
      }

      if (tempArchiveFile.existsSync()) {
        tempArchiveFile.deleteSync();
      }

      final request = http.Request('GET', Uri.parse(downloadUrl))
        ..followRedirects = true
        ..maxRedirects = 10;

      final response = await client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw PiperVoiceException(
          'Failed to download voice pack (HTTP ${response.statusCode}).',
        );
      }

      final totalBytes = response.contentLength ?? -1;
      var receivedBytes = 0;
      sink = tempArchiveFile.openWrite();

      await for (final chunk in response.stream) {
        if (isCancelled?.call() == true) {
          throw const VoiceDownloadCancelledException();
        }
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0) {
          final progress = (receivedBytes / totalBytes).clamp(0.0, 1.0);
          onProgress?.call(progress);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (isCancelled?.call() == true) {
        throw const VoiceDownloadCancelledException();
      }

      onProgress?.call(1.0);
      onExtracting?.call();

      // Remove any previous partial voice directory before extracting.
      final targetVoiceDir = Directory(expected.voiceDir);
      if (targetVoiceDir.existsSync()) {
        targetVoiceDir.deleteSync(recursive: true);
      }

      final rootPath = rootDir.path;
      await Isolate.run(() {
        _extractTarBz2Sync(
          archivePath: tempArchivePath,
          destinationRootPath: rootPath,
        );
      });

      if (isCancelled?.call() == true) {
        throw const VoiceDownloadCancelledException();
      }

      if (!_verifyInstalledSync(expected)) {
        throw const PiperVoiceException(
          'Voice pack extracted but required model files are missing.',
        );
      }

      return expected;
    } catch (e) {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {
          // Best-effort cleanup.
        }
        sink = null;
      }
      // Clean up partial voice directory on error or cancellation.
      final partialDir = Directory(expected.voiceDir);
      if (partialDir.existsSync()) {
        try {
          partialDir.deleteSync(recursive: true);
        } catch (_) {
          // Best-effort cleanup.
        }
      }
      rethrow;
    } finally {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {
          // Best-effort cleanup.
        }
      }
      if (tempArchiveFile.existsSync()) {
        try {
          tempArchiveFile.deleteSync();
        } catch (_) {
          // Best-effort cleanup.
        }
      }
      if (ownsClient) {
        client.close();
      }
    }
  }

  /// Deletes the installed Piper voice folder cleanly.
  Future<void> deleteVoice() async {
    final expected = await _expectedPaths();
    final dir = Directory(expected.voiceDir);
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
  }

  /// Extracts a `.tar.bz2` archive into [destinationRootPath] with Zip-Slip
  /// path traversal protection.
  static void _extractTarBz2Sync({
    required String archivePath,
    required String destinationRootPath,
  }) {
    final canonicalRoot = p.canonicalize(destinationRootPath);
    final inputStream = InputFileStream(archivePath);
    try {
      final bzipStream = BZip2Decoder().decodeLazy(inputStream);
      TarDecoder().decodeStream(
        bzipStream,
        keepEntries: false,
        callback: (ArchiveFile entry) {
          final rawName = entry.name.replaceAll('\\', '/');
          if (rawName.isEmpty || rawName.startsWith('/')) {
            return;
          }
          final outPath = p.canonicalize(p.join(canonicalRoot, rawName));
          if (outPath != canonicalRoot &&
              !p.isWithin(canonicalRoot, outPath)) {
            throw PiperVoiceException(
              'Blocked unsafe archive path: ${entry.name}',
            );
          }

          if (entry.isDirectory) {
            Directory(outPath).createSync(recursive: true);
          } else if (entry.isFile) {
            final outFile = File(outPath);
            outFile.parent.createSync(recursive: true);
            final output = OutputFileStream(outPath);
            try {
              entry.writeContent(output);
            } finally {
              output.closeSync();
            }
          }
        },
      );
    } finally {
      inputStream.closeSync();
    }
  }
}
