import 'package:all_in_one/yt_music_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the YouTube tab says plainly what it cannot do', (tester) async {
    var closed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: YtMusicBackgroundHint(onClose: () => closed = true),
      ),
    ));

    expect(find.textContaining('plays only while the app is open'), findsOneWidget);
    expect(find.textContaining('Music tab'), findsOneWidget);
    // Nothing that sounds like a promise of background playback here.
    expect(find.textContaining('background'), findsNothing);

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
