import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'diagnostics.dart';

/// Leaves a mark while the app is starting and clears it once the first frame
/// is drawn.
///
/// If the mark is still there at the next launch, that launch never drew
/// anything: the black screen he could only escape by closing the app. Nothing
/// is caught while the app is stuck before its first frame, so this is the one
/// way the report can say it happened.
class LaunchGuard {
  static File? _file;

  /// A folder to keep the mark in, instead of the app's own. Only for tests.
  static Directory? debugDir;

  /// Remembers where the mark goes. A folder that cannot be reached is not
  /// worth failing a launch over.
  static Future<void> locate() async {
    try {
      final dir = debugDir ?? await getApplicationSupportDirectory();
      _file = File('${dir.path}/launch_in_progress');
    } catch (_) {
      _file = null;
    }
  }

  /// Called before anything slow: reports the last launch if it never drew.
  static Future<void> begin() async {
    final file = _file;
    if (file == null) return;
    try {
      if (await file.exists()) {
        final last = (await file.readAsString()).trim();
        ErrorLog.add(
            'The last launch never drew its first frame (started ${last.isEmpty ? 'unknown' : last}).');
      }
      await file.writeAsString(DateTime.now().toIso8601String(), flush: true);
    } catch (_) {
      // A mark that cannot be written must not stop the app.
    }
  }

  /// Called from the first frame: this launch made it.
  static Future<void> drawn() async {
    final file = _file;
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
