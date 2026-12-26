import 'diagnostics.dart';
import 'dart:io';
import 'photo_display.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'library.dart' show baseName;
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

const _convert = MethodChannel('allinone/convert');

/// Where finished collages are saved.
const collageFolder = '/storage/emulated/0/Pictures/Collages';

/// The shape a photo is cut into inside its cell.
enum CollageShape { rect, circle, heart, star, hexagon }

String shapeLabel(CollageShape s) => switch (s) {
      CollageShape.rect => 'Square',
      CollageShape.circle => 'Circle',
      CollageShape.heart => 'Heart',
      CollageShape.star => 'Star',
      CollageShape.hexagon => 'Hexagon',
    };

/// The finished picture's shape, in the sizes people share.
enum CollageAspect { square, portrait, landscape }

extension CollageAspectSize on CollageAspect {
  String get label => switch (this) {
        CollageAspect.square => '1:1',
        CollageAspect.portrait => '4:5',
        CollageAspect.landscape => '16:9',
      };
  double get ratio => switch (this) {
        CollageAspect.square => 1.0,
        CollageAspect.portrait => 5 / 4,
        CollageAspect.landscape => 9 / 16,
      };
  /// Pixels written to the file.
  Size get pixels => switch (this) {
        CollageAspect.square => const Size(1080, 1080),
        CollageAspect.portrait => const Size(1080, 1350),
        CollageAspect.landscape => const Size(1920, 1080),
      };
}

/// One arrangement: cells in a 0..1 box, plus which shelf it sits on.
class CollageTemplate {
  final String group; // Grid / Film / Classic
  final String label;
  final int count;
  final List<Rect> cells;
  const CollageTemplate(this.group, this.label, this.count, this.cells);
}

const collageGroups = ['Grid', 'Film', 'Classic'];

Rect _cell(double l, double t, double w, double h) => Rect.fromLTWH(l, t, w, h);

List<CollageTemplate> _buildTemplates() {
  final out = <CollageTemplate>[];
  void add(String group, String label, List<Rect> cells) =>
      out.add(CollageTemplate(group, label, cells.length, cells));

  // ---- Grid: the usual equal splits for 2..9 photos.
  for (var n = 2; n <= 9; n++) {
    for (final (rows, cols) in [(1, n), (n, 1), (2, (n / 2).ceil()), ((n / 2).ceil(), 2)]) {
      if (rows * cols != n) continue;
      if (n > 4 && rows == 1) continue; // a 7-wide strip is not a grid
      if (n > 4 && cols == 1) continue;
      final cells = [
        for (var r = 0; r < rows; r++)
          for (var c = 0; c < cols; c++)
            _cell(c / cols, r / rows, 1 / cols, 1 / rows)
      ];
      add('Grid', rows == cols ? '${rows}x$cols' : '${cols} across', cells);
    }
    if (n == 9) {
      // already covered by 3x3 above
    }
    // Rows that don't divide evenly: one wide row plus the rest.
    if (n == 5) {
      add('Grid', '2 + 3', [
        _cell(0, 0, 1 / 2, 1 / 2),
        _cell(1 / 2, 0, 1 / 2, 1 / 2),
        _cell(0, 1 / 2, 1 / 3, 1 / 2),
        _cell(1 / 3, 1 / 2, 1 / 3, 1 / 2),
        _cell(2 / 3, 1 / 2, 1 / 3, 1 / 2),
      ]);
      add('Grid', '3 + 2', [
        _cell(0, 0, 1 / 3, 1 / 2),
        _cell(1 / 3, 0, 1 / 3, 1 / 2),
        _cell(2 / 3, 0, 1 / 3, 1 / 2),
        _cell(0, 1 / 2, 1 / 2, 1 / 2),
        _cell(1 / 2, 1 / 2, 1 / 2, 1 / 2),
      ]);
    }
    if (n == 7) {
      add('Grid', '3 + 4', [
        for (var i = 0; i < 3; i++) _cell(i / 3, 0, 1 / 3, 1 / 2),
        for (var i = 0; i < 4; i++) _cell(i / 4, 1 / 2, 1 / 4, 1 / 2),
      ]);
    }
    if (n == 6) {
      add('Grid', '1 + 5', [
        _cell(0, 0, 1, 2 / 3),
        for (var i = 0; i < 5; i++) _cell(i / 5, 2 / 3, 1 / 5, 1 / 3),
      ]);
    }
  }

  // ---- Film: a strip with room between the frames.
  for (var n = 2; n <= 6; n++) {
    add('Film', '$n in a row', [
      for (var i = 0; i < n; i++) _cell(i / n, 0, 1 / n, 1)
    ]);
    if (n <= 4) {
      add('Film', '$n down', [
        for (var i = 0; i < n; i++) _cell(0, i / n, 1, 1 / n)
      ]);
    }
  }
  add('Film', '3 over 3', [
    for (var i = 0; i < 3; i++) _cell(i / 3, 0, 1 / 3, 1 / 2),
    for (var i = 0; i < 3; i++) _cell(i / 3, 1 / 2, 1 / 3, 1 / 2),
  ]);
  add('Film', '4 over 4', [
    for (var i = 0; i < 4; i++) _cell(i / 4, 0, 1 / 4, 1 / 2),
    for (var i = 0; i < 4; i++) _cell(i / 4, 1 / 2, 1 / 4, 1 / 2),
  ]);

  // ---- Classic: one big photo with the others beside it.
  for (var n = 3; n <= 8; n++) {
    final rest = n - 1;
    add('Classic', '1 big left', [
      _cell(0, 0, 2 / 3, 1),
      for (var i = 0; i < rest; i++) _cell(2 / 3, i / rest, 1 / 3, 1 / rest),
    ]);
    add('Classic', '1 big top', [
      _cell(0, 0, 1, 2 / 3),
      for (var i = 0; i < rest; i++) _cell(i / rest, 2 / 3, 1 / rest, 1 / 3),
    ]);
  }
  // The same split can come out of more than one rule above; keep one of each.
  final seen = <String>{};
  out.removeWhere((t) => !seen.add('${t.group}|${t.label}|${t.cells}'));
  return out;
}

