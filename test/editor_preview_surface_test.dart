import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The editor preview must draw the player's texture directly. media_kit's
/// Video widget hides itself until the player reports a size, and when that
/// report never comes the preview is black and looks like "it does not play".

void main() {
  final source = File('lib/editor/editor_page.dart').readAsStringSync();

  test('the preview is the texture, not the widget that can stay black', () {
    expect(source, contains("MediaTexture(controller: _vc, tag: 'editor-preview')"));
    expect(source, contains("MediaTexture(controller: _vc, tag: 'editor-scrub')"));
    expect(source, isNot(contains('controls: NoVideoControls')),
        reason: 'no media_kit Video widget left on the preview surface');
  });

  test('the preview still knows which clip it has loaded', () {
    expect(source, contains(r"_loadedVideo?.$1 == c.path"),
        reason: 'a clip that is not loaded shows nothing rather than a stale frame');
  });
}
