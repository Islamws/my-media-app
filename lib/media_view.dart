import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

enum MediaLayout { list, grid }

enum MediaShape { rounded, circle, square }

enum FolderOrder { name, count, newest }

/// How a tab (Video, Photos) looks: list or grid, icon size, icon shape and
/// folder order. Saved to [fileName] so it stays the same next time.
class MediaView extends ChangeNotifier {
  final String fileName;
  final String itemsWord; // "videos", "photos" - used in the sort labels
  MediaLayout layout;
  double size; // 0 = smallest, 1 = largest
  MediaShape shape = MediaShape.rounded;
  FolderOrder order = FolderOrder.name;
  File? _file;

  MediaView(this.fileName, this.itemsWord, {required this.layout, this.size = 0.35}) {
    _load();
  }

  /// Icon/thumbnail size in a list row.
  double get listIcon => 40 + size * 80; // 40..120
  /// Width of one tile in the grid.
  double get gridTile => 80 + size * 170; // 80..250

  double radiusFor(double s) => switch (shape) {
        MediaShape.rounded => s * 0.16,
        MediaShape.circle => s / 2,
        MediaShape.square => 0,
      };

  Future<void> _load() async {
    try {
      _file = File('${(await getApplicationSupportDirectory()).path}/$fileName');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        layout = MediaLayout.values.byName(j['layout'] ?? layout.name);
        size = ((j['size'] ?? size) as num).toDouble().clamp(0.0, 1.0);
        shape = MediaShape.values.byName(j['shape'] ?? shape.name);
        order = FolderOrder.values.byName(j['order'] ?? order.name);
        notifyListeners();
      }
    } catch (_) {}
  }

  void update(void Function(MediaView v) change) {
    change(this);
    notifyListeners();
    _file?.writeAsString(jsonEncode({
      'layout': layout.name,
      'size': size,
      'shape': shape.name,
      'order': order.name,
    }));
  }
}

/// Sheet with layout, size, shape and folder order for [v].
void showMediaViewSettings(BuildContext context, MediaView v) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => ListenableBuilder(
      listenable: v,
      builder: (ctx, _) {
        final t = Theme.of(ctx).textTheme;
        Widget label(String s) => Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 8),
              child: Text(s, style: t.titleSmall),
            );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('View', style: t.titleLarge),
                label('Layout'),
                SegmentedButton<MediaLayout>(
                  segments: const [
                    ButtonSegment(
                        value: MediaLayout.list, icon: Icon(Icons.view_list), label: Text('List')),
                    ButtonSegment(
                        value: MediaLayout.grid, icon: Icon(Icons.grid_view), label: Text('Grid')),
                  ],
                  selected: {v.layout},
                  onSelectionChanged: (s) => v.update((v) => v.layout = s.first),
                ),
                label('Icon size'),
                Row(
                  children: [
                    const Icon(Icons.photo_size_select_small, size: 18),
                    Expanded(
                      child: Slider(
                        value: v.size,
                        onChanged: (x) => v.update((v) => v.size = x),
                      ),
                    ),
                    const Icon(Icons.photo_size_select_large, size: 26),
                  ],
                ),
                label('Icon shape'),
                SegmentedButton<MediaShape>(
                  segments: const [
                    ButtonSegment(
                        value: MediaShape.rounded,
                        icon: Icon(Icons.rounded_corner),
                        label: Text('Rounded')),
                    ButtonSegment(
                        value: MediaShape.circle,
                        icon: Icon(Icons.circle_outlined),
                        label: Text('Circle')),
                    ButtonSegment(
                        value: MediaShape.square,
                        icon: Icon(Icons.crop_square),
                        label: Text('Square')),
                  ],
                  selected: {v.shape},
                  onSelectionChanged: (s) => v.update((v) => v.shape = s.first),
                ),
                label('Sort folders by'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (o, name) in [
                      (FolderOrder.name, 'Name'),
                      (FolderOrder.count, 'Most ${v.itemsWord}'),
                      (FolderOrder.newest, 'Newest'),
                    ])
                      ChoiceChip(
                        label: Text(name),
                        selected: v.order == o,
                        onSelected: (_) => v.update((v) => v.order = o),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Two-line title like the Music tab: small path on top, big name below.
class PathTitle extends StatelessWidget {
  final String top;
  final String main;
  const PathTitle({super.key, required this.top, required this.main});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(top, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
        Text(main, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleLarge),
      ],
    );
  }
}

/// A coloured box with an icon, shaped by [v] (used for folders and videos).
class ShapedIcon extends StatelessWidget {
  final MediaView v;
  final double width;
  final double height;
  final IconData icon;
  const ShapedIcon(this.v, {super.key, required this.width, required this.height, required this.icon});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = width < height ? width : height;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(v.radiusFor(side)),
      ),
      child: Icon(icon, size: side * 0.5, color: scheme.primary),
    );
  }
}
