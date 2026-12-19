import 'dart:async';

import 'diagnostics.dart';

/// One step of the launch, bounded.
///
/// The app has no window of its own until the first frame is drawn, so a step
/// that waits forever is a launch that never draws: the black screen. Nothing
/// here is allowed to throw or to hang past [timeout]; what went wrong is
/// recorded for the Report sheet instead.
Future<bool> runStartupStep(
  String name,
  Future<void> Function() step, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final watch = Stopwatch()..start();
  try {
    await step().timeout(timeout);
    RecentActions.note('start: $name ${watch.elapsedMilliseconds}ms');
    return true;
  } catch (e) {
    ErrorLog.add(
        'Start-up step "$name" failed after ${watch.elapsedMilliseconds}ms: $e');
    RecentActions.note('start: $name failed');
    return false;
  }
}
