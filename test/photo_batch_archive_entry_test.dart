import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Both new features are reachable from where he already is: compress from the
/// Photos selection bar, and browse inside an archive from its menu in Files.

void main() {
  final photos = File('lib/photos_page.dart').readAsStringSync();
  final files = File('lib/file_manager_page.dart').readAsStringSync();
  final page = File('lib/archive_page.dart').readAsStringSync();
  final compress = File('lib/photo_compress.dart').readAsStringSync();

  test('compress is an action in the Photos selection bar', () {
    expect(photos, contains("SelAction(Icons.compress, 'Compress', _compressSelected)"));
    expect(photos, contains('await startPhotoCompress(context, list'));
  });

  test('the batch never touches an original', () {
    expect(compress, contains("-compressed.jpg"));
    expect(compress, contains('uniquePath'), reason: 'an existing copy is never overwritten');
    expect(compress, contains('if (now >= was)'),
        reason: 'a copy that is not smaller is thrown away');
    expect(compress, contains('compressPhoto'), reason: 'the phone encodes it');
  });

  test('browse is a menu line for an archive in Files', () {
    expect(files, contains("item(Icons.folder_open, 'Browse'"));
    expect(files, contains('ArchivePage.open(context, e.path)'));
    expect(files, contains("item(Icons.unarchive_outlined, 'Extract'"),
        reason: 'unpacking everything is still there');
  });

  test('the page pulls one entry and refuses an escaping name', () {
    expect(page, contains('safeArchiveTarget(_target, line.name)'));
    expect(page, contains('extractOneEntry(widget.path, _target, line.name'));
    expect(page, contains('ArchiveUnsafe'));
    expect(page, contains('onTap: line.folder ? null : () => _pull(line)'));
  });

  test('the folder is one next to the archive, reused every time', () {
    expect(page, contains(r"'$parent/${archiveStem(baseName(path))}'"));
  });
}
