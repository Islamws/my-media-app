import 'dart:io';

import 'package:all_in_one/drag_select.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Hold and swipe across a grid: everything the finger passes over is ticked,
/// dragging back unticks it, and a short drag scrolls instead of selecting.

void main() {
  late List<String> entered;
  late int began;
  late ScrollController scroll;

  Widget grid({int count = 40, bool enabled = true}) {
    return MaterialApp(
      home: Scaffold(
        body: DragSelectArea(
          controller: scroll,
          enabled: enabled,
          onBegin: () => began++,
          onEnter: entered.add,
          child: GridView.builder(
            controller: scroll,
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
            ),
            itemCount: count,
            itemBuilder: (context, i) => DragSelectItem(
              id: 'item$i',
              child: ColoredBox(
                color: const Color(0xFF335577),
                child: Center(child: Text('$i')),
              ),
            ),
          ),
        ),
      ),
    );
  }

  setUp(() {
    entered = [];
    began = 0;
    scroll = ScrollController();
  });

  testWidgets('a hold then a swipe ticks everything the finger crosses',
      (tester) async {
    tester.view.physicalSize = const Size(720, 900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(grid());
    await tester.pump();

    final g = await tester.startGesture(tester.getCenter(find.text('0')));
    await tester.pump(const Duration(milliseconds: 700));
    expect(began, 1, reason: 'the long press turned selection on');
    expect(entered, ['item0'], reason: 'the item under the finger comes first');

    for (final n in ['1', '2', '4']) {
      await g.moveTo(tester.getCenter(find.text(n)));
      await tester.pump();
    }
    await g.up();
    await tester.pump();
    expect(entered, ['item0', 'item1', 'item2', 'item4']);
    expect(scroll.offset, 0, reason: 'a drag that selects never scrolls the grid');
  });

  testWidgets('dragging back over an item hands it to the toggle again',
      (tester) async {
    tester.view.physicalSize = const Size(720, 900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(grid());
    await tester.pump();

    final g = await tester.startGesture(tester.getCenter(find.text('0')));
    await tester.pump(const Duration(milliseconds: 700));
    for (final n in ['1', '2', '1', '0']) {
      await g.moveTo(tester.getCenter(find.text(n)));
      await tester.pump();
    }
    await g.up();
    await tester.pump();
    expect(entered, ['item0', 'item1', 'item2', 'item1', 'item0'],
        reason: 'each time the finger comes back, that item is toggled again');
  });

  testWidgets('a short drag scrolls and does not select', (tester) async {
    tester.view.physicalSize = const Size(720, 900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(grid());
    await tester.pump();

    await tester.drag(find.text('4'), const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(began, 0, reason: 'no long press, no selection');
    expect(entered, isEmpty);
    expect(scroll.offset, greaterThan(0), reason: 'the grid scrolled instead');
  });

  testWidgets('the grid scrolls while the finger waits at the bottom edge',
      (tester) async {
    tester.view.physicalSize = const Size(720, 900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(grid(count: 120));
    await tester.pump();

    final g = await tester.startGesture(tester.getCenter(find.text('0')));
    await tester.pump(const Duration(milliseconds: 700));
    // Hold near the bottom edge.
    await g.moveTo(const Offset(180, 430));
    await tester.pump(const Duration(milliseconds: 200));
    final moved = scroll.offset;
    expect(moved, greaterThan(0), reason: 'the edge scrolled the grid');
    await g.up();
    await tester.pump();
    final after = scroll.offset;
    await tester.pump(const Duration(milliseconds: 200));
    expect(scroll.offset, after, reason: 'the scrolling stops when the finger lifts');
  });

  testWidgets('with the area off, a long press does nothing', (tester) async {
    tester.view.physicalSize = const Size(720, 900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(grid(enabled: false));
    await tester.pump();
    final g = await tester.startGesture(tester.getCenter(find.text('0')));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(tester.getCenter(find.text('1')));
    await tester.pump();
    await g.up();
    expect(began, 0);
    expect(entered, isEmpty);
  });

  group('every grid that can select uses it', () {
    for (final (name, path) in [
      ('photos', 'lib/photos_page.dart'),
      ('videos', 'lib/video_page.dart'),
      ('files', 'lib/file_manager_page.dart'),
      ('music', 'lib/music_page.dart'),
    ]) {
      test(name, () {
        final src = File(path).readAsStringSync();
        expect(src, contains('DragSelectArea('), reason: '$name wraps its grid');
        expect(src, contains('DragSelectItem('), reason: '$name marks its items');
        expect(src, contains("import 'drag_select.dart';"));
      });
    }

    test('the photo and video tiles no longer take the long press themselves', () {
      final photos = File('lib/photos_page.dart').readAsStringSync();
      final videos = File('lib/video_page.dart').readAsStringSync();
      expect(photos, isNot(contains('onLongPress: () => _selecting ? _toggle(path) : peek(photo)')));
      expect('onLongPress: () => longPress(i)'.allMatches(videos).length, 1,
          reason: 'only the list row keeps it; the grid tile hands the hold to the drag');
    });

    test('Files keeps its drag-to-a-folder until a selection is on', () {
      final files = File('lib/file_manager_page.dart').readAsStringSync();
      expect(files, contains('enabled: _selecting'),
          reason: 'lifting a file to drop it in a folder still wins otherwise');
    });
  });
}
