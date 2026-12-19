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
      "GlassMenuItem('pin', pinned ? 'Unpin' : 'Pin'",
      "GlassMenuItem('rename', 'Rename'",
      "GlassMenuItem('copy', 'Copy'",
      "GlassMenuItem('move', 'Cut'",
      "GlassMenuItem('lock', locked ? 'Unlock' : 'Lock'",
      "GlassMenuItem('hide', hidden ? 'Unhide' : 'Hide'",
      "GlassMenuItem('share', 'Share'",
      "GlassMenuItem('delete', 'Delete'",
    ]) {
      expect(photos, contains(label), reason: label);
    }
  });

  test('there is no second step called Album options', () {
    expect(photos, isNot(contains('Album options')));
    expect(photos, isNot(contains('_moreMenu')));
  });

  test('Recycle Bin and Sort stay at the top, in that order', () {
    final sort = at("GlassMenuItem('sort', 'Sort'");
    final bin = at("GlassMenuItem('bin', 'Bin'");
    final pin = at("GlassMenuItem('pin', pinned ? 'Unpin' : 'Pin'");
    final rename = at("GlassMenuItem('rename', 'Rename'");
    final del = at("GlassMenuItem('delete', 'Delete'");
    expect(sort, lessThan(bin));
    expect(bin, lessThan(pin), reason: 'the two page-wide rows come first');
    expect(pin, lessThan(rename));
    expect(rename, lessThan(del), reason: 'delete stays last');
  });

  test('the three-dot button inside an album drops down that same menu', () {
    expect(photos, contains('glassMenuEntries(ctx, _albumMenuItems(folder))'),
        reason: 'the dots drop down, the hold brings up the card');
    expect(photos, contains('onLongPress: f.path == allPhotosKey ? null : () => _albumMenu(f)'));
  });

  test('the same icon size control is inside an opened folder', () {
    expect(photos, contains("GlassMenuItem('view', 'View'"),
        reason: 'a View row in the album menu');
    expect(photos, contains('Icon size \${(photoView.size * 100).round()}%'),
        reason: 'the row says what this folder\'s size is now');
    expect(photos, contains("showMediaViewSettings(context, photoView, asMenu: true)"),
        reason: 'it opens the same view settings the albums page opens');
  });

  test('a virtual album offers no rename or delete', () {
    // "All photos" is every album put together: it has no folder to rename,
    // move or delete.
    expect(photos, contains('final virtual = f.path == allPhotosKey;'));
    expect(photos, contains('if (!virtual) ...['),
        reason: 'the folder actions are skipped for it');
  });
}
