import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:all_in_one/music_hub_page.dart';

/// The hub screen has to appear and every section has to open without an
/// exception, even when nothing on the network answers (the test runner
/// refuses every request).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Files go to a temporary folder instead of the phone.
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('hub_test').path,
    );
    // Nothing is granted, so the screen never tries to scan the phone.
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async => 0,
    );
  });

  testWidgets('the hub shows its four sections and each one opens',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MusicHubPage(isActive: true))));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Radio'), findsOneWidget);
    expect(find.text('Podcasts'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Radio'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('Search stations'), findsOneWidget);
    expect(find.text('Favorites'), findsOneWidget);

    await tester.tap(find.text('Podcasts'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('Search podcasts'), findsOneWidget);
    expect(find.text('Saved episodes'), findsOneWidget);

    // The YouTube section is the web view, which has no platform
    // implementation in a test run, so it is not opened here.

    await tester.tap(find.text('Library'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('Search your songs'), findsOneWidget);
  });
}
