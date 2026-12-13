import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/peek.dart';

void main() {
  testWidgets('one More row, at the end, however many actions there are',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('peek_more_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/clip.mp4';
    File(path).writeAsStringSync('x');
    var opened = 0;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showMediaPeek(context,
                  path: path,
                  title: 'clip.mp4',
                  subtitle: '286 MB',
                  video: true,
                  actions: [
                    PeekAction(Icons.play_arrow, 'Play', () {}),
                    PeekAction(Icons.movie_edit, 'Video tools', () {}),
                    PeekAction(Icons.share_outlined, 'Share', () {}),
                    PeekAction(Icons.delete_outline, 'Delete', () {}, danger: true),
                  ],
                  onMore: () async => opened++),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('More'), findsOneWidget);
    // Every action still has exactly one row.
    for (final label in ['Play', 'Video tools', 'Share', 'Delete']) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.ensureVisible(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });

  testWidgets('the peek shows the item and its actions', (tester) async {
    final dir = Directory.systemTemp.createTempSync('peek_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/photo.jpg';
    File(path).writeAsStringSync('x');
    var shared = false;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showMediaPeek(context,
                  path: path,
                  title: 'holiday.jpg',
                  subtitle: '2.0 MB',
                  actions: [
                    PeekAction(Icons.share_outlined, 'Share', () => shared = true),
                    PeekAction(Icons.delete_outline, 'Delete', () {}, danger: true),
                    PeekAction(Icons.drive_file_rename_outline, 'Rename', () {}),
                    PeekAction(Icons.info_outline, 'Details', () {}),
                  ]),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('holiday.jpg'), findsOneWidget);
    expect(find.text('2.0 MB'), findsOneWidget);
    for (final label in ['Share', 'Delete', 'Rename', 'Details']) {
      expect(find.text(label), findsOneWidget);
    }

    // An action runs and closes the peek.
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(shared, isTrue);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets('the rest of the actions sit behind the More row', (tester) async {
    var wallpaper = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showMediaPeek(context,
                  path: '/nope/photo.jpg',
                  title: 'photo.jpg',
                  actions: [PeekAction(Icons.share_outlined, 'Share', () {})],
                  more: [
                    PeekAction(Icons.wallpaper, 'Set as wallpaper',
                        () => wallpaper = true),
                  ]),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Set as wallpaper'), findsNothing);
    expect(find.text('More'), findsOneWidget);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Set as wallpaper'), findsOneWidget);

    await tester.tap(find.text('Set as wallpaper'));
    await tester.pumpAndSettle();
    expect(wallpaper, isTrue);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets('More can hand over to the app\'s own action sheet',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showMediaPeek(context,
                  path: '/nope/clip.mp4',
                  title: 'clip.mp4',
                  video: true,
                  actions: [PeekAction(Icons.play_arrow, 'Play', () {})],
                  onMore: () async {
                    opened = true;
                  }),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
    expect(find.text('Play'), findsNothing);
  });

  testWidgets('tapping outside closes the peek without running anything',
      (tester) async {
    var ran = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showMediaPeek(context,
                  path: '/nope/photo.jpg',
                  title: 'photo.jpg',
                  actions: [
                    PeekAction(Icons.share_outlined, 'Share', () => ran = true),
                  ]),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOneWidget);

    // Tap the dark area above the sheet.
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsNothing);
    expect(ran, isFalse);
  });
}
