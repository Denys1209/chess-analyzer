import 'pgn_isolate_runner_native.dart'
    if (dart.library.html) 'pgn_isolate_runner_web.dart';

/// Runs [computation] on a background Isolate on native platforms, or
/// asynchronously on Flutter Web.
Future<T> runOffMainThread<T>(T Function() computation) =>
    runOffMainThreadImpl(computation);
