import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The mini player is the same material as the tabs bar: one glass, one fill,
/// one border, so the two read as one surface over his background.

void main() {
  final music = File('lib/music_page.dart').readAsStringSync();
  final nav = File('lib/nav_bar.dart').readAsStringSync();

  test('the mini player is the tabs bar glass', () {
    expect(music, contains('child: GlassPill('));
    expect(music, contains('radius: FloatingNavBar.height / 2'));
    expect(music, isNot(contains('surfaceContainerHigh.withValues(alpha: 0.97)')),
        reason: 'no solid fill of its own');
  });

  test('both use the same blur and fill, from one place', () {
    expect(nav, contains('ImageFilter.blur(sigmaX: 8, sigmaY: 8)'));
    expect(nav, contains('Color(0xA6070811)'));
    // The mini player does not repeat those numbers; it uses the widget.
    expect(music, isNot(contains('ImageFilter.blur(sigmaX: 8')));
  });

  test('the mini player still has its controls and its progress line', () {
    for (final icon in ['Icons.skip_previous', 'Icons.play_arrow',
      'Icons.pause', 'Icons.skip_next', 'Icons.close']) {
      expect(music, contains(icon), reason: '$icon must stay');
    }
    expect(music, contains('LinearProgressIndicator('));
  });
}