final collageTemplates = _buildTemplates();

List<CollageTemplate> templatesFor(int count, String group) =>
    [for (final t in collageTemplates) if (t.count == count && t.group == group) t];

/// Everything needed to draw a collage, shared by the preview and the file
/// that gets saved, so what he sees is what he gets.
class _CellCrop {
  final double zoom;
  // Photo offset as a fraction of the cell dimensions.
  final Offset pan;
  const _CellCrop([this.zoom = 1, this.pan = Offset.zero]);
}

class CollageSpec {
  final CollageTemplate template;
  final CollageShape shape;
  final CollageAspect aspect;
  final double spacing; // 0..1, how wide the gaps are
  final double border; // 0..1, empty margin around the whole collage
  final double corner; // 0..1, rounded corners on square cells
  final Color background;
  final ui.Image? backgroundImage;
  final List<ui.Image?> images;
  final Map<int, _CellCrop> crops;

  const CollageSpec({
    required this.template,
    required this.shape,
    required this.aspect,
    required this.spacing,
    required this.border,
    required this.corner,
    required this.background,
    required this.backgroundImage,
    required this.images,
    required this.crops,
  });
}

// One geometry for the preview, its gesture targets, and the exported PNG.
Rect _cellRect(CollageSpec spec, Size size, int index) {
  final border = spec.border * 0.08 * size.width;
  final w = size.width - 2 * border;
  final h = size.height - 2 * border;
  final n = spec.template.cells[index];
  return Rect.fromLTWH(border + n.left * w, border + n.top * h,
      n.width * w, n.height * h).deflate(spec.spacing * 0.025 * size.width);
}

Size _coveredSize(ui.Image image, Size cell, double zoom) {
  final scale = math.max(cell.width / image.width, cell.height / image.height);
  return Size(image.width * scale * zoom, image.height * scale * zoom);
}

Offset _clampPan(ui.Image image, Size cell, _CellCrop crop) {
  final cover = _coveredSize(image, cell, crop.zoom);
  final x = math.max(0.0, (cover.width / cell.width - 1) / 2);
  final y = math.max(0.0, (cover.height / cell.height - 1) / 2);
  return Offset(crop.pan.dx.clamp(-x, x), crop.pan.dy.clamp(-y, y));
}

/// Draw the full image and clip its overflow without changing its aspect.
void _cover(Canvas canvas, ui.Image image, Rect cell,
    [_CellCrop crop = const _CellCrop()]) {
  final cover = _coveredSize(image, cell.size, crop.zoom);
  final pan = _clampPan(image, cell.size, crop);
  final center = cell.center + Offset(pan.dx * cell.width, pan.dy * cell.height);
  canvas.save();
  canvas.clipRect(cell);
  canvas.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(center: center, width: cover.width, height: cover.height),
      Paint()..filterQuality = FilterQuality.medium);
  canvas.restore();
}

