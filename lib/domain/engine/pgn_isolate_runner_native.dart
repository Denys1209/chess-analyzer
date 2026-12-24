import 'dart:isolate';

/// Runs [computation] inside a short-lived background [Isolate].
Future<T> runOffMainThreadImpl<T>(T Function() computation) {
  return Isolate.run(computation);
}
