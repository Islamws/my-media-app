import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

enum MediaLayout { list, grid }

enum MediaShape { rounded, circle, square }

enum FolderOrder { name, count, newest }

class _Look {
  MediaLayout layout;
  double size;
  MediaShape shape;
  _Look(this.layout, this.size, this.shape);

  Map<String, dynamic> toJson() => {'layout': layout.name, 'size': size, 'shape': shape.name};
}

/// How a tab (Video, Photos) looks: list or grid, icon size and icon shape
/// (kept separately for every folder, and for the folder list itself) and
/// the order of the folder list. Saved to [fileName].
class MediaView extends ChangeNotifier {
  final String fileName;
  final String itemsWord; // "videos", "photos" - used in the sort labels
  final MediaLayout _defaultLayout;
  final double _defaultSize;
  final Map<String, _Look> _looks = {};
  FolderOrder order = FolderOrder.name;
  File? _file;

  /// A folder to read and write the file in, instead of the app's own
  /// directory. Only for tests.
  static Directory? debugDir;
  Future<void> _writing = Future.value();

  /// The folder being shown; '' for the folder list. Set by the page.
  String folder = '';

  MediaView(this.fileName, this.itemsWord, {required MediaLayout layout, double size = 0.35})
      : _defaultLayout = layout,
        _defaultSize = size {
    _ready = _load();
  }

  late final Future<void> _ready;
  /// Finishes when the saved look has been read.
  Future<void> get ready => _ready;
  /// Finishes when the last change has been written.
  Future<void> get saved => _writing;

  _Look get _look =>
      _looks[folder] ?? _Look(_defaultLayout, _defaultSize, MediaShape.rounded);

  MediaLayout get layout => _look.layout;
  set layout(MediaLayout x) => _edit.layout = x;
  /// The icon size of whatever is on screen: the album grid has its own, and
  /// every folder has its own. They do not move each other.
  double get size => _look.size;
  set size(double x) => _edit.size = x.clamp(0.0, 1.0);
  MediaShape get shape => _look.shape;
  set shape(MediaShape x) => _edit.shape = x;

  _Look get _edit => _looks.putIfAbsent(folder, () => _look);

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
      final dir = debugDir ?? await getApplicationSupportDirectory();
      _file = File('${dir.path}/$fileName');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        order = FolderOrder.values.byName(j['order'] ?? order.name);
        final looks = j['folders'];
        if (looks is Map) {
          looks.forEach((k, v) {
            final m = v as Map;
            _looks[k as String] = _Look(
              MediaLayout.values.byName(m['layout'] ?? _defaultLayout.name),
              ((m['size'] ?? _defaultSize) as num).toDouble().clamp(0.0, 1.0),
              MediaShape.values.byName(m['shape'] ?? 'rounded'),
            );
          });
        } else if (j['layout'] != null) {
          // Older version: one look for everything → keep it for the folder list.
          _looks[''] = _Look(
            MediaLayout.values.byName(j['layout']),
            ((j['size'] ?? _defaultSize) as num).toDouble().clamp(0.0, 1.0),
            MediaShape.values.byName(j['shape'] ?? 'rounded'),
          );
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Changes the current folder's look (or the folder order).
  void update(void Function(MediaView v) change) {
    change(this);
    notifyListeners();
    _writing = _file?.writeAsString(jsonEncode({
      'order': order.name,
      'folders': {for (final e in _looks.entries) e.key: e.value.toJson()},
    })) ??
        Future.value();
  }
}

/// Layout, size, shape and folder order for [v], as a menu gathered in the
/// middle of the screen ([asMenu]) or as the full sheet it has always been.
void showMediaViewSettings(BuildContext context, MediaView v,
    {bool asMenu = false}) {
  if (asMenu) {
    showGlassMenu<void>(
      context: context,
      gather: false,
      maxWidth: 380,
      builder: (ctx) => ListenableBuilder(
        listenable: v,
        builder: (ctx, _) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: _viewSettings(ctx, v),
        ),
      ),
    );
    return;
  }
  showGlassSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => ListenableBuilder(
      listenable: v,
      builder: (ctx, _) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('View'), style: Theme.of(ctx).textTheme.titleLarge),
              _viewSettings(ctx, v),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The controls themselves, without the frame they are put in.
Widget _viewSettings(BuildContext ctx, MediaView v) {
  final t = Theme.of(ctx).textTheme;
  Widget label(String s) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(tr(s), style: t.titleSmall),
      );
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
          v.folder.isEmpty
              ? 'For the folder list only — each folder keeps its own look.'
              : 'Only for "${v.folder.split('/').last}" — other folders keep their own look.',
          style: t.bodySmall),
      label(tr('Layout')),
      SegmentedButton<MediaLayout>(
        segments: [
          ButtonSegment(
              value: MediaLayout.list,
              icon: Icon(Icons.view_list),
              label: Text(tr('List'))),
          ButtonSegment(
              value: MediaLayout.grid,
              icon: Icon(Icons.grid_view),
              label: Text(tr('Grid'))),
        ],
        selected: {v.layout},
        onSelectionChanged: (s) => v.update((v) => v.layout = s.first),
      ),
      label(tr('Icon size')),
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
      label(tr('Icon shape')),
      SegmentedButton<MediaShape>(
        segments: [
          ButtonSegment(
              value: MediaShape.rounded,
              icon: Icon(Icons.rounded_corner),
              label: Text(tr('Rounded'))),
          ButtonSegment(
              value: MediaShape.circle,
              icon: Icon(Icons.circle_outlined),
              label: Text(tr('Circle'))),
          ButtonSegment(
              value: MediaShape.square,
              icon: Icon(Icons.crop_square),
              label: Text(tr('Square'))),
        ],
        selected: {v.shape},
        onSelectionChanged: (s) => v.update((v) => v.shape = s.first),
      ),
      if (v.folder.isEmpty) label(tr('Sort folders by')),
      if (v.folder.isEmpty)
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
        Text(tr(top), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
        Text(tr(main), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleLarge),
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
  final Widget? glyph;
  /// When set (folders), the icon uses this colour on a soft tile of it.
  final Color? color;
  const ShapedIcon(this.v,
      {super.key, required this.width, required this.height, required this.icon, this.color, this.glyph});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = width < height ? width : height;
    final c = color;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: c != null ? c.withValues(alpha: 0.18) : scheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(v.radiusFor(side)),
      ),
      child: glyph == null
            ? Icon(icon, size: side * (c != null ? 0.62 : 0.5), color: c ?? scheme.primary)
            : Center(child: glyph),
    );
  }
}
