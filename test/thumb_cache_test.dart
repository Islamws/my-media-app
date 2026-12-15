import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photo_display.dart';

/// The grids draw a small persisted copy of each photo, decoded at the tile's
/// own size, so a full-resolution photo is never decoded to fill a tile.

void main() {
  test('a copy is named for the photo, its time and its size', () {
    final a = thumbName('/storage/emulated/0/DCIM/IMG 01.jpg', 1000, 260);
    expect(a, 'IMG_01.jpg_1000_260');
    expect(thumbName('/storage/emulated/0/DCIM/IMG 01.jpg', 1000, 260), a,
        reason: 'the same photo always finds its own copy');
    expect(thumbName('/storage/emulated/0/DCIM/IMG 01.jpg', 2000, 260),
        isNot(a),
        reason: 'an edited photo gets a fresh copy, never the stale one');
    expect(thumbName('/storage/emulated/0/DCIM/IMG 01.jpg', 1000, 520),
        isNot(a),
        reason: 'a bigger tile gets a bigger copy');
  });

  test('the grid asks for a tile-sized copy and the viewer does not', () {
    final page = File('lib/photos_page.dart').readAsStringSync();
    expect(page, contains('thumbOf(path, px)'));
    expect(page, contains('devicePixelRatio * 130'),
        reason: 'the copy is decoded at the tile size on this screen');
    final display = File('lib/photo_display.dart').readAsStringSync();
    expect(display, contains('displayCopyOf(path, max: max, always: true)'));
    expect(display, contains('if (!always && !needsDisplayCopy(path)) return path;'),
        reason: 'the viewer still draws the original file');
    expect(page, contains('cacheWidth: px, onError: broken'),
        reason: 'if no copy can be made the tile still draws the photo');
  });
}
