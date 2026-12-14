import 'dart:io';

import 'package:all_in_one/drag_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// These are real gestures at phone size, not calls into the callbacks: a long
/// press that turns into a move has to travel through the same recognizers a
/// finger does, or the test proves nothing about a real phone.

void main() {
  Widget harness({
    required void Function(List<String>) onDrop,
    required VoidCallback onLift,
    bool folderAccepts = true,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            height: 640,
            child: Column(
              children: [
                DraggableTile(
                  key: const Key('file'),
                  paths: const ['/tmp/a.txt'],
                  label: 'a.txt',
                  onLift: onLift,
                  child: const SizedBox(
                    width: 120,
                    height: 120,
                    child: Card(child: Center(child: Text('a.txt'))),
                  ),
                ),
                const SizedBox(height: 40),
                FolderDropTarget(
                  key: const Key('folder'),
                  accepts: (p) => folderAccepts,
                  onDrop: onDrop,
                  child: const SizedBox(
                    width: 120,
                    height: 120,
                    child: Card(child: Center(child: Text('Folder'))),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the press selects and lifts, and the move lands on the folder',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final dropped = <List<String>>[];
    var lifted = 0;
    await tester.pumpWidget(harness(onDrop: dropped.add, onLift: () => lifted++));

    final gesture =
        await tester.startGesture(tester.getCenter(find.byKey(const Key('file'))));
    // Past the long-press delay, without moving: the tile has to be selected
    // and lifted at this point, not merely held.
    await tester.pump(const Duration(milliseconds: 650));
    expect(lifted, 1, reason: 'the same press selects and lifts');
    expect(dropped, isEmpty);

    await gesture.moveTo(tester.getCenter(find.byKey(const Key('folder'))));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(dropped.length, 1);
    expect(dropped.single, ['/tmp/a.txt']);
  });

  testWidgets('a lift put back down on nothing drops nothing', (tester) async {
    final dropped = <List<String>>[];
    var lifted = 0;
    await tester.pumpWidget(harness(onDrop: dropped.add, onLift: () => lifted++));

    final gesture =
        await tester.startGesture(tester.getCenter(find.byKey(const Key('file'))));
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(lifted, 1, reason: 'it was still selected by the press');
    expect(dropped, isEmpty);
  });

  testWidgets('a folder that refuses the file gets nothing', (tester) async {
    final dropped = <List<String>>[];
    await tester.pumpWidget(harness(
      onDrop: dropped.add,
      onLift: () {},
      folderAccepts: false,
    ));

    final gesture =
        await tester.startGesture(tester.getCenter(find.byKey(const Key('file'))));
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveTo(tester.getCenter(find.byKey(const Key('folder'))));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(dropped, isEmpty);
  });

  testWidgets('a tile whose child has its own tap still drags', (tester) async {
    final dropped = <List<String>>[];
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DraggableTile(
              key: const Key('file'),
              paths: const ['/tmp/b.txt'],
              onLift: () {},
              child: InkWell(
                onTap: () => taps++,
                child: const SizedBox(
                    width: 120, height: 120, child: Card(child: Text('b.txt'))),
              ),
            ),
            const SizedBox(height: 40),
            FolderDropTarget(
              key: const Key('folder'),
              onDrop: dropped.add,
              child: const SizedBox(
                  width: 120, height: 120, child: Card(child: Text('Folder'))),
            ),
          ]),
        ),
      ),
    ));

    final gesture =
        await tester.startGesture(tester.getCenter(find.byKey(const Key('file'))));
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveTo(tester.getCenter(find.byKey(const Key('folder'))));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(dropped.single, ['/tmp/b.txt']);
    expect(taps, 0, reason: 'a drag is not a tap');
  });

  testWidgets('inside a scrolling grid the drag still wins over the scroll',
      (tester) async {
    final dropped = <List<String>>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GridView.count(
          crossAxisCount: 3,
          childAspectRatio: 0.8,
          children: [
            DraggableTile(
              key: const Key('file'),
              paths: const ['/tmp/c.txt'],
              onLift: () {},
              child: const Card(child: Center(child: Text('c.txt'))),
            ),
            for (var i = 0; i < 7; i++)
              FolderDropTarget(
                key: Key('folder$i'),
                onDrop: dropped.add,
                child: Card(child: Center(child: Text('f$i'))),
              ),
          ],
        ),
      ),
    ));

    final gesture =
        await tester.startGesture(tester.getCenter(find.byKey(const Key('file'))));
    await tester.pump(const Duration(milliseconds: 650));
    // A flick shape: the grid must not read this as a scroll.
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(tester.getCenter(find.byKey(const Key('folder2'))));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(dropped.single, ['/tmp/c.txt']);
  });

  test('no screen hand-rolls a drag next to its own long press', () {
    // The bug he hit: an InkWell that owns a long press sitting inside a
    // LongPressDraggable. The long press wins the gesture, the drag never
    // starts, and the file never moves. Screens must go through DraggableTile,
    // which owns the long press itself.
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('drag_drop.dart')) continue;
      if (f.readAsStringSync().contains('LongPressDraggable')) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty,
        reason: 'use DraggableTile from lib/drag_drop.dart in these files');
  });
}
