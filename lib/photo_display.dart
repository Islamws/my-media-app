import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'library.dart' show baseName;

const _photo = MethodChannel('allinone/photo');

const _needsConversion = {'.heic', '.heif'};

/// True for the photo types Flutter cannot draw by itself.
bool needsDisplayCopy(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return false;
  return _needsConversion.contains(path.substring(dot).toLowerCase());
}

final Map<String, Future<String?>> _pending = {};
final Map<String, String?> _done = {};
const _doneLimit = 800;

/// How many times the phone had to decode a picture, and how often the cache
/// answered instead. Used by the performance tests.
int photoDecodeCount = 0;
int photoCacheHits = 0;

void resetPhotoStats() {
  photoDecodeCount = 0;
  photoCacheHits = 0;
}

void _remember(String key, String? value) {
  _done[key] = value;
  if (_done.length <= _doneLimit) return;
  // Forget the oldest quarter rather than growing without limit.
  final drop = _done.keys.take(_done.length - _doneLimit + 200).toList();
  for (final k in drop) {
    _done.remove(k);
  }
}

/// The file name a small copy of [path] is kept under. The photo's modified
/// time is in it, so an edited photo gets a fresh copy and a stale one is never
/// drawn.
String thumbName(String path, int modified, int max) {
  final name = baseName(path).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return '${name}_${modified}_$max';
}

/// The file to draw for [path] when it is already known, without waiting a
/// frame: an ordinary photo is itself, and a copy made before is remembered.
/// The first value says whether the answer is known yet.
(bool, String?) displayCopyNow(String path,
    {int max = 0, bool always = false}) {
  if (!always && !needsDisplayCopy(path)) return (true, path);
  final key = '$path#$max';
  if (_done.containsKey(key)) return (true, _done[key]);
  return (false, null);
}

/// How wide the full-screen viewer decodes a photo: twice the screen, so a
/// zoom stays sharp without decoding the whole picture.
int viewerDecodeWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width *
            MediaQuery.devicePixelRatioOf(context) *
            2)
        .round();

/// Decodes [path] the way the viewer will draw it, before the viewer opens,
/// so the picture is ready on its first frame instead of popping in during
/// the opening animation. Gives up quietly after a short wait.
Future<void> warmViewerPhoto(BuildContext context, String path) async {
  final width = viewerDecodeWidth(context);
  try {
    await Future<void>(() async {
      final shown = await displayCopyOf(path, max: width);
      if (shown == null || !context.mounted) return;
      await precacheImage(
          ResizeImage(FileImage(File(shown)), width: width), context);
    }).timeout(const Duration(milliseconds: 300));
  } catch (_) {
    // A slow or unreadable photo just opens the usual way.
  }
}

/// A small persisted copy of [path] for the grids, decoded at [max] pixels on
/// its long side once and reused after that, so a tile never decodes a
/// full-resolution photo.
Future<String?> thumbOf(String path, int max) =>
    displayCopyOf(path, max: max, always: true);

/// A file the app can draw for [path]. Ordinary photos come back unchanged;
/// HEIC/HEIF photos are turned into a JPEG once (by the phone's own decoder)
/// and that copy is reused, so scrolling does not convert them again.
///
/// Returns null when this phone has no HEIC support at all.
Future<String?> displayCopyOf(String path,
    {int max = 0, bool always = false}) async {
  if (!always && !needsDisplayCopy(path)) return path;
  final key = '$path#$max';
  if (_done.containsKey(key)) {
    photoCacheHits++;
    return _done[key];
  }
  final pending = _pending[key];
  if (pending != null) return pending;
  photoDecodeCount++;
  final future = _convert(path, max);
  _pending[key] = future;
  try {
    final result = await future;
    _remember(key, result);
    return result;
  } finally {
    _pending.remove(key);
  }
}

Future<String?> _convert(String path, int max) async {
  final file = File(path);
  if (!await file.exists()) return null;
  final size = (await file.stat()).modified.millisecondsSinceEpoch;
  final name = thumbName(path, size, max);
  Directory dir;
  try {
    final base = await getApplicationSupportDirectory();
    dir = Directory('${base.path}/display');
    if (!await dir.exists()) await dir.create(recursive: true);
  } catch (_) {
    return null;
  }
  final out = '${dir.path}/$name.jpg';
  if (await File(out).exists()) return out;
  try {
    final result = await _photo
        .invokeMethod<String>('display', {'in': path, 'out': out, 'max': max});
    if (result == 'ok') return out;
  } catch (_) {}
  try {
    if (await File(out).exists()) await File(out).delete();
  } catch (_) {}
  return null;
}

/// Draws any photo the phone can read, HEIC included. Where the phone cannot
/// read it, [onError] (or a plain broken-image icon) shows instead of a tile
/// that never loads.
class SmartPhoto extends StatefulWidget {
  final String path;
  final BoxFit fit;
  final int? cacheWidth;
  final bool gapless;
  final Widget? onError;

  /// What shows for the frame or two before the picture is decoded. A grid
  /// tile wants a solid box; a full-screen viewer wants nothing at all, so the
  /// screen does not flash grey as it opens.
  final Color? placeholder;

  const SmartPhoto(
    this.path, {
    super.key,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.gapless = true,
    this.onError,
    this.placeholder,
  });

  @override
  State<SmartPhoto> createState() => _SmartPhotoState();
}

class _SmartPhotoState extends State<SmartPhoto> {
  String? _shown;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    // When the file to draw is already known, the picture is there on the
    // very first frame. Waiting even one frame left a gap each time a new
    // copy of the photo was built, which is how an opening photo seemed to
    // show twice: once during the opening animation, then again after it.
    final (known, shown) =
        displayCopyNow(widget.path, max: widget.cacheWidth ?? 0);
    if (known) {
      _shown = shown;
      _failed = shown == null;
    } else {
      _resolve();
    }
  }

  @override
  void didUpdateWidget(SmartPhoto old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      _shown = null;
      _failed = false;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final path = widget.path;
    // A tile asks for a small copy: the phone downsamples once and the result
    // is kept on disk, so scrolling never decodes a 48-megapixel picture.
    final px = widget.cacheWidth;
    if (!needsDisplayCopy(path) && (px == null || px <= 0)) {
      if (mounted) setState(() => _shown = path);
      return;
    }
    final copy = await displayCopyOf(path, max: px ?? 0);
    if (!mounted || widget.path != path) return;
    setState(() {
      // A photo Flutter can read itself is still shown if the small copy
      // could not be made; only HEIC really needs the conversion.
      _shown = copy ?? (needsDisplayCopy(path) ? null : path);
      _failed = _shown == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder =
        Container(color: widget.placeholder ?? scheme.surfaceContainerHighest);
    if (_failed) {
      return widget.onError ??
          Container(
            color: scheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: Icon(Icons.broken_image_outlined,
                color: scheme.onSurfaceVariant),
          );
    }
    final path = _shown;
    if (path == null) return placeholder;
    return Image.file(
      File(path),
      fit: widget.fit,
      cacheWidth: widget.cacheWidth,
      gaplessPlayback: widget.gapless,
      filterQuality: FilterQuality.low,
      errorBuilder: (_, __, ___) =>
          widget.onError ??
          Container(
            color: scheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: Icon(Icons.broken_image_outlined,
                color: scheme.onSurfaceVariant),
          ),
    );
  }
}
