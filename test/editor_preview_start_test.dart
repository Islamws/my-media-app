import 'dart:async';

import '../lib/editor/editor_preview_start.dart';

Future<void> main() async {
  final events = <String>[];
  var current = true;
  var framePresented = false;
  await startEditedPreview(
    current: () => current,
    prepare: () async => events.add('apply trim and speed'),
    playing: true,
    seek: ({required awaitFrame}) async {
      // Simulate an Android surface that queues a paused seek and won't
      // present the corresponding frame until play is enabled.
      if (awaitFrame && !framePresented)
        throw TimeoutException('Paused seek has no frame');
      if (framePresented) throw StateError('Unexpected early frame');
      events.add('submit seek');
    },
    play: () async {
      framePresented = true;
      events.add('play');
    },
  );
  if (!framePresented ||
      events.join(',') != 'apply trim and speed,submit seek,play') {
    throw StateError('Edit → play must not wait for a paused frame');
  }
  await startEditedPreview(
    current: () => current,
    prepare: () async => current = false,
    playing: true,
    seek: ({required awaitFrame}) async => throw StateError('Obsolete seek'),
    play: () async => throw StateError('Obsolete play'),
  );
  print('Editor edit/play and superseded request cases passed');
}
