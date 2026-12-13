import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/global_search.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('gs_test_');
    File('${root.path}/Holiday in Cairo.jpg').writeAsStringSync('x');
    File('${root.path}/notes.txt').writeAsStringSync('x');
    Directory('${root.path}/sub').createSync();
    File('${root.path}/sub/cairo mix.mp3').writeAsStringSync('x');
    Directory('${root.path}/.AllInOneTrash').createSync();
    File('${root.path}/.AllInOneTrash/cairo deleted.jpg').writeAsStringSync('x');
    File('${root.path}/.hidden_cairo.jpg').writeAsStringSync('x');
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('matches names regardless of case and searches subfolders', () {
    final hits = findFilesIn([root.path], 'CAIRO');
    final names = hits.map((h) => h.path.split('/').last).toList()..sort();
    expect(names, ['Holiday in Cairo.jpg', 'cairo mix.mp3']);
  });

  test('skips the trash and dot files', () {
    final hits = findFilesIn([root.path], 'cairo');
    expect(hits.any((h) => h.path.contains('.AllInOneTrash')), isFalse);
    expect(hits.any((h) => h.path.contains('.hidden_cairo')), isFalse);
  });

  test('an empty query returns nothing', () {
    expect(findFilesIn([root.path], '   '), isEmpty);
  });

  test('stops at the hit limit', () {
    for (var i = 0; i < 20; i++) {
      File('${root.path}/cairo $i.txt').writeAsStringSync('x');
    }
    expect(findFilesIn([root.path], 'cairo', max: 5).length, 5);
  });

  test('a missing root is ignored', () {
    expect(findFilesIn(['/definitely/not/here'], 'cairo'), isEmpty);
  });
}
