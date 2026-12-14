import 'dart:io';

import 'package:all_in_one/file_clipboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Real files on disk, so the paste has to run inside [WidgetTester.runAsync]:
/// plain awaits on real I/O never finish under the test's fake clock.
void main() {
  late Directory root;
  late String from;
  late String to;

  setUp(() {
    root = Directory.systemTemp.createTempSync('clip_');
    from = '${root.path}/from';
    to = '${root.path}/to';
    Directory(from).createSync();
    Directory(to).createSync();
    clearClipboard();
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<BuildContext> pump(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        captured = context;
        return const Scaffold(body: SizedBox.shrink());
      }),
    ));
    return captured;
  }

  testWidgets('copy leaves the original and lands a copy', (tester) async {
    final file = File('$from/a.txt')..writeAsStringSync('hello');
    clipFiles([file.path], cut: false);
    final context = await pump(tester);
    late PasteReport report;
    await tester.runAsync(() async {
      report = await pasteClipboardInto(context, to);
    });
    expect(report.pasted, ['$to/a.txt']);
    expect(File('$to/a.txt').readAsStringSync(), 'hello');
    expect(file.existsSync(), isTrue);
    expect(fileClipboard.value, isNotNull, reason: 'a copy stays on the clipboard');
  });

  testWidgets('cut moves the file and clears the clipboard', (tester) async {
    final file = File('$from/b.txt')..writeAsStringSync('bye');
    clipFiles([file.path], cut: true);
    final context = await pump(tester);
    late PasteReport report;
    await tester.runAsync(() async {
      report = await pasteClipboardInto(context, to);
    });
    expect(report.pasted, ['$to/b.txt']);
    expect(File('$to/b.txt').existsSync(), isTrue);
    expect(file.existsSync(), isFalse, reason: 'the original must be gone');
    expect(fileClipboard.value, isNull);
    // The photo and video libraries follow a move through these pairs: the
    // old path has to stop being listed and the new one has to be.
    expect(report.pairs.length, 1);
    expect(report.pairs.single.key, file.path);
    expect(report.pairs.single.value, '$to/b.txt');
  });

  testWidgets('a taken name asks before anything is overwritten',
      (tester) async {
    File('$from/c.txt').writeAsStringSync('new');
    File('$to/c.txt').writeAsStringSync('old');
    clipFiles(['$from/c.txt'], cut: false);
    final context = await pump(tester);

    late Future<PasteReport> pending;
    await tester.runAsync(() async {
      pending = pasteClipboardInto(context, to);
    });
    await tester.pump();
    expect(find.text('That name is taken'), findsOneWidget);
    expect(File('$to/c.txt').readAsStringSync(), 'old',
        reason: 'nothing is touched while the question is open');

    await tester.tap(find.text('Keep both'));
    await tester.pumpAndSettle();
    late PasteReport report;
    await tester.runAsync(() async {
      report = await pending;
    });
    expect(report.pasted.length, 1);
    expect(report.pasted.single, isNot('$to/c.txt'));
    expect(File('$to/c.txt').readAsStringSync(), 'old');
  });

  testWidgets('a file that vanished is reported, not lost silently',
      (tester) async {
    clipFiles(['$from/ghost.txt'], cut: false);
    expect(fileClipboard.value, isNull,
        reason: 'a path that is not there never enters the clipboard');

    final file = File('$from/later.txt')..writeAsStringSync('x');
    clipFiles([file.path], cut: false);
    file.deleteSync();
    final context = await pump(tester);
    late PasteReport report;
    await tester.runAsync(() async {
      report = await pasteClipboardInto(context, to);
    });
    expect(report.pasted, isEmpty);
    expect(report.notes.single, contains('no longer there'));
  });

  testWidgets('cutting into the same folder changes nothing', (tester) async {
    final file = File('$from/d.txt')..writeAsStringSync('same');
    clipFiles([file.path], cut: true);
    final context = await pump(tester);
    late PasteReport report;
    await tester.runAsync(() async {
      report = await pasteClipboardInto(context, from);
    });
    expect(report.pasted, isEmpty);
    expect(report.notes.single, contains('already in this folder'));
    expect(file.existsSync(), isTrue);
  });
}
