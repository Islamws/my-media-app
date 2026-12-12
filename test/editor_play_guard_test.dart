import 'dart:async';

import '../lib/editor/editor_play_guard.dart';

Future<void> main() async {
  // Engine already running: one read, no unpause, no reload.
  var unpauses = 0;
  var reloads = 0;
  var pause = 'no';
  final running = await ensureEnginePlaying(
    current: () => true,
    readPause: () async => pause,
    unpause: () async => unpauses++,
    reload: () async {
      reloads++;
      return true;
    },
    interval: Duration.zero,
  );
  if (!running || unpauses != 0 || reloads != 0) {
    throw StateError('A running engine must be accepted without a reload');
  }

  // Engine stays paused for a while, then the direct unpause takes effect.
  pause = 'yes';
  unpauses = 0;
  final recovered = await ensureEnginePlaying(
    current: () => true,
    readPause: () async => pause,
    unpause: () async {
      unpauses++;
      if (unpauses == 2) pause = 'no';
    },
    reload: () async {
      reloads++;
      return true;
    },
    interval: Duration.zero,
  );
  if (!recovered || unpauses != 2 || reloads != 0) {
    throw StateError('Play must retry the engine until it reports running');
  }

  // Engine never unpauses: fall back to reloading with playback enabled.
  pause = 'yes';
  unpauses = 0;
  reloads = 0;
  final reloaded = await ensureEnginePlaying(
    current: () => true,
    readPause: () async => pause,
    unpause: () async => unpauses++,
    reload: () async {
      reloads++;
      return true;
    },
    interval: Duration.zero,
  );
  if (!reloaded || reloads != 1) {
    throw StateError('A stuck engine must be reloaded once');
  }

  // A read that fails must not be treated as running.
  final failedRead = await ensureEnginePlaying(
    current: () => true,
    readPause: () async => throw TimeoutException('read'),
    unpause: () async {},
    reload: () async => false,
    attempts: 2,
    interval: Duration.zero,
  );
  if (failedRead) throw StateError('A failed engine read is not proof of play');

  // A superseded request must not touch the engine.
  var touched = false;
  final superseded = await ensureEnginePlaying(
    current: () => false,
    readPause: () async {
      touched = true;
      return 'no';
    },
    unpause: () async => touched = true,
    reload: () async {
      touched = true;
      return true;
    },
    interval: Duration.zero,
  );
  if (superseded || touched) {
    throw StateError('A superseded Play must not start or reload');
  }

  print('Editor engine start guard cases passed');
}
