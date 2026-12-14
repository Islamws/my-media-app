import 'dart:io';

import 'package:all_in_one/file_manager_page.dart';
import 'package:all_in_one/sort_order.dart';
import 'package:all_in_one/sort_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('numbers in names compare as numbers, not as text', () {
    final names = ['10', '2', '1', '15', '3'];
    names.sort(naturalCompare);
    expect(names, ['1', '2', '3', '10', '15']);

    final clips = ['clip 10.mp4', 'clip 2.mp4', 'clip 1.mp4'];
    clips.sort(naturalCompare);
    expect(clips, ['clip 1.mp4', 'clip 2.mp4', 'clip 10.mp4']);
  });

  test('names compare the way a person reads them', () {
    expect(naturalCompare('Apple', 'apple'), lessThan(0),
        reason: 'case alone still has a stable order');
    expect(naturalCompare('apple', 'banana'), lessThan(0));
    expect(naturalCompare('a2', 'a10'), lessThan(0));
    expect(naturalCompare('ep 1', 'ep 1'), 0);
  });

  test('each screen remembers its own order, name first by default', () async {
    SortPrefs.resetForTest();
    await SortPrefs.load();
    expect(SortPrefs.of('videos'), SortOrder.nameNatural);
    expect(SortPrefs.of('photos'), SortOrder.nameNatural);
    expect(SortPrefs.of('files'), SortOrder.nameNatural);

    await SortPrefs.set('videos', SortOrder.longest);
    await SortPrefs.set('photos', SortOrder.smallest);
    expect(SortPrefs.of('videos'), SortOrder.longest);
    expect(SortPrefs.of('photos'), SortOrder.smallest);
    expect(SortPrefs.of('files'), SortOrder.nameNatural,
        reason: 'one screen must not change another');
  });

  testWidgets('the sort sheet offers the orders and returns the pick',
      (tester) async {
    SortOrder? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await showSortSheet(context, current: SortOrder.nameNatural);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    for (final label in [
      'Name',
      'Newest first',
      'Oldest first',
      'Largest first',
      'Smallest first',
      'Longest first',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '$label is offered');
    }

    await tester.tap(find.text('Largest first'));
    await tester.pumpAndSettle();
    expect(picked, SortOrder.largest);
  });

  testWidgets('the file grid lists 1, 2, 10 in that order', (tester) async {
    final root = Directory.systemTemp.createTempSync('sort_fm_');
    addTearDown(() => root.deleteSync(recursive: true));
    for (final n in ['10', '2', '1']) {
      File('${root.path}/$n.txt').writeAsStringSync(n);
    }

    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: FileManagerPage(root: root.path)));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final one = tester.getTopLeft(find.text('1.txt')).dy;
    final two = tester.getTopLeft(find.text('2.txt')).dy;
    final ten = tester.getTopLeft(find.text('10.txt')).dy;
    expect(one, lessThan(two));
    expect(two, lessThan(ten), reason: '10 belongs after 2, not after 1');
  });
}
