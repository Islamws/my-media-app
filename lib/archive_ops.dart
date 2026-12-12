import 'dart:io';
import 'dart:isolate';
import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('allinone/archive');

const _dartExts = ['.tar.gz', '.tar.bz2', '.tar.xz', '.tgz', '.tbz', '.txz', '.tar', '.zip', '.gz'];
const _nativeExts = ['.rar', '.7z'];

String? _archiveExt(String path) {
  final n = path.toLowerCase();
  for (final e in [..._dartExts, ..._nativeExts]) {
    if (n.endsWith(e)) return e;
  }
  return null;
}

/// True for the archive types the app can open (zip, rar, 7z, tar, gz…).
bool canExtract(String path) => _archiveExt(path) != null;

/// "photos.tar.gz" → "photos": the folder name to extract into.
String archiveStem(String name) {
  final e = _archiveExt(name);
  final stem = e == null ? name : name.substring(0, name.length - e.length);
  return stem.isEmpty ? 'Extracted' : stem;
}

/// The result of an extraction.
enum ExtractResult { ok, needPassword, wrongPassword, failed }

class ExtractOutcome {
  final ExtractResult result;
  final String message;
  const ExtractOutcome(this.result, [this.message = '']);
}

/// Extracts [path] into the folder [outDir] (created if needed).
/// rar and 7z go through 7-Zip on Android; the rest is done in Dart.
Future<ExtractOutcome> extractArchive(String path, String outDir, {String? password, int? maxBytes}) async {
  final ext = _archiveExt(path);
  if (ext == null) return const ExtractOutcome(ExtractResult.failed, 'Not an archive');
  if (_nativeExts.contains(ext)) {
    try {
      final r = await _channel.invokeMethod<String>(
          'extract', {'path': path, 'out': outDir, 'password': password, 'maxBytes': maxBytes});
      return switch (r) {
        'ok' => const ExtractOutcome(ExtractResult.ok),
        'password' => const ExtractOutcome(ExtractResult.needPassword),
        'wrongpassword' => const ExtractOutcome(ExtractResult.wrongPassword),
        _ => ExtractOutcome(ExtractResult.failed, r ?? ''),
      };
    } on PlatformException catch (e) {
      return ExtractOutcome(ExtractResult.failed, e.message ?? e.code);
    }
  }
  final r = await Isolate.run(() => _extractDart(path, outDir, ext, password, maxBytes));
  return switch (r) {
    'ok' => const ExtractOutcome(ExtractResult.ok),
    'password' => const ExtractOutcome(ExtractResult.needPassword),
    'wrongpassword' => const ExtractOutcome(ExtractResult.wrongPassword),
    _ => ExtractOutcome(ExtractResult.failed, r),
  };
}

Future<String> _extractDart(String path, String outDir, String ext, String? password, int? maxBytes) async {
  try {
    await Directory(outDir).create(recursive: true);
    if (ext == '.gz') {
      // A single compressed file (not a tar).
      final name = path.split('/').last;
      final out = File('$outDir/${name.substring(0, name.length - 3)}');
      if (maxBytes != null) {
        var total = 0;
        final sink = File(out.path).openWrite();
        try {
          await sink.addStream(File(path).openRead().transform(gzip.decoder).map((bytes) {
            total += bytes.length;
            if (total > maxBytes) throw const FileSystemException('Archive exceeds extraction size limit');
            return bytes;
          }));
        } finally {
          await sink.close();
        }
        return 'ok';
      }
      final input = InputFileStream(path);
      final output = OutputFileStream(out.path);
      try {
        GZipDecoder().decodeStream(input, output);
      } finally {
        await input.close();
        await output.close();
      }
      return 'ok';
    }
    await extractFileToDisk(path, outDir, password: password,
        maxSize: maxBytes, throwOnError: maxBytes == null ? null : true);
    return 'ok';
  } on ArchivePasswordException {
    return password == null ? 'password' : 'wrongpassword';
  } catch (e) {
    return e.toString();
  }
}

/// Puts [paths] (files and folders) into a new zip file [zipPath].
/// With a [password] the zip is AES-encrypted.
Future<void> compressToZip(List<String> paths, String zipPath, {String? password}) =>
    Isolate.run(() async {
      final enc = ZipFileEncoder(password: password);
      enc.create(zipPath);
      try {
        for (final p in paths) {
          if (FileSystemEntity.isDirectorySync(p)) {
            await enc.addDirectory(Directory(p), includeDirName: true);
          } else {
            await enc.addFile(File(p));
          }
        }
      } finally {
        await enc.close();
      }
    });
