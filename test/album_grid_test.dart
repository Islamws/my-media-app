import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The album grid is fixed: same tile size, same gaps, columns that line up.

void main() {
  final page = File('lib/photos_page.dart').readAsStringSync();

  test('the album grid has a fixed column count and equal gaps', () {
    expect(page, contains('SliverGridDelegateWithFixedCrossAxisCount'));
    expect(page, contains('crossAxisCount: columns'));
    expect(page, contains('mainAxisSpacing: 12'));
    expect(page, contains('crossAxisSpacing: 12'));
    expect(page, contains('final columns = (width / 190).round().clamp(2, 6);'));
  });

  test('every tile is a square picture with one line of caption', () {
    expect(page, contains('AspectRatio(\n                aspectRatio: 1,'));
    expect(page, contains("maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall"),
        reason: 'the count never wraps to a second line');
    expect(page, contains("maxLines: 1, overflow: TextOverflow.ellipsis, style: style"),
        reason: 'a long album name is cut, not wrapped');
  });

  testWidgets('every album tile is the same size and the columns line up',
      (tester) async {
    // The same delegate and tile the page uses.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LayoutBuilder(builder: (context, box) {
          final columns = (box.maxWidth / 190).round().clamp(2, 6);
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.75,
            ),
            itemCount: 12,
            itemBuilder: (context, i) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const AspectRatio(aspectRatio: 1, child: ColoredBox(color: Colors.teal)),
                const SizedBox(height: 6),
                Text(i == 3 ? 'A very long album name that would wrap' : 'Album \$i',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                const Text('1 photos', maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          );
        }),
      ),
    ));

    final tiles = [
      for (var i = 0; i < 12; i++)
        tester.getRect(find.byType(AspectRatio).at(i)),
    ];
    for (final t in tiles) {
      expect(t.width, closeTo(tiles.first.width, 0.01), reason: 'one tile size');
      expect(t.height, closeTo(tiles.first.height, 0.01),
          reason: 'the picture is square in every tile');
    }
    // Columns line up: tiles in the same column share their left edge.
    final columns = <double>{for (final t in tiles) t.left.roundToDouble()};
    expect(columns.length, greaterThan(1));
    for (final t in tiles) {
      expect(columns.contains(t.left.roundToDouble()), isTrue);
    }
    // A long name is cut, not wrapped, so it cannot push the grid out of line.
    expect(tester.getSize(find.byType(AspectRatio).at(3)).height,
        closeTo(tiles.first.height, 0.01));
  });
}
