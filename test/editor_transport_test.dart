import 'dart:async';

import 'package:all_in_one/editor/editor_play_guard.dart';
import 'package:flutter_test/flutter_test.dart';

/// The editor queues every play, pause and seek behind the previous one. One
/// failure used to leave that queue failed for good, and the play button then
/// did nothing at all with no message until the editor was reopened.

void main() {
  test('a failed command does not poison the ones after it', () async {
    final ran = <String>[];
    var error = 0;
    var chain = Future<void>.value();

    chain = chainTransport(chain, () async {
      ran.add('open');
      throw StateError('decoder refused');
    }, onError: (_) => error++);

    chain = chainTransport(chain, () async {
      ran.add('play');
    }, onError: (_) => error++);

    await chain;
    expect(ran, ['open', 'play'], reason: 'the next command still runs');
    expect(error, 1, reason: 'the failure is reported, not swallowed');
  });

  test('the error reaches the caller so it can be logged', () async {
    Object? seen;
    await chainTransport(
      Future<void>.value(),
      () async => throw StateError('boom'),
      onError: (e) => seen = e,
    );
    expect(seen, isA<StateError>());
  });

  test('a healthy queue is unchanged', () async {
    final ran = <int>[];
    var chain = Future<void>.value();
    for (var i = 0; i < 3; i++) {
      final n = i;
      chain = chainTransport(chain, () async => ran.add(n), onError: (_) {});
    }
    await chain;
    expect(ran, [0, 1, 2], reason: 'one command at a time, in order');
  });
}
