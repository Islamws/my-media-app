import 'dart:io';

import 'package:all_in_one/video_player_page.dart' show PlayerTap, playerTapAction;
import 'package:flutter_test/flutter_test.dart';

/// A tap in the player pauses and plays. It is not a controls toggle any more,
/// and it says nothing about zoom.

void main() {
  test('a tap pauses and plays', () {
    expect(playerTapAction(locked: false), PlayerTap.togglePlayback);
  });

  test('a tap on locked controls only brings the controls back', () {
    expect(playerTapAction(locked: true), PlayerTap.controls);
  });

  test('the player never shows a zoom percentage again', () {
    final source = File('lib/video_player_page.dart').readAsStringSync();
    expect(source, isNot(contains("'Zoom ")),
        reason: 'the zoom readout is gone for good');
    expect(source, contains('playOrPause'),
        reason: 'the tap still reaches the player');
  });
}
