import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Two small changes to the Now Playing screen and nothing else: the transport
/// row sits a little lower, and the top bar is the same colour as the screen
/// instead of a band of its own.

void main() {
  final source = File('lib/now_playing_page.dart').readAsStringSync();

  test('the top bar has no colour of its own', () {
    expect(source, contains('backgroundColor: Colors.transparent'));
    expect(source, contains('surfaceTintColor: Colors.transparent'));
    expect(source, contains('scrolledUnderElevation: 0'));
  });

  test('the transport row sits lower, with nothing else moved', () {
    final volume = source.indexOf('const VolumeBar(),');
    final gap = source.indexOf('const SizedBox(height: 20),', volume);
    final row = source.indexOf('mainAxisAlignment: MainAxisAlignment.spaceEvenly', gap);
    expect(volume, greaterThan(-1));
    expect(gap, greaterThan(volume), reason: 'the extra air is above the row');
    expect(row, greaterThan(gap));
  });

  test('the transport is still the same five controls', () {
    for (final icon in [
      'Icons.shuffle',
      'Icons.pause_rounded',
      'Icons.play_arrow_rounded',
      'Icons.repeat',
      'Icons.repeat_one',
    ]) {
      expect(source, contains(icon), reason: '$icon must stay');
    }
    expect(source, contains('const _SkipButton(forward: false)'));
    expect(source, contains('const _SkipButton(forward: true)'));
  });
}
