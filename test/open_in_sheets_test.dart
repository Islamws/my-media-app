import 'dart:io';

import 'package:all_in_one/open_in_sheets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A workbook has to be openable in Google Sheets from the app itself, with
/// one visible row, instead of hoping he finds it inside Android's chooser.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('allinone/open-with');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('it knows what a spreadsheet is', () {
    expect(isSpreadsheet('/x/report.xlsx'), isTrue);
    expect(isSpreadsheet('/x/report.XLS'), isTrue);
    expect(isSpreadsheet('/x/report.csv'), isTrue);
    expect(isSpreadsheet('/x/report.docx'), isFalse);
    expect(isSpreadsheet('/x/photo.jpg'), isFalse);
  });

  test('each spreadsheet type goes as its own mime', () {
    expect(sheetMimeFor('/x/a.xlsx'),
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    expect(sheetMimeFor('/x/a.xls'), 'application/vnd.ms-excel');
    expect(sheetMimeFor('/x/a.csv'), 'text/csv');
  });

  test('it hands the file to Google Sheets by name', () async {
    final file = File('${Directory.systemTemp.createTempSync('sheets').path}/book.xlsx')
      ..writeAsStringSync('x');
    final problem = await openInSheets(file.path);
    expect(problem, isNull);
    expect(calls.single.method, 'openWith');
    expect(calls.single.arguments['package'], sheetsPackage);
    expect(calls.single.arguments['path'], file.path);
    expect(calls.single.arguments['mime'], contains('spreadsheetml'));
  });

  test('a phone without Google Sheets says so', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'missing', message: 'not installed');
    });
    final file = File('${Directory.systemTemp.createTempSync('sheets').path}/b.xlsx')
      ..writeAsStringSync('x');
    final problem = await openInSheets(file.path);
    expect(problem, contains('Google Sheets is not installed'));
  });

  test('a file that has gone does not reach another app', () async {
    final problem = await openInSheets('/storage/emulated/0/gone.xlsx');
    expect(problem, contains('not there any more'));
    expect(calls, isEmpty);
  });
}
