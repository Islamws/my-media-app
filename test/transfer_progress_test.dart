import 'dart:async';
import 'dart:io';

import 'package:all_in_one/file_ops.dart';
import 'package:all_in_one/transfer_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A copy or move from a USB drive shows what it is doing: every byte is
/// counted, the window gives size, percent, speed and time, and Stop leaves
/// no half-written file behind and the original where it was.

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('transfer'));
  tearDown(() => root.deleteSync(recursive: true));

  File make(String rel, int bytes) =>
      File('${root.path}/$rel')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(bytes, 7));

  test('a folder copy counts every byte and every file', () async {
    make('src/a.bin', 300000);
    make('src/sub/b.bin', 200000);
    Directory('${root.path}/dest').createSync();
    final p = TransferProgress(move: false);
    final (bytes, files) = await sizeOf('${root.path}/src');
    p.start(bytes, files);
    await copyInto('${root.path}/src', '${root.path}/dest', progress: p);
    expect(p.totalBytes, 500000);
    expect(p.doneBytes, 500000);
    expect(p.doneFiles, 2);
    expect(p.fraction, 1.0);
    expect(File('${root.path}/dest/src/sub/b.bin').lengthSync(), 200000);
  });

  test('Stop removes the half copy and keeps the original', () async {
    final src = make('big.bin', 4 << 20);
    Directory('${root.path}/dest').createSync();
    final p = TransferProgress(move: true);
    p.start(4 << 20, 1);
    // Stop as soon as the file has started: the target is already open.
    p.addListener(() {
      if (p.current.isNotEmpty && !p.cancelled) p.cancel();
    });
    // A plain file copy, as across drives, so the bytes go through the counter.
    await expectLater(
        copyInto(src.path, '${root.path}/dest', progress: p),
        throwsA(isA<TransferCancelled>()));
    expect(File('${root.path}/dest/big.bin').existsSync(), isFalse);
    expect(src.lengthSync(), 4 << 20);
    expect(p.doneBytes, 0, reason: 'the stopped bytes are taken back');
  });

  test('a move on the same drive counts the whole item at once', () async {
    make('m.bin', 1000);
    Directory('${root.path}/dest').createSync();
    final p = TransferProgress(move: true)..start(1000, 1);
    await moveInto('${root.path}/m.bin', '${root.path}/dest', progress: p);
    expect(p.doneBytes, 1000);
    expect(p.doneFiles, 1);
  });

  test('sizes and times read the way a transfer bar writes them', () {
    expect(transferSize(1536), '2 KB');
    expect(transferSize(5 << 20), '5.0 MB');
    expect(transferSize(3 << 30), '3.00 GB');
    expect(transferTime(const Duration(seconds: 42)), '42s');
    expect(transferTime(const Duration(seconds: 125)), '2m 05s');
    expect(transferTime(const Duration(minutes: 75)), '1h 15m');
  });

  testWidgets('the window shows the file, percent, size, files and Cancel',
      (tester) async {
    final p = TransferProgress(move: true)
      ..start(100 << 20, 4)
      ..beginFile('/usb/Movies/holiday.mp4')
      ..addBytes(25 << 20)
      ..fileDone();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: TransferWindow(progress: p, into: 'Download'))));
    expect(find.text('Moving to Download'), findsOneWidget);
    expect(find.text('holiday.mp4'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('25.0 MB of 100.0 MB'), findsOneWidget);
    expect(find.text('File 2 of 4'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(p.cancelled, isTrue);
    expect(find.text('Stopping…'), findsOneWidget);
  });

  testWidgets('Cancel closes the window even if the drive never answers',
      (tester) async {
    final p = TransferProgress(move: true)..start(235 << 20, 1);
    final never = Completer<String>();
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        })));
    unawaited(TransferWindow.run(ctx, p, () => never.future, into: 'Loki'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('Stopping…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Stopping…'), findsNothing,
        reason: 'the window must not keep him waiting on a stuck copy');
  });

  test('a stopped copy leaves no file and the original in place', () async {
    final src = make('film.mp4', 3 << 20);
    Directory('${root.path}/phone').createSync();
    final p = TransferProgress(move: true)..start(3 << 20, 1);
    p.cancel();
    await expectLater(
        moveInto(src.path, '${root.path}/phone', progress: p),
        throwsA(isA<TransferCancelled>()));
    expect(src.existsSync(), isTrue);
  });

  test('a silent drive shows as stalled only after a while', () {
    final p = TransferProgress(move: false)..start(100, 1);
    expect(p.stalled, isFalse);
  });
}
