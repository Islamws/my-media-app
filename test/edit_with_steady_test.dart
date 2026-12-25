
import 'package:all_in_one/photos_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Edit with" opens at its final size: it used to open small, jump tall with
/// a spinner and shrink again, because the editors were asked for again on
/// every frame of the opening animation.
void main() {
  testWidgets('the sheet never shows a spinner and keeps one height while it opens',
      (tester) async {
    var asked = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('allinone/photo'), (call) async {
      if (call.method != 'editors') return null;
      asked++;
      return <Map>[
        for (final n in ['Gallery', 'Photos', 'Snapseed'])
          {'package': 'app.$n', 'name': n, 'icon': null},
      ];
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('allinone/photo'), null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () => editWith(ctx, '/tmp/not-a-real-photo.jpg'),
              child: const Text('edit'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('edit'));
    // Every frame of the opening animation.
    double? top;
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(CircularProgressIndicator), findsNothing,
          reason: 'frame $i: the apps are there from the start');
      if (find.text('Edit with').evaluate().isNotEmpty && i > 25) {
        final y = tester.getTopLeft(find.text('Edit with')).dy;
        if (top != null) expect(y, top, reason: 'the sheet does not change size once open');
        top = y;
      }
    }
    await tester.pumpAndSettle();
    expect(find.text('Other apps...'), findsOneWidget);
    expect(asked, lessThanOrEqualTo(1), reason: 'the phone is asked once at most');
  });
}
