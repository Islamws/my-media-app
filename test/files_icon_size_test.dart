import 'dart:io';

import 'package:all_in_one/file_manager_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Files' Icon size: the usual size is what Files always had, and the
/// smallest and biggest both draw without overflowing, in the list and grid.
void main() {
  test('the usual size is the size Files always had', () {
    expect(FmPrefs.iconSize, 0.25);
    expect(fmListIcon(0.25), 44);
    expect(fmGridTile(0.25), 110);
    expect(fmFolderColumns(0.25), 3);
    expect(fmListIcon(1), greaterThan(fmListIcon(0)));
    expect(fmGridTile(1), greaterThan(fmGridTile(0)));
    expect(fmFolderColumns(1), lessThan(fmFolderColumns(0)));
  });

  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('fm_size_');
    for (final name in ['one', 'two', 'three']) {
      Directory('${root.path}/$name').createSync();
    }
    for (var i = 0; i < 6; i++) {
      File('${root.path}/file $i.txt').writeAsStringSync('x');
    }
  });
  tearDown(() {
    FmPrefs.iconSize = 0.25;
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  for (final grid in [false, true]) {
    for (final size in [0.0, 1.0]) {
      testWidgets('${grid ? 'grid' : 'list'} at size $size draws cleanly', (tester) async {
        FmPrefs.iconSize = size;
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);
        await tester.runAsync(() async {
          await tester.pumpWidget(MaterialApp(home: FileManagerPage(root: root.path, grid: grid)));
          await Future<void>.delayed(const Duration(milliseconds: 400));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('one'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
