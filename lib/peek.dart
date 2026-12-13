import 'dart:io';

import 'package:flutter/material.dart';

import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';

import 'editor/editor_native.dart' show videoPoster;
import 'file_ops.dart' show renameTo;
import 'library.dart' as lib show baseName, player;
import 'nav_bar.dart' show GlassPill;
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
  List<PeekAction> more = const [],
  Future<void> Function()? onMore,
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
      more: more,
      onMore: onMore,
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

  /// Everything else the app can do with this item, behind the ⋮ row.
  final List<PeekAction> more;

  /// When the app already has its own full action sheet for this kind of
  /// item, the ⋮ row opens that instead of a second list here.
  final Future<void> Function()? onMore;

  const PeekSheet({
    super.key,
    required this.path,
    required this.title,
    this.subtitle,
    this.video = false,
    required this.actions,
    this.more = const [],
    this.onMore,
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
          GlassPill(
            radius: 22,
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
                  if (more.isNotEmpty || onMore != null)
                    InkWell(
                      onTap: () async {
                        final navigator = Navigator.of(context);
                        if (onMore != null) {
                          navigator.pop();
                          await onMore!();
                          return;
                        }
                        final picked = await _pickMore(context, more);
                        if (picked == null) return;
                        navigator.pop();
                        picked.onTap();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 15),
                        child: Row(
                          children: [
                            Icon(Icons.more_horiz,
                                size: 22, color: scheme.onSurfaceVariant),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text('More',
                                  style: TextStyle(
                                      fontSize: 15, color: scheme.onSurface)),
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

  /// The rest of the actions, in their own sheet.
  Future<PeekAction?> _pickMore(
      BuildContext context, List<PeekAction> actions) {
    final scheme = Theme.of(context).colorScheme;
    return showModalBottomSheet<PeekAction>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final action in actions)
                ListTile(
                  leading: Icon(action.icon,
                      color: action.danger ? scheme.error : null),
                  title: Text(action.label,
                      style: action.danger
                          ? TextStyle(color: scheme.error)
                          : null),
                  onTap: () => Navigator.pop(ctx, action),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The video itself, playing quietly inside the peek: it starts by itself,
/// loops while the peek is open, and its player is thrown away when the peek
/// closes so no sound is left running.
class _VideoPeek extends StatefulWidget {
  final String path;
  final double width;
  const _VideoPeek({required this.path, required this.width});

  @override
  State<_VideoPeek> createState() => _VideoPeekState();
}

class _VideoPeekState extends State<_VideoPeek> {
  mk.Player? _player;
  VideoController? _controller;
  bool _muted = true;
  String _poster = '';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    videoPoster(widget.path).then((p) {
      if (mounted && p.image.isNotEmpty) setState(() => _poster = p.image);
    });
    _start();
  }

  Future<void> _start() async {
    try {
      final player = mk.Player();
      final controller = VideoController(player);
      _player = player;
      _controller = controller;
      await player.setVolume(0); // a peek is quiet by default
      await player.setPlaylistMode(mk.PlaylistMode.loop);
      await player.open(mk.Media(widget.path), play: true);
      // Some clips accept play() while still loading and then sit paused.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      if (!player.state.playing) await player.play();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _toggleSound() async {
    final player = _player;
    if (player == null) return;
    final muted = !_muted;
    setState(() => _muted = muted);
    try {
      if (!muted) {
        // One sound at a time: the music player steps aside.
        await lib.player.pause();
      }
      await player.setVolume(muted ? 0 : 100);
    } catch (_) {}
  }

  @override
  void dispose() {
    _player?.dispose();
    _player = null;
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final controller = _controller;
    final video = controller == null || _failed
        ? null
        : Video(
            controller: controller,
            controls: NoVideoControls,
            fit: BoxFit.cover,
            fill: Colors.black,
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_poster.isNotEmpty)
          SmartPhoto(_poster, fit: BoxFit.cover)
        else if (video == null)
          Center(
            child: Icon(Icons.movie_outlined,
                size: 48, color: scheme.onSurfaceVariant),
          ),
        if (video != null) video,
        Positioned(
          right: 8,
          bottom: 8,
          child: Material(
            color: Colors.black.withValues(alpha: 0.45),
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: _muted ? 'Sound on' : 'Sound off',
              icon: Icon(_muted ? Icons.volume_off : Icons.volume_up,
                  color: Colors.white, size: 20),
              onPressed: _toggleSound,
            ),
          ),
        ),
      ],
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
            _DetailRow('Name', lib.baseName(path)),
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
  final name = await askName(context, 'Rename', lib.baseName(path), 'Rename');
  if (name == null || name.trim().isEmpty) return null;
  final wanted = name.trim();
  if (wanted == lib.baseName(path)) return null;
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