Path _shapePath(CollageShape shape, Rect r, double corner) {
  switch (shape) {
    case CollageShape.rect:
      return Path()
        ..addRRect(RRect.fromRectAndRadius(
            r, Radius.circular(math.min(corner, math.min(r.width, r.height) / 2))));
    case CollageShape.circle:
      return Path()..addOval(r);
    case CollageShape.hexagon:
      final p = Path();
      for (var i = 0; i < 6; i++) {
        final a = -math.pi / 2 + i * math.pi / 3;
        final pt = Offset(r.center.dx + math.cos(a) * r.width / 2,
            r.center.dy + math.sin(a) * r.height / 2);
        i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
      }
      return p..close();
    case CollageShape.star:
      final p = Path();
      for (var i = 0; i < 10; i++) {
        final a = -math.pi / 2 + i * math.pi / 5;
        final rad = i.isEven ? 0.5 : 0.21;
        final pt = Offset(r.center.dx + math.cos(a) * r.width * rad,
            r.center.dy + math.sin(a) * r.height * rad);
        i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
      }
      return p..close();
    case CollageShape.heart:
      Offset pt(double u, double v) =>
          Offset(r.left + u * r.width, r.top + v * r.height);
      final p = Path()..moveTo(pt(0.5, 0.95).dx, pt(0.5, 0.95).dy);
      void curve(double c1u, double c1v, double c2u, double c2v, double u, double v) {
        final a = pt(c1u, c1v), b = pt(c2u, c2v), e = pt(u, v);
        p.cubicTo(a.dx, a.dy, b.dx, b.dy, e.dx, e.dy);
      }

      curve(0.05, 0.68, 0.00, 0.45, 0.06, 0.30);
      curve(0.14, 0.08, 0.42, 0.06, 0.50, 0.30);
      curve(0.58, 0.06, 0.86, 0.08, 0.94, 0.30);
      curve(1.00, 0.45, 0.95, 0.68, 0.50, 0.95);
      return p..close();
  }
}

class CollagePainter extends CustomPainter {
  final CollageSpec spec;
  const CollagePainter(this.spec);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.drawRect(Offset.zero & size, Paint()..color = spec.background);
    final bg = spec.backgroundImage;
    if (bg != null) _cover(canvas, bg, Offset.zero & size);

    final corner = spec.corner * 0.06 * w;
    for (var i = 0; i < spec.template.cells.length; i++) {
      final r = _cellRect(spec, size, i);
      if (r.width <= 1 || r.height <= 1) continue;
      canvas.save();
      canvas.clipPath(_shapePath(spec.shape, r, corner));
      final img = i < spec.images.length ? spec.images[i] : null;
      if (img != null) {
        _cover(canvas, img, r, spec.crops[i] ?? const _CellCrop());
      } else {
        canvas.drawRect(r, Paint()..color = const Color(0xFF3B3B42));
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(CollagePainter old) => true;
}

/// The little wireframe that stands for a layout in the list.
class _LayoutThumb extends StatelessWidget {
  final CollageTemplate template;
  final CollageShape shape;
  final bool chosen;
  const _LayoutThumb(this.template, this.shape, this.chosen);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 62,
      height: 62,
      decoration: BoxDecoration(
        color: chosen
            ? scheme.primary.withValues(alpha: 0.20)
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: chosen ? scheme.primary : Colors.transparent, width: 2),
      ),
      padding: const EdgeInsets.all(7),
      child: CustomPaint(painter: _ThumbPainter(template, shape, scheme)),
    );
  }
}

class _ThumbPainter extends CustomPainter {
  final CollageTemplate template;
  final CollageShape shape;
  final ColorScheme scheme;
  _ThumbPainter(this.template, this.shape, this.scheme);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = scheme.onSurface.withValues(alpha: 0.55);
    for (final n in template.cells) {
      final r = Rect.fromLTWH(n.left * size.width, n.top * size.height,
          n.width * size.width, n.height * size.height)
          .deflate(1);
      canvas.drawPath(_shapePath(shape, r, 3), p);
    }
  }

  @override
  bool shouldRepaint(_ThumbPainter old) => true;
}

/// Makes a collage out of his photos and saves it to the gallery.
class CollagePage extends StatefulWidget {
  /// Every photo on the phone, so he can pick from any album.
  final List<String> photos;
  final void Function(String path)? onSaved;

