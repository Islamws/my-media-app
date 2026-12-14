import 'dart:io';

import 'package:all_in_one/storage_migration.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renaming the app's visible folders must never lose or duplicate a file:
/// anything in the old folder is moved, identical copies collapse to one, and
/// two different files with the same name both survive.

late Directory root;
Directory oldDir() => Directory('${root.path}/Documents/All in One');
Directory newDir() => Directory('${root.path}/Documents/Mediora');

void main() {
  setUp(() {
    root = Directory.systemTemp.createTempSync('migrate-test');
  });
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('a file only in the old folder is moved, and the folder goes away',
      () async {
    oldDir().createSync(recursive: true);
    File('${oldDir().path}/invoice.pdf').writeAsStringSync('pdf');
    final moved = await StorageMigration.merge(oldDir(), newDir());
    expect(moved, 1);
    expect(File('${newDir().path}/invoice.pdf').readAsStringSync(), 'pdf');
    expect(oldDir().existsSync(), isFalse, reason: 'an empty old folder goes');
  });

  test('the same file in both places collapses to one copy', () async {
    for (final d in [oldDir(), newDir()]) {
      d.createSync(recursive: true);
      File('${d.path}/same.pdf').writeAsStringSync('identical');
    }
    await StorageMigration.merge(oldDir(), newDir());
    final left = Directory(newDir().path).listSync().whereType<File>().toList();
    expect(left.length, 1, reason: 'no duplicate');
    expect(left.single.readAsStringSync(), 'identical');
    expect(oldDir().existsSync(), isFalse);
  });

  test('two different files with one name both survive', () async {
    for (final d in [oldDir(), newDir()]) {
      d.createSync(recursive: true);
    }
    File('${oldDir().path}/clip.mp4').writeAsStringSync('old content');
    File('${newDir().path}/clip.mp4').writeAsStringSync('new content');
    await StorageMigration.merge(oldDir(), newDir());
    final names = Directory(newDir().path)
        .listSync()
        .whereType<File>()
        .map((f) => f.path.split('/').last)
        .toList()
      ..sort();
    expect(names.length, 2, reason: 'nothing is overwritten');
    expect(names, contains('clip.mp4'));
    expect(names.any((n) => n.contains('(from All in One)')), isTrue);
    final kept = Directory(newDir().path)
        .listSync()
        .whereType<File>()
        .map((f) => f.readAsStringSync())
        .toSet();
    expect(kept, {'old content', 'new content'});
  });

  test('nested folders inside the old one come across', () async {
    final nested = Directory('${oldDir().path}/Converted/photo-1')
      ..createSync(recursive: true);
    File('${nested.path}/image.jpg').writeAsStringSync('img');
    await StorageMigration.merge(oldDir(), newDir());
    expect(File('${newDir().path}/Converted/photo-1/image.jpg').readAsStringSync(),
        'img');
  });

  test('running it twice changes nothing the second time', () async {
    oldDir().createSync(recursive: true);
    File('${oldDir().path}/a.pdf').writeAsStringSync('a');
    await StorageMigration.merge(oldDir(), newDir());
    final before = Directory(newDir().path).listSync().length;
    final again = await StorageMigration.merge(oldDir(), newDir());
    expect(again, 0);
    expect(Directory(newDir().path).listSync().length, before);
  });

  test('a missing old folder is not an error', () async {
    expect(await StorageMigration.merge(oldDir(), newDir()), 0);
    expect(newDir().existsSync(), isFalse,
        reason: 'nothing to move means nothing to create');
  });

  test('the hidden storage he relies on is never a migration target', () {
    for (final (from, to) in StorageMigration.pairs) {
      expect(from.contains('AllInOneTrash'), isFalse);
      expect(from.contains('AllInOneHidden'), isFalse);
      expect(to.contains('AllInOneTrash'), isFalse);
      expect(to.contains('AllInOneHidden'), isFalse);
    }
  });

  test('the new folder names carry the new app name', () {
    expect(StorageMigration.pairs.map((p) => p.$2),
        everyElement(contains('Mediora')));
  });
}
