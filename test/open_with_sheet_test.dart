import 'dart:typed_data';

import 'package:all_in_one/open_with_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tapping a file offers his own viewer first, then every app on the phone
/// that can open that kind of file, each with its icon.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('allinone/open-with');
  final calls = <MethodCall>[];

  void mock(List<Map<String, dynamic>> apps) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'appsForMime') return apps;
      return null;
    });
  }

  setUp(() {
    calls.clear();
    mock(const []);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('a workbook is asked for as a workbook', () {
    expect(mimeForPath('/x/تقرير.xlsx'), contains('spreadsheetml'));
    expect(mimeForPath('/x/letter.docx'), contains('wordprocessingml'));
    expect(mimeForPath('/x/deck.pptx'), contains('presentationml'));
    expect(mimeForPath('/x/scan.pdf'), 'application/pdf');
    expect(mimeForPath('/x/unknown.zzz'), '*/*');
  });

  test('the apps come back with their names and icons', () async {
    mock([
      {'package': 'com.google.android.apps.docs.editors.sheets', 'label': 'Sheets', 'icon': Uint8List.fromList([1, 2, 3])},
      {'package': 'com.hihonor.docs', 'label': 'Honor Docs', 'icon': null},
      {'label': 'no package'},
    ]);
    final apps = await appsForMime(mimeForPath('/x/a.xlsx'));
    expect(apps.map((a) => a.label).toList(), ['Sheets', 'Honor Docs']);
    expect(apps.first.icon, isNotNull);
    expect(apps.last.icon, isNull);
  });

  test('picking an app hands it the file and the mime', () async {
    mock(const []);
    final problem = await openWithPackage(
        '/x/a.xlsx', 'com.google.android.apps.docs.editors.sheets', mimeForPath('/x/a.xlsx'));
    expect(problem, isNull);
    final call = calls.firstWhere((c) => c.method == 'openWith');
    expect(call.arguments['package'], 'com.google.android.apps.docs.editors.sheets');
    expect(call.arguments['path'], '/x/a.xlsx');
    expect(call.arguments['mime'], contains('spreadsheetml'));
  });

  test('an app that has gone says so instead of doing nothing', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'missing');
    });
    final problem = await openWithPackage('/x/a.xlsx', 'gone.app', 'text/csv');
    expect(problem, contains('not installed'));
  });

  testWidgets('the sheet lists his viewer first, then the apps', (tester) async {
    mock([
      {'package': 'com.google.android.apps.docs.editors.sheets', 'label': 'Sheets', 'icon': null},
      {'package': 'com.hihonor.docs', 'label': 'Honor Docs', 'icon': null},
    ]);
    var openedHere = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showOpenWithSheet(context,
                path: '/x/تقرير.xlsx',
                openHere: () => openedHere++),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Open in Mediora'), findsOneWidget);
    expect(find.text('Sheets'), findsOneWidget);
    expect(find.text('Honor Docs'), findsOneWidget);
    final here = tester.getTopLeft(find.text('Open in Mediora')).dy;
    final sheets = tester.getTopLeft(find.text('Sheets')).dy;
    expect(here, lessThan(sheets), reason: 'his own viewer is the first row');

    await tester.tap(find.text('Open in Mediora'));
    await tester.pumpAndSettle();
    expect(openedHere, 1);
  });
}
