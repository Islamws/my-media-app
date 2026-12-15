import 'dart:io';

import 'package:all_in_one/photos_page.dart';
import 'package:all_in_one/sort_order.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Photos page itself has a Sort option now, and it is remembered
/// separately from the order inside an album.

PhotoFile photo(String path, int size, DateTime when) =>
    PhotoFile(path, size, when);

PhotoFolder album(String path, List<PhotoFile> photos) =>
    PhotoFolder(path, photos);

void main() {
  test('albums order by newest, oldest, largest and smallest', () {
    final albums = [
      album('/a', [photo('/a/1.jpg', 10, DateTime(2026, 1, 1))]),
      album('/b', [
        photo('/b/1.jpg', 500, DateTime(2026, 12, 1)),
        photo('/b/2.jpg', 500, DateTime(2026, 12, 2)),
      ]),
      album('/c', [photo('/c/1.jpg', 100, DateTime(2026, 6, 1))]),
    ];
    List<String> order(SortOrder s) =>
        sortedAlbums(albums, s).map((f) => f.path).toList();

    expect(order(SortOrder.newest), ['/b', '/c', '/a']);
    expect(order(SortOrder.oldest), ['/a', '/c', '/b']);
    expect(order(SortOrder.largest), ['/b', '/c', '/a']);
    expect(order(SortOrder.smallest), ['/a', '/c', '/b']);
  });

  test('name order is the natural one, so 2 comes before 10', () {
    final albums = [
      album('/Album 10', [photo('/Album 10/1.jpg', 1, DateTime(2026, 1, 1))]),
      album('/Album 2', [photo('/Album 2/1.jpg', 1, DateTime(2026, 1, 1))]),
    ];
    expect(sortedAlbums(albums, SortOrder.nameNatural).map((f) => f.path).toList(),
        ['/Album 2', '/Album 10']);
  });

  test('the album order is remembered on its own key', () async {
    final dir = Directory.systemTemp.createTempSync('album-sort');
    addTearDown(() => dir.deleteSync(recursive: true));
    SortPrefs.resetForTest();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    await SortPrefs.set('photosAlbums', SortOrder.oldest);
    await SortPrefs.set('photos', SortOrder.newest);

    SortPrefs.resetForTest();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    expect(SortPrefs.of('photosAlbums'), SortOrder.oldest,
        reason: 'the page order survives a restart');
    expect(SortPrefs.of('photos'), SortOrder.newest,
        reason: 'and it does not overwrite the inside-album order');
    SortPrefs.resetForTest();
  });
}

// The row he asked for is in the Photos page's own three-dot menu.
void labelCheck() {
  final source = File('lib/photos_page.dart').readAsStringSync();
  expect(source, contains("title: const Text('Sort by')"));
  expect(source, contains("if (v == 'sort') _pickAlbumSort();"));
}
