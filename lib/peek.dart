import 'dart:io';

import 'package:flutter/material.dart';

import 'editor/editor_native.dart' show videoPoster;
import 'file_ops.dart' show renameTo;
import 'library.dart' show baseName;
import 'photo_display.dart';
import 'song_actions.dart' show askName;

/// One row in the peek's action menu.
class PeekAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  const PeekAction(this.icon, this.label, this.onTap, {this.danger = false});
}

/// A quick look at a photo or video: the picture large, the actions under it,
/// without opening the viewer. Tapping outside or pressing back closes it.
///
/// The picture comes from the same small copy the grid already made, so the
/// peek is instant instead of decoding the full photo again.
Future<void> showMediaPeek(
  BuildContext context, {
  required String path,
  required String title,
  String? subtitle,
  bool video = false,
  required List<PeekAction> actions,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => PeekSheet(
      path: path,
      title: title,
      subtitle: subtitle,
      video: video,
      actions: actions,
    ),
  );
}

/// The peek itself: the picture, its name, and the actions under it.
class PeekSheet extends StatelessWidget {
  final String path;
  final String title;
  final String? subtitle;
  final bool video;
  final List<PeekAction> actions;

  const PeekSheet({
    super.key,
    required this.path,
    required this.title,
    this.subtitle,
    this.video = false,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final peekWidth = size.width - 48;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: SizedBox(
              height: (size.height * 0.5).clamp(180.0, 520.0),
              child: Container(
                color: scheme.surfaceContainerHighest,
                child: video
                    ? _VideoPeek(path: path, width: peekWidth)
                    : SmartPhoto(
                        path,
                        fit: BoxFit.cover,
                        cacheWidth: (peekWidth * dpr).round(),
                        onError: _PeekBroken(
                            title: title, subtitle: subtitle, scheme: scheme),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.95),
                        fontSize: 15,
                        fontWeight: FontWeight.w600)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 12)),
                  ),
              ],
            ),
          ),
          Material(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0)
                    Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: scheme.outlineVariant.withValues(alpha: 0.6)),
                  InkWell(
                    onTap: () {
                      Navigator.of(context).pop();
                      actions[i].onTap();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 15),
                      child: Row(
                        children: [
                          Icon(actions[i].icon,
                              size: 22,
                              color: actions[i].danger
                                  ? scheme.error
                                  : scheme.onSurfaceVariant),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(actions[i].label,
                                style: TextStyle(
                                    fontSize: 15,
                                    color: actions[i].danger
                                        ? scheme.error
                                        : scheme.onSurface)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A video's own frame as the peek picture.
class _VideoPeek extends StatelessWidget {
  final String path;
  final double width;
  const _VideoPeek({required this.path, required this.width});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder(
      future: videoPoster(path),
      builder: (context, snap) {
        final frame = snap.data?.image ?? '';
        if (frame.isEmpty) {
          return Center(
            child: Icon(Icons.movie_outlined,
                size: 48, color: scheme.onSurfaceVariant),
          );
        }
        return SmartPhoto(frame, fit: BoxFit.cover);
      },
    );
  }
}

class _PeekBroken extends StatelessWidget {
  final String title;
  final String? subtitle;
  final ColorScheme scheme;
  const _PeekBroken(
      {required this.title, this.subtitle, required this.scheme});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.image_outlined, size: 40, color: scheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

String _size(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String _date(DateTime d) =>
    '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// The details of one file: where it is, how big, when it changed, and for a
/// picture its size in pixels.
Future<void> showFileDetails(BuildContext context, String path) async {
  String size = '';
  String when = '';
  int bytes = 0;
  try {
    final stat = await File(path).stat();
    bytes = stat.size;
    size = _size(stat.size);
    when = _date(stat.modified);
  } catch (_) {}
  final folder = path.contains('/')
      ? path.substring(0, path.lastIndexOf('/'))
      : path;
  String pixels = '';
  if (!path.toLowerCase().endsWith('.heic') && bytes > 0 && bytes < 24 * 1024 * 1024) {
    try {
      final probe = await displayCopyOf(path, max: 64);
      if (probe != null) {
        final bytesList = await File(probe).readAsBytes();
        final image = await decodeImageFromList(bytesList);
        pixels = '${image.width} x ${image.height}';
        image.dispose();
      }
    } catch (_) {}
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Details'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _DetailRow('Name', baseName(path)),
            if (pixels.isNotEmpty) _DetailRow('Size in pixels', pixels),
            if (size.isNotEmpty) _DetailRow('File size', size),
            if (when.isNotEmpty) _DetailRow('Changed', when),
            _DetailRow('Folder', folder),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          SelectableText(value, style: const TextStyle(fontSize: 14)),
        ],
      ),
    );
  }
}

/// Asks for a new name and renames the file. Returns the new path, or null.
Future<String?> renameMedia(BuildContext context, String path) async {
  final name = await askName(context, 'Rename', baseName(path), 'Rename');
  if (name == null || name.trim().isEmpty) return null;
  final wanted = name.trim();
  if (wanted == baseName(path)) return null;
  try {
    final to = await renameTo(path, wanted);
    return to;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text("Couldn't rename: $e")));
    }
    return null;
  }
}
