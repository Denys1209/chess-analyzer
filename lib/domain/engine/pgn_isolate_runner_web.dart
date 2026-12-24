/// Runs [computation] asynchronously on Flutter Web (where `dart:isolate` is
/// unavailable).
Future<T> runOffMainThreadImpl<T>(T Function() computation) async {
  await Future<void>.delayed(Duration.zero);
  return computation();
}
