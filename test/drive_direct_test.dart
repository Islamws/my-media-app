import 'dart:io';

import 'package:all_in_one/drive_access.dart';
import 'package:flutter_test/flutter_test.dart';

/// Copies to and from a USB drive open the drive's files directly once he
/// allowed it, skipping the slow layer Android puts in between.
void main() {
  test('a path on a drive is told from one on the phone', () {
    expect(driveOf('/storage/1A2B-3C4D/Movies/a.mp4'), '1A2B-3C4D');
    expect(driveOf('/storage/1A2B-3C4D'), '1A2B-3C4D');
    expect(driveOf('/storage/emulated/0/Movies'), isNull);
    expect(driveOf('/storage/self/primary'), isNull);
    expect(driveOf('/data/x'), isNull);
  });

  test('the copier opens drive files the direct way, and the old way otherwise', () {
    final kt = File('tools/file_copy.kt').readAsStringSync();
    expect(kt, contains('val direct = outputFor(dst)'));
    expect(kt, contains('(direct ?: FileOutputStream(dst)).use'));
    expect(kt, contains('(inputFor(src) ?: FileInputStream(src)).use'));
    expect(kt, contains('if (direct != null) (copied[id] ?: 0L) else dst.length()'));
    final drive = File('tools/drive_access.kt').readAsStringSync();
    expect(drive, contains('DocumentsContract.createDocument('));
    // The mime must match the name, or the provider appends ".bin", the
    // name check fails, and the copy silently goes the slow way.
    expect(drive, contains('mimeFor(file.name)'));
    expect(drive, contains('getMimeTypeFromExtension'));
    expect(drive, contains('DocumentsContract.renameDocument('),
        reason: 'a provider-renamed file gets its name put back');
    expect(drive, contains('takePersistableUriPermission('));
    expect(drive, contains('createOpenDocumentTreeIntent()'));
    expect(drive, contains(r'''DocumentsContract.getDocumentId(uri) != "$uuid:$rel"'''),
        reason: 'a renamed file is not the one meant; it falls back');
    final patch = File('tools/patch_android.py').readAsStringSync();
    expect(patch, contains("'drive_access.kt'"));
    expect(patch, contains('fileCopier.outputFor = { drive.openOutput(it) }'));
    expect(patch, contains('"allinone/drive-access"'));
    expect(patch, contains('driveAccess?.onResult(requestCode, resultCode, data)'));
    final paste = File('lib/file_clipboard.dart').readAsStringSync();
    expect(paste, contains('await offerDirectDriveAccess(context, [destDir, ...?clip?.paths]);'));
  });

  test('Files ⋮ › Test drive speed measures the drive, both ways', () {
    final kt = File('tools/file_copy.kt').readAsStringSync();
    expect(kt, contains('"speedTest" ->'));
    expect(kt, contains('it.fd.sync()'), reason: 'the figure includes the drive really taking it');
    expect(kt, contains('file.delete()'), reason: 'the test file is removed');
    final files = File('lib/file_manager_page.dart').readAsStringSync();
    expect(files, contains("case 'speedtest':"));
    expect(files, contains('showDriveSpeedTest(context, sdRoots)'));
  });

  test('no "waiting for the drive" note while a slow drive is busy', () {
    final window = File('lib/transfer_window.dart').readAsStringSync();
    expect(window, isNot(contains('Waiting for the drive')));
    expect(window, contains('p.stalled && p.finishing'));
  });
}
