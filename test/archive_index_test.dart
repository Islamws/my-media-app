import 'dart:io';

import 'package:all_in_one/archive_index.dart';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';

/// Looking inside an archive, taking one file out, and the check that stops an
/// entry from being written outside the folder it was told to use.

void main() {
  group('an entry name that points outside is refused', () {
    test('the obvious escapes', () {
      for (final name in [
        '../escape.txt',
        'a/../../escape.txt',
        '/etc/passwd',
        '//server/share/x',
        r'C:\Windows\x',
        r'..\..\escape.txt',
        'a/..',
        '',
      ]) {
        expect(archiveEntryProblem(name), isNotNull, reason: name);
      }
    });

    test('ordinary names are fine', () {
      for (final name in [
        'photo.jpg',
        'folder/photo.jpg',
        './folder/photo.jpg',
        'a/b/c/report.pdf',
        'اسم عربي/صورة.png',
      ]) {
        expect(archiveEntryProblem(name), isNull, reason: name);
      }
    });

    test('the target always stays inside the folder it was given', () {
      final dir = Directory.systemTemp.createTempSync('zip-slip');
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(safeArchiveTarget(dir.path, 'a/b.txt'),
          '${dir.path}/a/b.txt');
      expect(safeArchiveTarget(dir.path, '../out.txt'), isNull);
      expect(safeArchiveTarget(dir.path, '/tmp/out.txt'), isNull);
    });
  });

  group('reading a zip', () {
    late Directory dir;
    late String zipPath;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('archive-test');
      final archive = Archive();
      void add(String name, String body) {
        final bytes = body.codeUnits;
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }
      add('readme.txt', 'hello');
      add('folder/photo.jpg', 'not really a photo');
      add('../escape.txt', 'should never be written outside');
      final out = File('${dir.path}/test.zip');
      out.writeAsBytesSync(ZipEncoder().encode(archive)!);
      zipPath = out.path;
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('it lists what is inside, folders and all', () async {
      final lines = await listArchive(zipPath);
      final names = [for (final l in lines) l.name];
      expect(names, contains('readme.txt'));
      expect(names, contains('folder/photo.jpg'));
      expect(names, contains('../escape.txt'),
          reason: 'listed, but never written');
    });

    test('one entry comes out, and only that one', () async {
      final out = Directory('${dir.path}/out');
      final file = await extractOneEntry(zipPath, out.path, 'folder/photo.jpg');
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), 'not really a photo');
      expect(File('${out.path}/readme.txt').existsSync(), isFalse,
          reason: 'the rest of the archive was not unpacked');
    });

    test('an entry that escapes is refused and nothing is written', () async {
      final out = Directory('${dir.path}/out');
      await expectLater(
        extractOneEntry(zipPath, out.path, '../escape.txt'),
        throwsA(isA<ArchiveUnsafe>()),
      );
      expect(File('${dir.path}/escape.txt').existsSync(), isFalse,
          reason: 'nothing landed outside the folder');
      expect(Directory(out.path).existsSync(), isFalse,
          reason: 'not even the folder was made');
    });
  });

  group('reading a tar.gz', () {
    test('it lists and pulls one entry', () async {
      final dir = Directory.systemTemp.createTempSync('archive-tar');
      addTearDown(() => dir.deleteSync(recursive: true));
      final archive = Archive();
      for (final name in ['one.txt', 'two.txt']) {
        final bytes = '$name body'.codeUnits;
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }
      final tar = TarEncoder().encode(archive);
      final gz = GZipEncoder().encode(tar)!;
      final path = '${dir.path}/bundle.tar.gz';
      File(path).writeAsBytesSync(gz);

      final lines = await listArchive(path);
      expect([for (final l in lines) l.name], containsAll(['one.txt', 'two.txt']));

      final out = Directory('${dir.path}/out');
      final file = await extractOneEntry(path, out.path, 'two.txt');
      expect(file.readAsStringSync(), 'two.txt body');
      expect(File('${out.path}/one.txt').existsSync(), isFalse);
    });
  });
}
