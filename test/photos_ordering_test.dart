import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photos_page.dart';
import 'package:all_in_one/sort_order.dart';

/// Ordering lives in the model, worked out once, never inside build.

PhotoFile f(String path, int modified, [int size = 100]) =>
    PhotoFile(path, size, DateTime.fromMillisecondsSinceEpoch(modified));

void main() {
  test('an album is ordered once and kept', () {
    final lib = PhotoLibrary();
    final folder = PhotoFolder('/dcim', [f('/dcim/a.jpg', 100), f('/dcim/b.jpg', 300)]);
    lib.folders = [folder];
    final first = lib.orderedIn(folder, SortOrder.newest);
    expect(first.first.path, '/dcim/b.jpg');
    expect(identical(lib.orderedIn(folder, SortOrder.newest), first), isTrue,
        reason: 'the order is worked out once, not on every build');
    final oldest = lib.orderedIn(folder, SortOrder.oldest);
    expect(oldest.first.path, '/dcim/a.jpg', reason: 'a different order is its own list');
    expect(identical(oldest, first), isFalse);
  });

  test('the albums are ordered once and kept', () {
    final lib = PhotoLibrary();
    lib.folders = [
      PhotoFolder('/a', [f('/a/x.jpg', 100)]),
      PhotoFolder('/b', [f('/b/y.jpg', 900)]),
    ];
    final newest = lib.albumsIn(SortOrder.newest);
    expect(newest.first.path, '/b');
    expect(identical(lib.albumsIn(SortOrder.newest), newest), isTrue);
  });

  test('a change to the library throws the worked-out order away', () {
    final lib = PhotoLibrary();
    final folder = PhotoFolder('/dcim', [f('/dcim/a.jpg', 100)]);
    lib.folders = [folder];
    final before = lib.orderedIn(folder, SortOrder.newest);
    expect(before.length, 1);
    final revision = lib.revision;
    lib.addIndexed(const []); // nothing to add, but the library was asked to change
    lib.remove('/dcim/a.jpg');
    expect(lib.revision, greaterThan(revision), reason: 'the library reports the change');
    final after = lib.orderedIn(folder, SortOrder.newest);
    expect(identical(after, before), isFalse, reason: 'a fresh order after a change');
    expect(after, isEmpty);
  });

  test('the page reads the order instead of sorting in build', () {
    final page = File('lib/photos_page.dart').readAsStringSync();
    final model = File('lib/photos_model.dart').readAsStringSync();
    expect(page, contains('photoLibrary.orderedIn(folder, _sort)'));
    expect(model, contains('List<PhotoFolder> albumsIn(SortOrder order)'));
    expect(page, contains('_allPhotosFor == key'),
        reason: 'the all-photos list is worked out once per library change');
    expect(page, contains('_sortedFor == key'));
    final build = page.substring(page.indexOf('Widget _folderGrid('),
        page.indexOf('Widget _folderGrid(') + 4000);
    expect(build.contains('..sort('), isFalse,
        reason: 'no sorting inside the build path');
  });
}
