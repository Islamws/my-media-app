import 'dart:io';

import 'package:all_in_one/video_player_page.dart'
    show PlayerDoubleTap, playerDoubleTapAction;
import 'package:flutter_test/flutter_test.dart';

/// In the full-screen player a single tap only shows and hides the controls
/// bar. The double tap is what pauses and plays. Neither shows a zoom readout.

void main() {
  test('a double tap pauses and plays', () {
    expect(playerDoubleTapAction(zoomed: false), PlayerDoubleTap.togglePlayback);
  });

  test('a double tap still resets a zoomed picture', () {
    expect(playerDoubleTapAction(zoomed: true), PlayerDoubleTap.resetZoom);
  });

  test('a single tap only touches the controls bar', () {
    final source = File('lib/video_player_page.dart').readAsStringSync();
    expect(source, contains('onTap: _toggleControls'));
    expect(source, isNot(contains('onTap: _onTap')));
  });

  test('the player never shows a zoom percentage again', () {
    final source = File('lib/video_player_page.dart').readAsStringSync();
    expect(source, isNot(contains("'Zoom ")),
        reason: 'the zoom readout is gone for good');
  });
}
