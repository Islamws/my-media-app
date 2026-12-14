import 'package:all_in_one/yt_music_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the YouTube tab says the music goes on in the background', (tester) async {
    var closed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: YtMusicBackgroundHint(onClose: () => closed = true),
      ),
    ));

    expect(find.textContaining('keeps playing when you leave the app'), findsOneWidget);
    expect(find.textContaining('notification'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    expect(closed, isTrue);
  });

  testWidgets('the line fits a narrow phone without overflowing', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: YtMusicBackgroundHint()),
    ));
    expect(tester.takeException(), isNull);
  });
}
