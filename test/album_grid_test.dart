import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/album_grid.dart';
import 'package:all_in_one/photos_page.dart';

/// The album grid: equal tiles, even gaps, nothing past the padding, and a
/// pinch that changes how many columns fit.

void main() {
  final page = File('lib/photos_page.dart').readAsStringSync();

  Widget host(Widget child) => MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(body: child),
      );

  Widget grid({int count = 12, double size = 0.35, ValueChanged<double>? onSize}) =>
      host(AlbumGrid(
        count: count,
        size: size,
        onSize: onSize,
        tileBuilder: (context, i, width) => AlbumTile(
          width: width,
          picture: const ColoredBox(color: Colors.teal),
          name: Text(i == 3 ? 'A very long album name that would wrap' : 'Album $i',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          count: const Text('12 photos',
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ));

  Future<void> setSize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  test('the icon size picks the column count', () {
    expect(albumColumns(336, 0.35), 3, reason: 'three across at his width');
    expect(albumColumns(336, 1.0), 2, reason: 'bigger tiles, fewer columns');
    expect(albumColumns(336, 0.0), 5, reason: 'smaller tiles, more columns');
  });

  test('the page draws its albums with the shared grid', () {
    expect(page, contains('return AlbumGrid('));
    expect(page, contains('tileBuilder: (context, i, tileWidth)'));
    expect(page, isNot(contains('childAspectRatio')),
        reason: 'a ratio cannot know the caption height, so tiles overflowed');
  });

  test('the grid is driven by the icon size of what is on screen', () {
    expect(page, contains('size: v.size,'));
    expect(page, contains('onSize: (x) => photoView.update((v) => v.size = x),'),
        reason: 'a pinch writes the size of the scope it happened in');
    expect(page, contains('final tile = 60 + v.size * 190;'),
        reason: 'the album grid and a folder grid measure a tile the same way');
  });

  testWidgets('every tile is the same width and stays inside the padding',
      (tester) async {
    await setSize(tester, const Size(360, 780));
    await tester.pumpWidget(grid());
    await tester.pump();

    final tiles = tester.widgetList<AlbumTile>(find.byType(AlbumTile)).toList();
    expect(tiles.length, 12);
    final w = tiles.first.width;
    for (final t in tiles) {
      expect(t.width, closeTo(w, 0.01), reason: 'one tile width everywhere');
    }
    // The tile on screen is exactly as wide as its column: left edges repeat
    // three times and no tile crosses the right padding.
    final rects = [
      for (var i = 0; i < 9; i++) tester.getRect(find.byType(AlbumTile).at(i)),
    ];
    final lefts = <double>{for (final r in rects) r.left.roundToDouble()};
    expect(lefts.length, 3, reason: 'three columns');
    for (final r in rects) {
      expect(r.right, lessThanOrEqualTo(360 - AlbumGrid.pad + 0.01),
          reason: 'nothing runs past the right edge');
      expect(r.left, greaterThanOrEqualTo(AlbumGrid.pad - 0.01));
    }
    // Rows are evenly spaced: every row starts one tile height plus one gap
    // below the row above it.
    final tops = <double>{for (final r in rects) r.top.roundToDouble()}.toList()
      ..sort();
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i] - tops[i - 1],
          closeTo(rects.first.height + AlbumGrid.gap, 0.51),
          reason: 'equal row spacing');
    }
  });

  testWidgets('a bigger icon size makes fewer, wider tiles', (tester) async {
    await setSize(tester, const Size(360, 780));
    await tester.pumpWidget(grid(size: 0.35));
    await tester.pump();
    int columns() =>
        {for (var i = 0; i < 6; i++) tester.getRect(find.byType(AlbumTile).at(i)).left.round()}
            .length;
    final wide = columns();
    expect(wide, 3);

    await tester.pumpWidget(grid(size: 0.0));
    await tester.pump();
    final narrow = columns();
    expect(narrow, greaterThan(wide), reason: 'the smaller size fits more across');

    await tester.pumpWidget(grid(size: 1.0));
    await tester.pump();
    expect(columns(), lessThan(narrow), reason: 'the bigger size fits fewer across');
  });

  testWidgets('a pinch changes the number of columns', (tester) async {
    await setSize(tester, const Size(360, 780));
    double size = 0.35;
    await tester.pumpWidget(StatefulBuilder(builder: (context, set) {
      return grid(size: size, onSize: (x) => set(() => size = x));
    }));
    await tester.pump();
    int columns() =>
        {for (var i = 0; i < 6; i++) tester.getRect(find.byType(AlbumTile).at(i)).left.round()}
            .length;
    expect(columns(), 3);

    // Two fingers closing together: the tiles shrink and a column is added.
    final a = await tester.startGesture(const Offset(120, 300));
    final b = await tester.startGesture(const Offset(240, 300));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await a.moveBy(const Offset(8, 0));
      await b.moveBy(const Offset(-8, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(columns(), greaterThan(3), reason: 'pinching in fits more across');
    expect(size, lessThan(0.35), reason: 'the pinch moved the icon size, not a private zoom');
    final widths = tester
        .widgetList<AlbumTile>(find.byType(AlbumTile))
        .map((t) => t.width)
        .toList();
    for (final w in widths) {
      expect(w, closeTo(widths.first, 0.01));
    }
  });

  testWidgets('a long name is cut, not wrapped, so rows keep their height',
      (tester) async {
    await setSize(tester, const Size(360, 780));
    await tester.pumpWidget(grid());
    await tester.pump();
    final heights = [
      for (var i = 0; i < 9; i++) tester.getRect(find.byType(AlbumTile).at(i)).height,
    ];
    for (final h in heights) {
      expect(h, closeTo(heights.first, 0.01));
    }
    expect(tester.takeException(), isNull);
  });
}
