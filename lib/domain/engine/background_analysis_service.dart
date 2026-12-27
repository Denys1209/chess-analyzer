import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'background_platform_io.dart'
    if (dart.library.html) 'background_platform_web.dart';

/// Platform bridge that keeps Stockfish analysis alive when the user switches
/// to another app (Android Foreground Service + ongoing progress notification).
abstract class BackgroundAnalysisService {
  /// Registers a callback invoked if the user taps "Cancel" inside the OS
  /// notification shade.
  void setCancelHandler(VoidCallback? onCancel);

  /// Starts the background keep-alive service with initial notification text.
  Future<void> start({
    required String title,
    required String body,
    int current = 0,
    int max = 0,
  });

  /// Updates the ongoing progress notification.
  Future<void> updateProgress({
    required String title,
    required String body,
    required int current,
    required int max,
  });

  /// Stops the background service and removes the ongoing notification.
  Future<void> stop();
}

/// No-op implementation used on Web, Desktop, and unit tests.
class NoopBackgroundAnalysisService implements BackgroundAnalysisService {
  const NoopBackgroundAnalysisService();

  @override
  void setCancelHandler(VoidCallback? onCancel) {}

  @override
  Future<void> start({
    required String title,
    required String body,
    int current = 0,
    int max = 0,
  }) async {}

  @override
  Future<void> updateProgress({
    required String title,
    required String body,
    required int current,
    required int max,
  }) async {}

  @override
  Future<void> stop() async {}
}

/// Android [MethodChannel] bridge to `AnalysisForegroundService`.
class MethodChannelBackgroundAnalysisService
    implements BackgroundAnalysisService {
  MethodChannelBackgroundAnalysisService({MethodChannel? channel})
      : _channel =
            channel ?? const MethodChannel('com.chessanalyzer/analysis_service') {
    if (_isSupported) {
      try {
        _channel.setMethodCallHandler(_handlePlatformCall);
      } catch (_) {
        // Ignore when ServicesBinding is not initialized (e.g., pure Dart tests).
      }
    }
  }

  final MethodChannel _channel;
  VoidCallback? _onCancel;

  bool get _isSupported => !kIsWeb && isRealAndroidPlatform;

  Future<void> _handlePlatformCall(MethodCall call) async {
    if (call.method == 'onCancelRequested') {
      _onCancel?.call();
    }
  }

  @override
  void setCancelHandler(VoidCallback? onCancel) {
    _onCancel = onCancel;
  }

  @override
  Future<void> start({
    required String title,
    required String body,
    int current = 0,
    int max = 0,
  }) async {
    if (!_isSupported) return;
    try {
      await _channel.invokeMethod<void>('start', <String, Object>{
        'title': title,
        'body': body,
        'current': current,
        'max': max,
      });
    } on MissingPluginException {
      // Safe fallback in unit tests or unsupported targets.
    } catch (_) {
      // Never block local Stockfish analysis if OS notification fails.
    }
  }

  @override
  Future<void> updateProgress({
    required String title,
    required String body,
    required int current,
    required int max,
  }) async {
    if (!_isSupported) return;
    try {
      await _channel.invokeMethod<void>('updateProgress', <String, Object>{
        'title': title,
        'body': body,
        'current': current,
        'max': max,
      });
    } on MissingPluginException {
      // Safe fallback in unit tests or unsupported targets.
    } catch (_) {
      // Best-effort progress update.
    }
  }

  @override
  Future<void> stop() async {
    if (!_isSupported) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Safe fallback in unit tests or unsupported targets.
    } catch (_) {
      // Best-effort teardown.
    }
  }
}