  const CollagePage({super.key, required this.photos, this.onSaved});

  @override
  State<CollagePage> createState() => _CollagePageState();
}

class _CollagePageState extends State<CollagePage> {
  final List<String> _picked = [];
  bool _picking = true;
  CollageShape _shape = CollageShape.rect;
  CollageAspect _aspect = CollageAspect.square;
  String _group = 'Grid';
  int _choice = 0;
  double _spacing = 0.22;
  double _border = 0.30;
  double _corner = 0.22;
  Color _background = const Color(0xFF000000);
  String? _backgroundPhoto;
  List<ui.Image?> _images = const [];
  ui.Image? _backgroundImage;
  bool _saving = false;
  bool _loading = false;
  int _loadGeneration = 0;
  final Map<int, _CellCrop> _crops = {};


  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final i in _images) {
      i?.dispose();
    }
    _backgroundImage?.dispose();
    super.dispose();
  }

  List<CollageTemplate> get _templates {
    final list = templatesFor(_picked.length, _group);
    return list.isEmpty ? templatesFor(_picked.length, 'Grid') : list;
  }

  CollageTemplate? get _template {
    final list = _templates;
    if (list.isEmpty) return null;
    return list[_choice.clamp(0, list.length - 1)];
  }

  Future<ui.Image?> _decode(String path, int side) async {
    try {
      // Flutter cannot read HEIC; the phone's decoder makes a JPEG first.
      final source = await displayCopyOf(path) ?? path;
      final bytes = await File(source).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: side);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  /// Decodes what is picked, once, for both the preview and the saved file.
  Future<void> _load() async {
    final gen = ++_loadGeneration;
    final paths = List<String>.of(_picked);
    final background = _backgroundPhoto;
    _loading = true;
    final images = <ui.Image?>[];
    for (final p in paths) {
      images.add(await _decode(p, 1000));
      if (gen != _loadGeneration || !mounted) break;
    }
    ui.Image? bg;
    if (mounted && gen == _loadGeneration && background != null) {
      bg = await _decode(background, 1000);
    }
    if (!mounted || gen != _loadGeneration) {
      for (final i in images) {
        i?.dispose();
      }
      bg?.dispose();
      return;
    }
    final old = _images;
    final oldBg = _backgroundImage;
    setState(() {
      _loading = false;
      _images = images;
      _backgroundImage = bg;
    });
    // Let the frame draw with the new pictures before the old ones go, so a
    // paint that is already queued never touches a disposed image.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final i in old) {
        i?.dispose();
      }
      oldBg?.dispose();
    });
  }

  CollageSpec? _spec() {
    final t = _template;
    if (t == null) return null;
    return CollageSpec(
      template: t,
      shape: _shape,
      aspect: _aspect,
      spacing: _spacing,
      border: _border,
      corner: _corner,
      background: _background,
      backgroundImage: _backgroundImage,
      images: _images,
      crops: Map.of(_crops),
    );
  }

  void _toggle(String path) {
    setState(() {
      if (_picked.contains(path)) {
        _picked.remove(path);
      } else {
        if (_picked.length >= 9) {
          _snack(tr('A collage holds up to 9 photos'));
          return;
        }
        _picked.add(path);
      }
      _choice = 0;
      _crops.clear();
    });
    _load();
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  @override
  Widget build(BuildContext context) {
    if (_picking || _picked.length < 2) {
      return _picker(context);
    }
    return _editor(context);
  }

  // ------------------------------------------------------------- picking

  Widget _picker(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Collage')),
        actions: [
const ReportAction(),
          if (_picked.length >= 2)
            TextButton(
              onPressed: () => setState(() => _picking = false),
              child: Text(tr('Next')),
            ),
        ],
      ),
      body: widget.photos.isEmpty
          ? Center(child: Text(tr('No photos on this phone yet')))
          : GridView.builder(
              padding: EdgeInsets.only(
                  bottom: 90 + MediaQuery.of(context).padding.bottom),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
              itemCount: widget.photos.length,
              itemBuilder: (_, i) {
                final path = widget.photos[i];
                final at = _picked.indexOf(path);
                return GestureDetector(
                  onTap: () => _toggle(path),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(File(path),
                          fit: BoxFit.cover, cacheWidth: 300, errorBuilder: (_,
                                  __, ___) =>
                              ColoredBox(color: scheme.surfaceContainerHigh)),
                      if (at >= 0)
                        Container(
                          color: Colors.black.withValues(alpha: 0.35),
                          alignment: Alignment.topRight,
                          padding: const EdgeInsets.all(4),
                          child: CircleAvatar(
                            radius: 11,
                            backgroundColor: scheme.primary,
                            child: Text('${at + 1}',
                                style: TextStyle(
                                    fontSize: 12, color: scheme.onPrimary)),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _picked.isEmpty
                      ? 'Pick 2 to 9 photos'
                      : '${_picked.length} photo(s) picked',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (_picked.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    _picked.clear();
                    _crops.clear();
                    _load();
                  }),
                  child: Text(tr('Clear')),
                ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed:
                    _picked.length >= 2 ? () => setState(() => _picking = false) : null,
                child: Text(tr('Next')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------- editing

  Widget _section(String title, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(title), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  Widget _editor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spec = _spec();
    final templates = _templates;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Collage')),
        actions: [
const ReportAction(),
          IconButton(
            icon: const Icon(Icons.add_photo_alternate_outlined),
            tooltip: tr('Change photos'),
            onPressed: () => setState(() => _picking = true),
          ),
        ],
      ),
      body: LayoutBuilder(builder: (context, bounds) {
        final ratio = 1 / _aspect.ratio;
        final width = math.min(520.0, math.min(bounds.maxWidth - 32,
            bounds.maxHeight * 0.52 * ratio));
        return Column(children: [
          const SizedBox(height: 8),
          if (width > 0 && spec != null)
            SizedBox(width: width, height: width / ratio, child: _preview(spec)),
          Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text(tr('Pinch to zoom, drag to move')),
          ),
          Expanded(child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              _section(
                tr('Layout'),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final g in collageGroups)
                          ChoiceChip(
                            label: Text(g),
                            selected: _group == g,
                            onSelected: (_) => setState(() {
                              if (_group == g) return;
                              _crops.clear();
                              _group = g;
                              _choice = 0;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 64,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: templates.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) => GestureDetector(
                          onTap: () => setState(() {
                            if (_choice == i) return;
                            _choice = i;
                            _crops.clear();
                          }),
                          child: _LayoutThumb(templates[i], _shape, i == _choice),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _section(
                tr('Shape'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in CollageShape.values)
                      ChoiceChip(
                        label: Text(shapeLabel(s)),
                        selected: _shape == s,
                        onSelected: (_) => setState(() => _shape = s),
                      ),
                  ],
                ),
              ),
              _section(
                tr('Size'),
                SegmentedButton<CollageAspect>(
                  segments: [
                    for (final a in CollageAspect.values)
                      ButtonSegment(value: a, label: Text(a.label)),
                  ],
                  selected: {_aspect},
                  onSelectionChanged: (s) => setState(() {
                    if (_aspect == s.first) return;
                    _aspect = s.first;
                    _crops.clear();
                  }),
                ),
              ),
              _section(
                tr('Spacing'),
                _slider(_spacing, (v) => setState(() => _spacing = v)),
              ),
              _section(
                tr('Border'),
                _slider(_border, (v) => setState(() => _border = v)),
              ),
              _section(
                tr('Corners'),
                _slider(_corner, (v) => setState(() => _corner = v)),
              ),
              _section(tr('Background'), _backgroundRow(scheme)),
            ],
          )),
        ]);
      }),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: FilledButton.icon(
            onPressed: _saving || _loading ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download_rounded),
            label: Text(_saving ? 'Saving...' : 'Save to gallery'),
          ),
        ),
      ),
    );
  }

  Widget _preview(CollageSpec spec) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: LayoutBuilder(builder: (context, box) {
          final size = box.biggest;
          return Stack(fit: StackFit.expand, children: [
            CustomPaint(painter: CollagePainter(spec)),
            if (!_loading)
              for (var i = 0; i < spec.images.length && i < spec.template.cells.length; i++)
                if (spec.images[i] != null)
                  _gestureCell(spec, size, i, spec.images[i]!),
          ]);
        }),
      );

  Widget _gestureCell(CollageSpec spec, Size size, int index, ui.Image image) {
    final rect = _cellRect(spec, size, index);
    if (rect.width <= 1 || rect.height <= 1) return const SizedBox.shrink();
    return Positioned.fromRect(
      rect: rect,
      child: _CropGesture(
        key: ValueKey(index),
        crop: spec.crops[index] ?? const _CellCrop(),
        image: image,
        cell: rect.size,
        onCrop: (crop) => setState(() => _crops[index] = crop),
      ),
    );
  }

  Widget _slider(double value, ValueChanged<double> onChanged) {
    return Slider(
      value: value.clamp(0.0, 1.0),
      onChanged: onChanged,
      label: '${(value * 100).round()}%',
    );
  }

  static const _swatches = <Color>[
    Color(0xFF000000),
    Color(0xFFFFFFFF),
    Color(0xFF1C1B1F),
    Color(0xFF6750A4),
    Color(0xFFE8B4B8),
    Color(0xFF2F6F5E),
    Color(0xFFE8A33D),
    Color(0xFF1F3A5F),
  ];

  Widget _backgroundRow(ColorScheme scheme) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final c in _swatches)
          GestureDetector(
            onTap: () => setState(() {
              _background = c;
              _backgroundPhoto = null;
              _load();
            }),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(
                    color: _backgroundPhoto == null && _background == c
                        ? scheme.primary
                        : scheme.outlineVariant,
                    width: _backgroundPhoto == null && _background == c ? 3 : 1),
              ),
            ),
          ),
        ActionChip(
          avatar: const Icon(Icons.image_outlined, size: 18),
          label: Text(tr('Photo')),
          onPressed: _pickBackgroundPhoto,
        ),
      ],
    );
  }

  Future<void> _pickBackgroundPhoto() async {
    final pick = await showGlassSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: GridView.builder(
          padding: const EdgeInsets.all(8),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4, mainAxisSpacing: 4, crossAxisSpacing: 4),
          itemCount: widget.photos.length,
          itemBuilder: (_, i) => GestureDetector(
            onTap: () => Navigator.pop(ctx, widget.photos[i]),
            child: Image.file(File(widget.photos[i]),
                fit: BoxFit.cover,
                cacheWidth: 200,
                errorBuilder: (_, __, ___) => const SizedBox()),
          ),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    setState(() => _backgroundPhoto = pick);
    await _load();
  }

  // -------------------------------------------------------------- saving

  Future<void> _save() async {
    final spec = _spec();
    if (spec == null || _saving || _loading) return;
    setState(() => _saving = true);
    String? path;
    String? problem;
    try {
      final size = _aspect.pixels;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      CollagePainter(spec).paint(canvas, size);
      final picture = recorder.endRecording();
      final image =
          await picture.toImage(size.width.round(), size.height.round());
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      if (data == null) throw 'the picture could not be written';
      await Directory(collageFolder).create(recursive: true);
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final name = 'Collage ${now.year}-${two(now.month)}-${two(now.day)} '
          '${two(now.hour)}.${two(now.minute)}.${two(now.second)}.png';
      final output = '$collageFolder/$name';
      await File(output).writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
      path = output;
      await _convert
          .invokeMethod('mediaScan', {'paths': [path]})
          .catchError((_) => null);
      widget.onSaved?.call(path);
    } catch (e) {
      problem = '$e';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (path == null) {
      _snack("Couldn't save the collage: ${problem ?? 'unknown problem'}");
    } else {
      _snack('Saved to ${baseName(collageFolder)}/${baseName(path)}');
    }
  }
}

