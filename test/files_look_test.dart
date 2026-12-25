import 'dart:io';

import 'package:all_in_one/file_manager_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Classic stays the default, so nothing changes until he picks a look', () {
    expect(FilesLookStore().look, FilesLook.classic);
    expect(FilesLookStore().explorer, isFalse);
    expect(FilesLook.parse(null), FilesLook.classic);
    expect(FilesLook.parse('nope'), FilesLook.classic);
    for (final l in FilesLook.values) {
      expect(FilesLook.parse(l.name), l);
    }
  });

  test('the four new looks have colours and Classic keeps the app\'s', () {
    expect(FilesPalette.of(FilesLook.classic), isNull);
    expect(FilesLook.values.where((l) => FilesPalette.of(l) != null), hasLength(4));
    expect(FilesPalette.of(FilesLook.pureMono)!.dark, isTrue);
  });

  test('a file\'s badge says its type', () {
    Entry e(String name) => Entry('/x/$name', false, 1, DateTime(2026));
    expect(badgeOf(e('contract.pdf')).$2, 'PDF');
    expect(badgeOf(e('bab.apk')).$2, 'APK');
    expect(badgeOf(e('song.mp3')).$2, 'MP3');
    expect(badgeOf(e('a.jpeg')).$2, 'JPEG');
    expect(badgeOf(e('noextension')).$2, '');
  });

  testWidgets('every look draws the home and a folder without overflowing',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('fl_');
    addTearDown(() => root.deleteSync(recursive: true));
    Directory('${root.path}/Download/Telegram').createSync(recursive: true);
    File('${root.path}/Download/contract.pdf').writeAsStringSync('x');
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    for (final look in FilesLook.values) {
      await tester.runAsync(() => filesLookStore.set(look: look, explorer: true));
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
            key: ValueKey(look), home: FileManagerPage(root: root.path)));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: look.name);
      expect(find.text('Download'), findsWidgets);
      await tester.runAsync(() async {
        await tester.tap(find.text('Download').last);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: '${look.name} inside a folder');
      expect(find.byType(FolderCard), findsOneWidget, reason: look.name);
      expect(find.byType(FileTypeBadge), findsOneWidget, reason: look.name);
    }
    await tester.runAsync(() => filesLookStore.set(look: FilesLook.classic, explorer: false));
  });
}
