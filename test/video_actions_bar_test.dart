import 'package:all_in_one/video_folder_actions.dart';
import 'package:all_in_one/video_tools_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The video menu is the app's floating bar now: Cut, Copy, Share, Delete,
/// Edit, More, in that order, with everything else behind More.

Future<void> openMenu(WidgetTester tester,
    {double width = 360, VoidCallback? onPlayFeed}) async {
  tester.view.physicalSize = Size(width * 3, 780 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showVideoActions(context, const ['/x/clip.mp4'],
              bytes: 365100000, onSelect: () {}, onSelectAll: () {},
              onPlayFeed: onPlayFeed),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the bar holds six items in his order', (tester) async {
    await openMenu(tester);

    for (final label in ['Cut', 'Copy', 'Share', 'Delete', 'Edit', 'More']) {
      expect(find.text(label), findsOneWidget, reason: '$label is in the bar');
    }
    final x = [for (final l in ['Cut', 'Copy', 'Share', 'Delete', 'Edit', 'More'])
      tester.getCenter(find.text(l)).dx];
    for (var i = 1; i < x.length; i++) {
      expect(x[i], greaterThan(x[i - 1]), reason: 'the order is left to right');
    }
  });

  testWidgets('the six fit the bar at a phone width without overflowing',
      (tester) async {
    await openMenu(tester);
    expect(tester.takeException(), isNull,
        reason: 'no overflow: every label fits the tab it is given');
  });

  testWidgets('the six fit even on a narrow phone', (tester) async {
    await openMenu(tester, width: 320);
    expect(tester.takeException(), isNull);
  });

  testWidgets('More holds the rest and none of the six', (tester) async {
    await openMenu(tester);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();

    expect(find.text('Video tools'), findsOneWidget);
    expect(find.text('Open with another app'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('Add to favourites'), findsOneWidget);

    for (final gone in ['Cut', 'Copy', 'Share', 'Delete', 'Edit']) {
      expect(find.text(gone), findsNothing, reason: '$gone lives in the bar');
    }
  });

  testWidgets('the editor is Edit in the bar, not a tile in Video tools',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showVideoTools(context, '/x/clip.mp4'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Edit in video editor'), findsNothing);
    // Cut video is gone: cutting is the editor's job now.
    expect(find.text('Cut video'), findsNothing);
    for (final tool in ['Compress', 'Crop', 'Extract MP3', 'Add watermark',
      'Remove watermark', 'Rotate']) {
      expect(find.text(tool), findsOneWidget, reason: '$tool is still a tool');
    }
  });

  testWidgets('the feed keeps a door under More for one video', (tester) async {
    var opened = 0;
    await openMenu(tester, onPlayFeed: () => opened++);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Play as a feed'), findsOneWidget);
    await tester.tap(find.text('Play as a feed'));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });

  testWidgets('a sheet with nowhere to go shows no feed row', (tester) async {
    await openMenu(tester);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Play as a feed'), findsNothing);
  });
}
