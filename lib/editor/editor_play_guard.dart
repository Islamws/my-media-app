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

/// Runs transport work one command at a time without letting one failure
/// freeze the rest of the session.
///
/// The preview queues every play, pause and seek behind the previous one. A
/// single error anywhere in that queue used to leave the chain failed for good:
/// the play button then did nothing at all, silently, until the editor was
/// reopened. The chain is kept alive here and the failure is handed back so it
/// can be logged and shown.
Future<void> chainTransport(
  Future<void> previous,
  Future<void> Function() body, {
  void Function(Object error)? onError,
}) {
  return previous.then((_) => body()).catchError((Object e) {
    onError?.call(e);
  });
}
