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
}
