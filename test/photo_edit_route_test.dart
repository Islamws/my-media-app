import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photo_editor_page.dart';
import 'package:all_in_one/photos_page.dart';

/// One route in to editing a photo: an "Edit with" list that starts with the
/// app's own editor, then the editors installed on the phone.

void main() {
  final photos = File('lib/photos_page.dart').readAsStringSync();
  final tools = File('lib/photo_tools.dart').readAsStringSync();

  test('the editor screen is opened in exactly one place', () {
    final opens = RegExp(r'PhotoEditorPage\(path:').allMatches(photos).length;
    expect(opens, 1, reason: 'one route, one set of arguments');
  });

  test('all three entry points open the same list', () {
    expect(RegExp(r'editWith\(').allMatches(photos).length, 4,
        reason: 'the definition plus the floating bar, the sheet and the menu');
    expect(photos, contains("PeekAction(Icons.edit_outlined, 'Edit',"));
    expect(photos, contains("('edit', Icons.edit_outlined, 'Edit', null)"));
    expect(photos, contains('case 1: editWith(context, photo.path);'));
    expect(photos, contains("case 'edit':\n        await editWith(context, path);"));
  });

  test('"Edit photo" is not a row of its own any more', () {
    expect(photos, isNot(contains("'Edit photo'")));
  });

  test('the list starts with the app\'s own editor', () {
    final own = photos.indexOf("Text('Mediora',");
    expect(own, greaterThan(0));
    final grid = photos.indexOf('IconGrid(tiles: tiles');
    expect(grid, greaterThan(own), reason: 'the app comes before the apps');
    expect(photos, contains("Text(tr('Primary')"));
    expect(photos, contains('This app'));
    expect(photos, contains('await openPhotoEditor(context, path);'));
  });

  testWidgets('the list opens with the app editor first and it opens the editor',
      (tester) async {
    // No editor apps on this test phone: the list is the app's own editor.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('allinone/photo'),
        (call) async => call.method == 'editors' ? <Map>[] : null);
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
    await tester.pumpAndSettle();

    expect(find.text('Edit with'), findsOneWidget);
    expect(find.text('Mediora'), findsOneWidget);
    expect(find.text('Other apps...'), findsOneWidget);
    final app = tester.getTopLeft(find.text('Mediora')).dy;
    expect(tester.getTopLeft(find.text('Other apps...')).dy, greaterThan(app),
        reason: "the app's editor sits at the top of the list");

    await tester.tap(find.text('Mediora'));
    // The editor shows a spinner while it decodes, so settle is not an option.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PhotoEditorPage), findsOneWidget,
        reason: 'picking the app opens the app editor');
  });
}
