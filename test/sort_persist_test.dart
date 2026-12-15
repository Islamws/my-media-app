import 'dart:io';

import 'package:all_in_one/sort_order.dart';
import 'package:flutter_test/flutter_test.dart';

/// The order he picks has to stay picked: across leaving the app, across a
/// restart, and across two screens asking for their saved order at the same
/// moment.

Directory tempDir() {
  final d = Directory.systemTemp.createTempSync('sort-prefs-test');
  addTearDown(() {
    if (d.existsSync()) d.deleteSync(recursive: true);
  });
  return d;
}

void main() {
  setUp(SortPrefs.resetForTest);
  tearDown(SortPrefs.resetForTest);

  test('a chosen order is still there after a restart', () async {
    final dir = tempDir();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    await SortPrefs.set('photos', SortOrder.newest);

    // A restart: everything in memory is gone, the file is not.
    SortPrefs.resetForTest();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    expect(SortPrefs.of('photos'), SortOrder.newest);
  });

  test('each screen keeps its own order', () async {
    final dir = tempDir();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    await SortPrefs.set('photos', SortOrder.newest);
    await SortPrefs.set('videos', SortOrder.largest);
    SortPrefs.resetForTest();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    expect(SortPrefs.of('photos'), SortOrder.newest);
    expect(SortPrefs.of('videos'), SortOrder.largest);
    expect(SortPrefs.of('files'), defaultSort, reason: 'nothing was chosen');
  });

  test('two screens loading at once both get the saved order', () async {
    final dir = tempDir();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    await SortPrefs.set('photos', SortOrder.newest);

    SortPrefs.resetForTest();
    SortPrefs.overrideDir = dir;
    // The bug: the second caller was told "already loaded" before the file was
    // read, so the screen that asked second was handed the default and reset
    // itself. What each caller sees when its own load completes is the test.
    final seen = <SortOrder>[];
    final first = SortPrefs.load().then((_) => seen.add(SortPrefs.of('photos')));
    final second = SortPrefs.load().then((_) => seen.add(SortPrefs.of('photos')));
    await Future.wait([first, second]);
    expect(seen, [SortOrder.newest, SortOrder.newest],
        reason: 'both screens get the saved order, not the default');
  });

  test('the write is on disk the moment the choice returns', () async {
    final dir = tempDir();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    await SortPrefs.set('photos', SortOrder.oldest);
    // No waiting, no flush: the file must already say so, because the app can
    // be killed the moment he leaves it.
    final file = File('${dir.path}/sort.json');
    expect(file.existsSync(), isTrue);
    expect(file.readAsStringSync(), contains('oldest'));
  });

  test('a missing file means the default, not a crash', () async {
    SortPrefs.overrideDir = tempDir();
    await SortPrefs.load();
    expect(SortPrefs.of('photos'), defaultSort);
  });

  test('a damaged file means the default, not a crash', () async {
    final dir = tempDir();
    File('${dir.path}/sort.json').writeAsStringSync('{not json');
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    expect(SortPrefs.of('photos'), defaultSort);
    // And a choice made afterwards still saves.
    await SortPrefs.set('photos', SortOrder.smallest);
    SortPrefs.resetForTest();
    SortPrefs.overrideDir = dir;
    await SortPrefs.load();
    expect(SortPrefs.of('photos'), SortOrder.smallest);
  });

  test('a choice made before the file was read is still saved', () async {
    final dir = tempDir();
    SortPrefs.overrideDir = dir;
    await SortPrefs.set('photos', SortOrder.largest);
    expect(File('${dir.path}/sort.json').readAsStringSync(), contains('largest'));
  });
}
