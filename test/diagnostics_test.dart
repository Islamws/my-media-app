import 'package:all_in_one/diagnostics.dart';
import 'package:all_in_one/resume_store.dart' show DebugLog;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the report carries the build, the errors and the steps', () async {
    ErrorLog.entries.clear();
    RecentActions.lines.clear();
    ErrorLog.add('boom while opening a folder', StackTrace.current);
    RecentActions.note('opened File Manager');

    final text = await diagnosticsText();
    expect(text, contains('Build:'));
    expect(text, contains('Android:'));
    expect(text, contains('boom while opening a folder'));
    expect(text, contains('opened File Manager'));
  });

  test('the report carries the newest activity, not the oldest', () async {
    DebugLog.lines
      ..clear()
      ..addAll([for (var i = 0; i < 100; i++) 'line $i']);
    final text = await diagnosticsText();
    expect(text, contains('line 99'));
    expect(text, isNot(contains('line 0\n')));
  });

  test('the errors are a ring buffer, newest kept', () {
    ErrorLog.entries.clear();
    for (var i = 0; i < 80; i++) {
      ErrorLog.add('error $i');
    }
    expect(ErrorLog.entries.length, lessThanOrEqualTo(40));
    expect(ErrorLog.entries.last, contains('error 79'));
    expect(ErrorLog.entries.first, isNot(contains('error 0')));
  });

  testWidgets('one switch puts the bug button in any top bar', (tester) async {
    reportButtonVisible.value = false;
    addTearDown(() => reportButtonVisible.value = false);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        appBar: null,
        body: Row(children: [ReportAction()]),
      ),
    ));
    expect(find.byIcon(Icons.bug_report), findsNothing);

    reportButtonVisible.value = true;
    await tester.pump();
    expect(find.byIcon(Icons.bug_report), findsOneWidget);

    reportButtonVisible.value = false;
    await tester.pump();
    expect(find.byIcon(Icons.bug_report), findsNothing);
  });

  testWidgets('the sheet offers Copy and Share and shows the text',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: DiagnosticsSheet(text: 'Build: 9\nAndroid: 14\nboom'),
      ),
    ));
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
  });
}
