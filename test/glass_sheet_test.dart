import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/glass_sheet.dart';
import 'package:all_in_one/nav_bar.dart';

/// Sheets are glass, and icons sit on a strict grid: same tile, same gaps,
/// whole rows.

void main() {
  Widget wrap(Widget child) => MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: Scaffold(body: Center(child: child)),
      );

  testWidgets('a sheet is made of the floating bar\'s glass', (tester) async {
    await tester.pumpWidget(wrap(const SizedBox(
      width: 300,
      child: GlassSheet(child: SizedBox(height: 120)),
    )));
    expect(find.byType(BackdropFilter), findsOneWidget);
    final blur = tester.widget<BackdropFilter>(find.byType(BackdropFilter)).filter;
    // The bar blurs with sigma 8; the sheet must match it.
    expect(blur.toString(), contains('8'));
    expect(
        find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == const Color(0xA6070811)),
        findsOneWidget,
        reason: 'the same dark fill the floating bar uses');
    expect(find.byType(GlassPill), findsNothing);
  });

  testWidgets('icons sit four across with equal gaps', (tester) async {
    final tiles = [
      for (var i = 0; i < 6; i++) IconTile(label: 'T$i', icon: const SizedBox()),
    ];
    await tester.pumpWidget(wrap(SizedBox(width: 400, child: IconGrid(tiles: tiles))));
    final rects = [for (var i = 0; i < 6; i++) tester.getRect(find.text('T$i'))];

    expect(rects[0].top, rects[3].top, reason: 'four on the first row');
    expect(rects[4].top, greaterThan(rects[0].top), reason: 'the rest wraps');
    expect(rects[4].left, rects[0].left, reason: 'a short last row starts at the left');

    double gap(int a, int b) => rects[b].left - rects[a].right;
    expect(gap(0, 1), closeTo(gap(1, 2), 0.01));
    expect(gap(1, 2), closeTo(gap(2, 3), 0.01));
    expect(rects[4].top - rects[0].top, closeTo(IconGrid.rowPitch, 0.01),
        reason: 'rows are the same height apart');
  });

  test('only whole rows are shown when the grid has to scroll', () {
    expect(IconGrid.wholeRows(IconGrid.rowPitch * 3), 3);
    expect(IconGrid.wholeRows(IconGrid.rowPitch * 3 - 1), 3,
        reason: 'three whole rows still fit in a little less than three rows');
    expect(IconGrid.wholeRows(IconGrid.rowPitch * 2 + IconGrid.spacing), 2);
    expect(IconGrid.wholeRows(double.infinity), greaterThan(1000));
  });

  testWidgets('a tall grid scrolls by whole rows', (tester) async {
    final tiles = [
      for (var i = 0; i < 40; i++) IconTile(label: 'T$i', icon: const SizedBox()),
    ];
    await tester.pumpWidget(wrap(SizedBox(
      width: 400,
      child: IconGrid(tiles: tiles, maxHeight: IconGrid.rowPitch * 2),
    )));
    final scroll = tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView));
    expect(scroll, isNotNull);
    final box = tester.getSize(find.byType(SingleChildScrollView));
    expect(box.height, closeTo(IconGrid.rowPitch * 2 - IconGrid.spacing, 0.01),
        reason: 'exactly two rows tall, so no row is cut in half');
  });
}
