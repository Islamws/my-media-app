import 'dart:async';
import 'dart:io';

import 'package:all_in_one/file_ops.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A file from a USB drive is copied by Android itself (plain 1 MB reads and
/// writes), since reading the drive from Dart stalled and File.copy failed
/// with "Cannot copy file to". The Dart side asks the channel, counts its
/// progress, and tells it to stop on Cancel.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('allinone/file-copy');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('ncopy'));
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    root.deleteSync(recursive: true);
  });

  test('copyInto asks Android to copy and counts every byte', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'copy') {
        final a = call.arguments as Map;
        File(a['src'] as String).copySync(a['dst'] as String);
        return true;
      }
      return 0;
    });
    final src = File('${root.path}/usb.mp4')..writeAsBytesSync(List.filled(5000, 1));
    Directory('${root.path}/phone').createSync();
    final p = TransferProgress(move: false)..start(5000, 1);
    await copyInto(src.path, '${root.path}/phone', progress: p);
    expect(calls, contains('copy'));
    expect(p.doneBytes, 5000);
    expect(p.doneFiles, 1);
    expect(File('${root.path}/phone/usb.mp4').lengthSync(), 5000);
  });

  test('a failed Android copy is reported with its reason, nothing left behind', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'copy') {
        throw PlatformException(code: 'copy', message: 'EIO (I/O error)');
      }
      return 0;
    });
    final src = File('${root.path}/usb.mp4')..writeAsBytesSync([1, 2, 3]);
    Directory('${root.path}/phone').createSync();
    final p = TransferProgress(move: false)..start(3, 1);
    await expectLater(
      copyInto(src.path, '${root.path}/phone', progress: p),
      throwsA(isA<FileSystemException>()
          .having((e) => e.message, 'message', contains('EIO'))),
    );
    expect(File('${root.path}/phone/usb.mp4').existsSync(), isFalse);
    expect(src.existsSync(), isTrue);
  });

  test('Cancel tells Android to stop the copy', () async {
    final calls = <String>[];
    final hold = Completer<bool>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'copy') return hold.future;
      if (call.method == 'cancel') {
        hold.completeError(PlatformException(code: 'cancelled'));
        return true;
      }
      return 0;
    });
    final src = File('${root.path}/usb.mp4')..writeAsBytesSync([1, 2, 3]);
    Directory('${root.path}/phone').createSync();
    final p = TransferProgress(move: false)..start(3, 1);
    final copying = copyInto(src.path, '${root.path}/phone', progress: p);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    p.cancel();
    await expectLater(copying, throwsA(isA<TransferCancelled>()));
    expect(calls, contains('cancel'));
    expect(src.existsSync(), isTrue);
  });

  test('the Android side is registered and copies with plain streams', () {
    final patch = File('tools/patch_android.py').readAsStringSync();
    expect(patch, contains('"allinone/file-copy"'));
    expect(patch, contains("'file_copy.kt'"));
    final kt = File('tools/file_copy.kt').readAsStringSync();
    expect(kt, contains('FileInputStream(src)'));
    expect(kt, contains('stopped.contains(id)'));
    expect(kt, contains('dst.delete()'));
    expect(kt, contains('READ_RETRIES'), reason: 'a dropped read is tried again');
    expect(kt, contains('input.skip('), reason: 'from the byte it stopped at');
    // A flash drive gets its bytes as the count goes, not all at the end.
    // No fdatasync in the middle of a file: on a flash drive each one held
    // the copy up for half a minute. But unpaced writes race into page
    // cache (764 MB in under a second) and then freeze at 0 B/s while the
    // kernel drains dirty pages to the slow drive, so every 32 MB the
    // writer checks pending write-out and, only if the kernel is holding
    // over 96 MB and not draining, syncs once to flush it. The count
    // follows the drive through Android's own Dirty + Writeback figures.
    expect(kt, isNot(contains('SYNC_EVERY')));
    expect(kt, contains('PACE_EVERY = 32L * 1024 * 1024'));
    expect(kt, contains('PACE_PENDING_MAX = 96L * 1024 * 1024'));
    expect(kt, contains('paceWrites(id, output, pacedUpTo, total)'));
    expect(kt, contains('removable && total - pacedUpTo >= PACE_EVERY'),
        reason: 'only drives are paced; the phone itself stays fast');
    expect(kt, contains('"progress" -> result.success(honest(id))'));
    expect(kt, contains('parsePending('));
    // Pending write-out is capped: subtracting the phone's whole page
    // cache pinned the count near zero (171 KB/s, hours left) mid-copy.
    expect(kt, contains('MAX_PENDING_SHOWN'));
    expect(kt, contains('FAT32 limit'),
        reason: 'a file over 4 GB on a FAT32 drive says why');
    // Faster: 4 MB at a time, a reading and a writing thread for big files,
    // and no sync after every small file on a drive (one at the end instead).
    expect(kt, contains('BUFFER = 4 * 1024 * 1024'));
    expect(kt, contains('copyPiped('));
    expect(kt, contains('ArrayBlockingQueue'));
    expect(kt, contains('durable || !removable || size > BUFFER'),
        reason: 'a move still puts every file on the drive before the original goes');
    expect(kt, contains('scheduleDriveSync()'));
    expect(kt, contains('"flush" ->'));
    final ops = File('lib/file_ops.dart').readAsStringSync();
    expect(ops, contains('await _copyCounted(src, target, progress, durable: true);\n    await _delete(src);'));
    expect(ops, contains("'durable': durable"));
    // Screens without a progress window use Android's copier too, never
    // Dart's File.copy, which stalls on a flash drive.
    expect(ops, contains('await _copyFileNative(src, target, durable: durable);'));
    final paste = File('lib/file_clipboard.dart').readAsStringSync();
    expect(paste, contains('await flushDrives();'));
    expect(kt, contains('!dst.absolutePath.startsWith("/storage/emulated/")'),
        reason: 'only drives and cards; the phone itself stays fast');
  });

  test('a copy at 100% waiting on the drive says it is writing, not stuck', () {
    final p = TransferProgress(move: false)
      ..totalBytes = 100
      ..doneBytes = 40;
    expect(p.finishing, isFalse);
    p.doneBytes = 100;
    expect(p.finishing, isTrue);
    final window = File('lib/transfer_window.dart').readAsStringSync();
    expect(window, contains('Writing the last part to the drive'));
  });
}
