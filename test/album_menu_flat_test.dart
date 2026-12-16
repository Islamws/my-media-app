import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Inside an album the three-dot menu is the whole album menu: nothing is
/// hidden one level deeper.

void main() {
  final photos = File('lib/photos_page.dart').readAsStringSync();

  int at(String needle) {
    final i = photos.indexOf(needle);
    expect(i, isNonNegative, reason: 'missing: $needle');
    return i;
  }

  test('the album menu lists every album action in one sheet', () {
    for (final label in [
      "'Pin to top (number 1)'",
      "'Rename album'",
      "'Copy'",
      "'Cut'",
      "'Lock with fingerprint'",
      "'Hide album'",
      "'Share'",
      "'Delete album'",
    ]) {
      expect(photos, contains(label), reason: label);
    }
  });

  test('there is no second step called Album options', () {
    expect(photos, isNot(contains('Album options')));
    expect(photos, isNot(contains('_moreMenu')));
  });

  test('Recycle Bin and Sort stay at the top, in that order', () {
    final sort = at("title: const Text('Sort')");
    final bin = at("'Recycle Bin', 'bin'");
    final pin = at("'Pin to top (number 1)'");
    final rename = at("'Rename album'");
    final del = at("'Delete album'");
    expect(sort, lessThan(bin));
    expect(bin, lessThan(pin), reason: 'the two page-wide rows come first');
    expect(pin, lessThan(rename));
    expect(rename, lessThan(del), reason: 'delete stays last');
  });

  test('the three-dot button inside an album opens that same menu', () {
    expect(photos, contains('onPressed: () => _albumMenu(folder)'));
    expect(photos, contains('onLongPress: f.path == allPhotosKey ? null : () => _albumMenu(f)'));
  });

  test('the same icon size control is inside an opened folder', () {
    expect(photos, contains("title: const Text('View')"),
        reason: 'a View row in the album menu');
    expect(photos, contains('Icon size \${(photoView.size * 100).round()}%'),
        reason: 'the row says what this folder\'s size is now');
    expect(photos, contains("case 'view':\n        showMediaViewSettings(context, photoView);"),
        reason: 'it opens the same sheet the albums page opens');
  });

  test('a virtual album offers no rename or delete', () {
    // "All photos" is every album put together: it has no folder to rename,
    // move or delete.
    expect(photos, contains('final virtual = f.path == allPhotosKey;'));
    expect(photos, contains('if (!virtual) ...['),
        reason: 'the folder actions are skipped for it');
  });
}
