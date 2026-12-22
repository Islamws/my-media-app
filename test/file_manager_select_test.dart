import 'dart:io';

import 'package:all_in_one/file_manager_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The File Manager pointed at a real folder, driven by real taps and holds at
/// phone size: this is the screen he actually uses, not a stand-in.
///
/// The page lists a real directory, so the listing and the move need real time
/// to run; runAsync gives it that, and pumpAndSettle is no use while a progress
/// bar is spinning.

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('fm_');
    for (final name in ['one', 'two', 'three']) {
      Directory('${root.path}/$name').createSync();
    }
    File('${root.path}/a.txt').writeAsStringSync('a');
    File('${root.path}/b.txt').writeAsStringSync('b');
  });

  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> pumpManager(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: FileManagerPage(root: root.path)));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> hold(WidgetTester tester, String name) async {
    await tester.longPress(find.text(name));
    await settle(tester);
  }

  testWidgets('three folders in a row all stay selected', (tester) async {
    await pumpManager(tester);
    expect(find.text('one'), findsOneWidget, reason: 'the folder list is up');

    await hold(tester, 'one');
    expect(find.textContaining('1 selected'), findsOneWidget);

    await hold(tester, 'two');
    expect(find.textContaining('2 selected'), findsOneWidget,
        reason: 'the second press must add, not replace');

    await hold(tester, 'three');
    expect(find.textContaining('3 selected'), findsOneWidget,
        reason: 'a third folder must still be selectable');
  });

  testWidgets('folders and files mix in one selection', (tester) async {
    await pumpManager(tester);

    await hold(tester, 'one');
    await hold(tester, 'a.txt');
    await hold(tester, 'two');

    expect(find.textContaining('3 selected'), findsOneWidget);
  });

  testWidgets('a selected tile that is tapped again leaves the selection',
      (tester) async {
    await pumpManager(tester);

    await hold(tester, 'one');
    await hold(tester, 'two');
    await tester.tap(find.text('one'));
    await settle(tester);

    expect(find.textContaining('1 selected'), findsOneWidget);
  });

  testWidgets('a drag moves the file into the folder it is dropped on',
      (tester) async {
    await pumpManager(tester);

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('a.txt')));
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveTo(tester.getCenter(find.text('two')));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    // The move first adds up the size for the transfer window, so it takes a
    // few more turns of the real clock than a bare rename.
    for (var i = 0; i < 10 && !File('${root.path}/two/a.txt').existsSync(); i++) {
      await settle(tester);
    }
    await settle(tester);

    expect(File('${root.path}/two/a.txt').existsSync(), isTrue,
        reason: 'the file must have moved into the folder');
    expect(File('${root.path}/a.txt').existsSync(), isFalse,
        reason: 'a move leaves no original behind');
  });

  testWidgets('in the grid a held folder is selected and never opened',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
          MaterialApp(home: FileManagerPage(root: root.path, grid: true)));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // A real hold, longer than the long-press timeout, then a lift.
    final gesture =
        await tester.startGesture(tester.getCenter(find.text('one')));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await settle(tester);

    expect(find.textContaining('1 selected'), findsOneWidget,
        reason: 'the hold selects the folder');
    expect(find.text('two'), findsOneWidget,
        reason: 'the lift must not have opened the folder');
    expect(find.text('three'), findsOneWidget);

    // And a second folder still adds.
    final second =
        await tester.startGesture(tester.getCenter(find.text('two')));
    await tester.pump(const Duration(milliseconds: 700));
    await second.up();
    await settle(tester);
    expect(find.textContaining('2 selected'), findsOneWidget);
  });

  testWidgets('a held file is selected and never opened', (tester) async {
    await pumpManager(tester);

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('a.txt')));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await settle(tester);

    expect(find.textContaining('1 selected'), findsOneWidget);
    expect(find.text('b.txt'), findsOneWidget,
        reason: 'a hold must not open the file');
  });
}