// Retain the start values across preview rebuilds during a gesture.
class _CropGesture extends StatefulWidget {
  final _CellCrop crop;
  final ui.Image image;
  final Size cell;
  final ValueChanged<_CellCrop> onCrop;
  const _CropGesture({super.key, required this.crop, required this.image,
    required this.cell, required this.onCrop});

  @override
  State<_CropGesture> createState() => _CropGestureState();
}

class _CropGestureState extends State<_CropGesture> {
  _CellCrop _start = const _CellCrop();
  Offset _anchor = Offset.zero;

  Offset _normalized(Offset point) => Offset(
      point.dx / widget.cell.width - 0.5, point.dy / widget.cell.height - 0.5);

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onScaleStart: (d) {
      _start = _CellCrop(widget.crop.zoom,
          _clampPan(widget.image, widget.cell, widget.crop));
      _anchor = _normalized(d.localFocalPoint);
    },
    onScaleUpdate: (d) {
      final zoom = (_start.zoom * d.scale).clamp(1.0, 6.0).toDouble();
      final pan = _normalized(d.localFocalPoint) -
          (_anchor - _start.pan) * (zoom / _start.zoom);
      final crop = _CellCrop(zoom, pan);
      widget.onCrop(_CellCrop(zoom, _clampPan(widget.image, widget.cell, crop)));
    },
  );
}
