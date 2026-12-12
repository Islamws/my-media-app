import 'dart:io';
import '../lib/storage_scan.dart';

void check(bool ok, String label) {
  if (!ok) throw StateError(label);
}

void main() {
  final root = Directory.systemTemp.createTempSync('storage_analyzer_test');
  try {
    void sample(String path, int size) {
      File('${root.path}/$path')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(size, 0));
    }

    sample('media/one.MP4', 140);
    sample('media/album/a.mp3', 95);
    sample('media/album/a.png', 45);
    sample('docs/manual.pdf', 72);
    sample('docs/data.zip', 82);
    sample('docs/backup.apk', 54);
    sample('other/.hidden', 29);
    Link('${root.path}/docs/shortcut').createSync('${root.path}/media');
    final s = scanStorage(root.path, limit: 3);
    const expected = {
      'Video': 140,
      'Audio': 95,
      'Images': 45,
      'Documents': 72,
      'Archives': 82,
      'Apps': 54,
      'Other': 29
    };
    for (final e in expected.entries) {
      check(s.categories[e.key] == e.value, e.key);
    }
    check(s.fileCount == 7 && s.skipped == 1,
        'links not traversed and hidden counted');
    check(
        s.files.length == 3 &&
            s.files.map((f) => f.bytes).join(',') == '140,95,82',
        'largest files only');
    check(
        s.folders.length == 3 &&
            s.folders.map((f) => f.bytes).join(',') == '280,208,140',
        'recursive folder totals');
    check(s.folders.first.path.endsWith('/media') && s.folders.first.folder,
        'folder target');
    check(
        s.files.first.path.endsWith('/media/one.MP4') && !s.files.first.folder,
        'file target');
    var threw = false;
    try {
      scanStorage('${root.path}/vanished');
    } on FileSystemException {
      threw = true;
    }
    check(threw, 'unmounted volume is an error');
    print('13 storage analyzer checks passed');
  } finally {
    root.deleteSync(recursive: true);
  }
}
