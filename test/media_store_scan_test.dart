import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/media_store.dart';

/// The Photos library asks Android's media store instead of walking the card.
/// Nothing it shows today may disappear and nothing may be listed twice.

const _roots = ['/storage/emulated/0', '/storage/1A2B-3C4D'];

bool notAppData(String path) => false;

void main() {
  test('only photos under the roots are kept', () {
    expect(underRoot('/storage/emulated/0/DCIM/a.jpg', _roots), isTrue);
    expect(underRoot('/storage/emulated/0', _roots), isTrue);
    expect(underRoot('/storage/1A2B-3C4D/Pictures/b.png', _roots), isTrue);
    expect(underRoot('/storage/emulated/0extra/a.jpg', _roots), isFalse,
        reason: 'a sibling folder that only shares a prefix is not inside');
    expect(underRoot('/data/local/tmp/a.jpg', _roots), isFalse);
  });

  test('hidden folders and the app\'s own folders are skipped as before', () {
    expect(hiddenPath('/storage/emulated/0/DCIM/.thumbnails/a.jpg', appData: notAppData),
        isTrue);
    expect(hiddenPath('/storage/emulated/0/DCIM/a.jpg', appData: notAppData), isFalse);
    expect(
        hiddenPath('/storage/emulated/0/Android/data/app/files/a.jpg',
            appData: (p) => p.contains('/Android/data/app/')),
        isTrue,
        reason: 'the app data folders the walk has always skipped');
  });

  test('a photo the store and the walk both know is listed once', () {
    final merged = onePerPath(const [
      StorePhoto('/a/b.jpg', 10, 1000),
      StorePhoto('/a/b.jpg', 20, 2000),
      StorePhoto('/a/c.jpg', 30, 1500),
    ]);
    expect(merged.length, 2);
    final b = merged.firstWhere((p) => p.path == '/a/b.jpg');
    expect(b.size, 20, reason: 'the newer record wins');
    expect(b.modified, 2000);
  });

  test('the scan asks the store first and falls back to the walk', () {
    final page = File('lib/photos_page.dart').readAsStringSync() +
        File('lib/photos_model.dart').readAsStringSync();
    expect(page, contains('await mediaStorePhotos()'));
    expect(page, contains('fromStore != null && fromStore.isNotEmpty'),
        reason: 'an empty or failed store keeps the walk');
    expect(page, contains('final byPath = <String, PhotoFile>{}'),
        reason: 'no path may be listed twice');
    expect(File('tools/photo_tools.kt').readAsStringSync(),
        contains('"mediaPhotos" -> background(result) { mediaPhotos() }'));
  });
}
