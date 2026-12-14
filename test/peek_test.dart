import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_in_one/nav_bar.dart';
import 'package:all_in_one/diagnostics.dart' show reportButtonVisible;
import 'package:all_in_one/peek.dart';

Future<Uint8List> _tallPng() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 300, 900), Paint()..color = const Color(0xFF335577));
  final image = await recorder.endRecording().toImage(300, 900);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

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

  testWidgets('a tall picture never pushes the bar onto the bottom nav',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('peek_tall_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/tall.png';
    await tester.runAsync(() async {
      File(path).writeAsBytesSync(await _tallPng());
    });

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showMediaPeek(context,
                  path: path,
                  title: 'tall.png',
                  subtitle: '2.0 MB',
                  actions: [
                    PeekAction(Icons.fullscreen, 'Open', () {}),
                    PeekAction(Icons.share_outlined, 'Share', () {}),
                    PeekAction(Icons.delete_outline, 'Delete', () {},
                        danger: true),
                  ]),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));

    final bar = tester.getRect(find.byType(FloatingActionPill));
    final navZone = 640 - (FloatingNavBar.height + 16);
    expect(bar.bottom, lessThanOrEqualTo(navZone),
        reason: 'the peek bar must sit above the app bottom bar');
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

  testWidgets('the card offers a report whatever the switch says',
      (tester) async {
    // The switch is off by default and the icon is hidden with it. The card
    // that is broken is exactly where he needs to send a report, so the More
    // sheet must always carry one.
    reportButtonVisible.value = false;
    final dir = Directory.systemTemp.createTempSync('peek_report_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/clip.mp4';
    File(path).writeAsStringSync('x');

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showMediaPeek(context,
                  path: path,
                  title: 'clip.mp4',
                  video: true,
                  actions: [PeekAction(Icons.play_arrow, 'Play', () {})],
                  more: [PeekAction(Icons.share_outlined, 'Share', () {})]),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bug_report), findsNothing,
        reason: 'the switch is off, so no icon on the card');

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Report a problem'), findsOneWidget);
  });

  test('the card never clips the video texture', () {
    // A rounded clip over a Texture is composited through an offscreen layer
    // and turns the picture black on some phones while the player keeps
    // running. The card masks its corners instead.
    final source = File('lib/peek.dart').readAsStringSync();
    expect(source, contains('clipBehavior: Clip.none'));
    expect(source, contains('_CornerMask'));
  });
}
