import 'dart:io';

import 'package:flutter/services.dart';

import 'file_ops.dart' show uniquePath;
import 'library.dart' show baseName;
import 'photos_model.dart' show isPhotoPath;

/// Making photos smaller in a batch, without touching the originals.
///
/// The work is done by the phone's own decoder and JPEG encoder (the same one
/// the photo editor saves with), one photo at a time, so a selection of fifty
/// photos neither freezes the screen nor holds fifty bitmaps in memory.

const _photos = MethodChannel('allinone/photo');

/// How hard to squeeze. The number is the JPEG quality the encoder is given.
enum CompressQuality {
  high(88),
  balanced(72),
  small(52);

  final int quality;
  const CompressQuality(this.quality);
}

/// The long side the copy is scaled down to, in pixels. [original] keeps the
/// photo's own size and only re-encodes it.
enum CompressSize {
  original(0),
  px1920(1920),
  px1280(1280),
  px800(800);

  final int maxSide;
  const CompressSize(this.maxSide);
}

/// One photo that came out smaller.
class CompressedPhoto {
  final String from;
  final File to;
  final int before;
  final int after;
  const CompressedPhoto(this.from, this.to, this.before, this.after);
}

/// What a batch did: what it made, what it could not, and the bytes saved.
class CompressOutcome {
  final List<CompressedPhoto> made;
  final List<String> skipped;
  final int before;
  final int after;
  const CompressOutcome(this.made, this.skipped, this.before, this.after);

  int get saved => before - after;
  int get count => made.length;
}

/// The name a smaller copy gets: next to the original, with the quality mark
/// and never over an existing file.
String compressedName(String path) {
  final name = baseName(path);
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  return '$stem-compressed.jpg';
}

/// Where the copy of [path] goes: the same folder, under [compressedName],
/// stepped past anything already there.
String compressedTarget(String path) =>
    uniquePath(File(path).parent.path, compressedName(path));

/// Compresses [paths] one at a time. [onProgress] is called after each photo;
/// [cancelled] is checked between photos, so stopping keeps what is done.
///
/// A photo whose copy would not be smaller is not kept: handing him a
/// "compressed" file that is bigger than the original would be a lie.
Future<CompressOutcome> compressPhotos(
  List<String> paths, {
  CompressQuality quality = CompressQuality.balanced,
  CompressSize size = CompressSize.original,
  void Function(int done, int total)? onProgress,
  bool Function()? cancelled,
  Future<void> Function()? yieldFrame,
}) async {
  final photos = paths.where(isPhotoPath).toList();
  final made = <CompressedPhoto>[];
  final skipped = <String>[];
  var before = 0;
  var after = 0;
  for (var i = 0; i < photos.length; i++) {
    if (cancelled?.call() ?? false) break;
    final path = photos[i];
    final original = File(path);
    final int was;
    try {
      was = await original.length();
    } catch (_) {
      skipped.add(path);
      onProgress?.call(i + 1, photos.length);
      continue;
    }
    final target = compressedTarget(path);
    String result;
    try {
      result = await _photos.invokeMethod<String>('compressPhoto', {
        'in': path,
        'out': target,
        'quality': quality.quality,
        'maxSide': size.maxSide,
      }) ??
          'failed';
    } on PlatformException catch (e) {
      result = e.message ?? 'failed';
    } on MissingPluginException {
      result = 'no-encoder';
    }
    if (result != 'ok') {
      skipped.add(path);
      try {
        final f = File(target);
        if (f.existsSync()) await f.delete();
      } catch (_) {}
      onProgress?.call(i + 1, photos.length);
      continue;
    }
    final now = await File(target).length();
    if (now >= was) {
      // Not smaller: keep the original alone and say so.
      try {
        await File(target).delete();
      } catch (_) {}
      skipped.add(path);
      onProgress?.call(i + 1, photos.length);
      continue;
    }
    made.add(CompressedPhoto(path, File(target), was, now));
    before += was;
    after += now;
    onProgress?.call(i + 1, photos.length);
    if (yieldFrame != null) {
      await yieldFrame();
    } else {
      await Future<void>.delayed(Duration.zero);
    }
  }
  return CompressOutcome(made, skipped, before, after);
}

/// Tells the phone's gallery about the new files, so they show up at once.
Future<void> announcePhotos(List<String> paths) async {
  if (paths.isEmpty) return;
  try {
    await _photos.invokeMethod('mediaScan', {'paths': paths});
  } catch (_) {}
}
