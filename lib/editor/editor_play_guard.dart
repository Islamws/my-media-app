/// Confirms the engine really started after Play.
///
/// media_kit's `play()` flips its own `playing` state before it writes mpv's
/// `pause` flag, so the editor can show a running preview while the engine is
/// still paused (`pause=yes`, `core-idle=yes`, `time-pos` frozen). Asking the
/// engine directly is the only reliable check. When it will not unpause, the
/// clip is reloaded with playback enabled, which is the path the normal video
/// player uses to start a file.
Future<bool> ensureEnginePlaying({
  required bool Function() current,
  required Future<String?> Function() readPause,
  required Future<void> Function() unpause,
  required Future<bool> Function() reload,
  int attempts = 4,
  Duration interval = const Duration(milliseconds: 150),
}) async {
  for (var i = 0; i < attempts; i++) {
    if (!current()) return false;
    if (await _running(readPause)) return true;
    await unpause();
    await Future<void>.delayed(interval);
  }
  if (!current()) return false;
  if (await _running(readPause)) return true;
  return reload();
}

Future<bool> _running(Future<String?> Function() readPause) async {
  try {
    final pause = (await readPause())?.trim().toLowerCase();
    return pause == 'no';
  } catch (_) {
    return false;
  }
}
