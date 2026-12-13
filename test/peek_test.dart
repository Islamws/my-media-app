import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/peek.dart';

void main() {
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
