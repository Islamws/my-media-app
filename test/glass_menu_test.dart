import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/glass_sheet.dart';

/// A three-dot menu opens as glass, in place, and still hands back the choice.

void main() {
  testWidgets('the menu opens as glass and returns the picked row', (tester) async {
    String? picked;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
      home: Scaffold(
        appBar: AppBar(actions: [
          GlassMenuButton<String>(
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'sort', child: ListTile(title: Text('Sort'))),
              PopupMenuItem(value: 'view', child: ListTile(title: Text('View'))),
            ],
            onSelected: (v) => picked = v,
          ),
        ]),
        body: const SizedBox.expand(),
      ),
    ));

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Sort'), findsOneWidget);
    expect(find.byType(GlassSheet), findsOneWidget,
        reason: 'the menu is the same glass as the sheets');
    expect(find.byType(BackdropFilter), findsWidgets,
        reason: 'the page behind it is blurred');

    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    expect(picked, 'view');
    expect(find.text('Sort'), findsNothing, reason: 'it closes after a pick');
  });

  testWidgets('a short menu wraps its rows and a long one stops on a row', (tester) async {
    tester.view.physicalSize = const Size(1080, 2100);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    Future<Size> openWith(int rows) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: Scaffold(
          appBar: AppBar(actions: [
            GlassMenuButton<String>(
              itemBuilder: (_) => [
                for (var i = 0; i < rows; i++)
                  PopupMenuItem(
                      value: 'r$i',
                      child: ListTile(leading: const Icon(Icons.circle), title: Text('Row $i'))),
              ],
              onSelected: (_) {},
            ),
          ]),
          body: const SizedBox.expand(),
        ),
      ));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      final size = tester.getSize(find.byType(GlassSheet));
      await tester.tapAt(const Offset(4, 4)); // dismiss
      await tester.pumpAndSettle();
      return size;
    }

    final short = await openWith(3);
    expect(short.height, closeTo(3 * 44, 1),
        reason: 'three rows make a short menu, with no empty space');
    expect(short.width, lessThan(260), reason: 'it fits the longest row, not the screen');

    final long = await openWith(20);
    final screen = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(long.height, lessThanOrEqualTo(screen * 0.6 + 1),
        reason: 'a long menu stops at a comfortable height and scrolls');
    expect(long.height % 44, closeTo(0, 1), reason: 'it ends on a whole row');
  });
}
