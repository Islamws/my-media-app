import 'diagnostics.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'cover_picker.dart' show PhonePhotoPicker;
import 'app_language.dart' show tr;

enum BgKind { none, color, image }

/// Colours offered for the background and for folders.
const lookPalette = <Color>[
  Color(0xFFFFC857), // yellow
  Color(0xFFFF8A65), // orange
  Color(0xFFEF5350), // red
  Color(0xFFF06292), // pink
  Color(0xFFBA68C8), // purple
  Color(0xFF7E57C2), // deep purple
  Color(0xFF5C6BC0), // indigo
  Color(0xFF42A5F5), // blue
  Color(0xFF26C6DA), // cyan
  Color(0xFF26A69A), // teal
  Color(0xFF66BB6A), // green
  Color(0xFFD4E157), // lime
  Color(0xFF8D6E63), // brown
  Color(0xFF90A4AE), // grey
  Color(0xFFFFFFFF), // white
];

const _bgPalette = <Color>[
  Color(0xFF000000),
  Color(0xFF121212),
  Color(0xFF1A1030),
  Color(0xFF0D1B2A),
  Color(0xFF0B2E2A),
  Color(0xFF1B2A10),
  Color(0xFF2E1A0B),
  Color(0xFF3A0D1E),
  Color(0xFF263238),
  Color(0xFF311B92),
  Color(0xFF0D47A1),
  Color(0xFF004D40),
  Color(0xFF880E4F),
  Color(0xFFBF360C),
];

/// App background and folder colours, saved in app_look.json.
class AppLook extends ChangeNotifier {
  BgKind bg = BgKind.none;
  Color bgColor = const Color(0xFF1A1030);
  String? bgImage;
  double dim = 0.45; // darkens the picture so text stays readable
  double blur = 0;
  Color folderColor = const Color(0xFFFFC857);
  bool colorful = false; // every folder gets its own colour

  bool get hasBackground => bg == BgKind.color || (bg == BgKind.image && bgImage != null);

  /// The colour of a folder icon. In colourful mode it depends on the name,
  /// so a folder always keeps the same colour.
  Color folderColorFor(String name) {
    if (!colorful) return folderColor;
    var h = 0;
    for (final c in name.toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return lookPalette[h % 12]; // bright colours only (no brown/grey/white)
  }

  static Future<Directory> _dir() async => getApplicationSupportDirectory();

  Future<void> load() async {
    try {
      final f = File('${(await _dir()).path}/app_look.json');
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      bg = BgKind.values.firstWhere((k) => k.name == j['bg'], orElse: () => BgKind.none);
      bgColor = Color(j['bgColor'] as int? ?? bgColor.toARGB32());
      bgImage = j['bgImage'] as String?;
      if (bgImage != null && !File(bgImage!).existsSync()) bgImage = null;
      dim = (j['dim'] as num? ?? dim).toDouble();
      blur = (j['blur'] as num? ?? blur).toDouble();
      folderColor = Color(j['folderColor'] as int? ?? folderColor.toARGB32());
      colorful = j['colorful'] as bool? ?? false;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      await File('${(await _dir()).path}/app_look.json').writeAsString(jsonEncode({
        'bg': bg.name,
        'bgColor': bgColor.toARGB32(),
        'bgImage': bgImage,
        'dim': dim,
        'blur': blur,
        'folderColor': folderColor.toARGB32(),
        'colorful': colorful,
      }));
    } catch (_) {}
  }

  void update(void Function(AppLook l) change) {
    change(this);
    notifyListeners();
    _save();
  }

  /// Copies the picked picture into the app's folder, so the background
  /// stays even if the original photo is moved or deleted.
  Future<void> setImage(String source) async {
    final dir = Directory('${(await _dir()).path}/backgrounds');
    await dir.create(recursive: true);
    final dot = source.lastIndexOf('.');
    final ext = dot > 0 ? source.substring(dot) : '.jpg';
    final out = '${dir.path}/bg_${DateTime.now().millisecondsSinceEpoch}$ext';
    await File(source).copy(out);
    final old = bgImage;
    update((l) {
      l.bgImage = out;
      l.bg = BgKind.image;
    });
    if (old != null && old != out) {
      try {
        await File(old).delete();
      } catch (_) {}
    }
  }
}

final appLook = AppLook();

/// Paints the chosen background behind the whole app.
class AppBackground extends StatelessWidget {
  final Widget child;
  const AppBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final l = appLook;
    if (!l.hasBackground) return child;
    Widget back;
    if (l.bg == BgKind.color) {
      back = ColoredBox(color: l.bgColor);
    } else {
      back = Image.file(
        File(l.bgImage!),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        // Decode near screen size: a 12-megapixel wallpaper behind every page
        // costs a lot of memory and makes the first frames heavy.
        cacheWidth: (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round(),
        // A picture that has been moved or deleted must not leave the whole
        // app black: fall back to the app's own colour behind the pages.
        errorBuilder: (_, __, ___) =>
            ColoredBox(color: Theme.of(context).colorScheme.surface),
      );
      if (l.blur > 0) {
        back = ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: l.blur, sigmaY: l.blur, tileMode: TileMode.clamp),
          child: back,
        );
      }
      back = Stack(fit: StackFit.expand, children: [
        back,
        ColoredBox(color: Colors.black.withValues(alpha: l.dim)),
      ]);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        // Its own layer: the blurred picture is rastered once and reused while
        // everything above it scrolls, instead of being blurred every frame.
        Positioned.fill(child: RepaintBoundary(child: back)),
        child,
      ],
    );
  }
}

void openAppearance(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AppearancePage()));
}

/// Settings page: background picture/colour and folder colours.
class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  Future<void> _pickImage(BuildContext context) async {
    final path = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const PhonePhotoPicker()));
    if (path == null) return;
    try {
      await appLook.setImage(path);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("Couldn't use this picture"))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget label(String s) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(tr(s), style: t.titleSmall?.copyWith(color: scheme.primary)),
        );
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: Text(tr('Appearance'))),
      body: ListenableBuilder(
        listenable: appLook,
        builder: (context, _) {
          final l = appLook;
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              label(tr('Background')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<BgKind>(
                  segments: [
                    ButtonSegment(value: BgKind.none, label: Text(tr('Default')), icon: Icon(Icons.dark_mode_outlined)),
                    ButtonSegment(value: BgKind.color, label: Text(tr('Colour')), icon: Icon(Icons.format_color_fill)),
                    ButtonSegment(value: BgKind.image, label: Text(tr('Picture')), icon: Icon(Icons.image_outlined)),
                  ],
                  selected: {l.bg},
                  onSelectionChanged: (s) {
                    final k = s.first;
                    if (k == BgKind.image && l.bgImage == null) {
                      _pickImage(context);
                    } else {
                      l.update((x) => x.bg = k);
                    }
                  },
                ),
              ),
              if (l.bg == BgKind.color) ...[
                const SizedBox(height: 16),
                _Swatches(
                  colors: _bgPalette,
                  selected: l.bgColor,
                  onPick: (c) => l.update((x) => x.bgColor = c),
                ),
                _HueSlider(
                  value: l.bgColor,
                  lightness: 0.18,
                  onChanged: (c) => l.update((x) => x.bgColor = c),
                ),
              ],
              if (l.bg == BgKind.image) ...[
                const SizedBox(height: 12),
                ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: l.bgImage == null
                        ? const SizedBox(width: 56, height: 56, child: Icon(Icons.image))
                        : Image.file(File(l.bgImage!), width: 56, height: 56, fit: BoxFit.cover, cacheWidth: 200),
                  ),
                  title: Text(tr('Change picture')),
                  subtitle: Text(tr('Choose from your phone')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _pickImage(context),
                ),
                ListTile(
                  title: Text(tr('Darken')),
                  subtitle: Slider(
                    value: l.dim,
                    max: 0.85,
                    onChanged: (v) => l.update((x) => x.dim = v),
                  ),
                ),
                ListTile(
                  title: Text(tr('Blur')),
                  subtitle: Slider(
                    value: l.blur,
                    max: 20,
                    onChanged: (v) => l.update((x) => x.blur = v),
                  ),
                ),
              ],
              label(tr('Folder colour')),
              SwitchListTile(
                secondary: const Icon(Icons.palette_outlined),
                title: Text(tr('Colourful folders')),
                subtitle: Text(tr('Every folder gets its own colour')),
                value: l.colorful,
                onChanged: (v) => l.update((x) => x.colorful = v),
              ),
              if (!l.colorful) ...[
                _Swatches(
                  colors: lookPalette,
                  selected: l.folderColor,
                  onPick: (c) => l.update((x) => x.folderColor = c),
                ),
                _HueSlider(
                  value: l.folderColor,
                  lightness: 0.62,
                  onChanged: (c) => l.update((x) => x.folderColor = c),
                ),
              ],
              label(tr('Preview')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    for (final n in ['Music', 'Download', 'Camera', 'WhatsApp', 'Movies', 'Documents'])
                      SizedBox(
                        width: 72,
                        child: Column(children: [
                          FolderIcon(name: n, size: 64),
                          const SizedBox(height: 4),
                          Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                        ]),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A folder icon on a soft tile, in the user's folder colour.
class FolderIcon extends StatelessWidget {
  final String name;
  final double size;
  final double? height;
  final double? radius;
  const FolderIcon({super.key, required this.name, required this.size, this.height, this.radius});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appLook,
      builder: (context, _) {
        final c = appLook.folderColorFor(name);
        final h = height ?? size;
        final side = size < h ? size : h;
        return Container(
          width: size,
          height: h,
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(radius ?? side * 0.2),
          ),
          child: Icon(Icons.folder, color: c, size: side * 0.62),
        );
      },
    );
  }
}

class _Swatches extends StatelessWidget {
  final List<Color> colors;
  final Color selected;
  final ValueChanged<Color> onPick;
  const _Swatches({required this.colors, required this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final c in colors)
            GestureDetector(
              onTap: () => onPick(c),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: c.toARGB32() == selected.toARGB32() ? Colors.white : Colors.white24,
                    width: c.toARGB32() == selected.toARGB32() ? 3 : 1,
                  ),
                ),
                child: c.toARGB32() == selected.toARGB32()
                    ? Icon(Icons.check,
                        size: 20, color: c.computeLuminance() > 0.5 ? Colors.black : Colors.white)
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// Any colour: drag along the rainbow.
class _HueSlider extends StatelessWidget {
  final Color value;
  final double lightness;
  final ValueChanged<Color> onChanged;
  const _HueSlider({required this.value, required this.lightness, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final hue = HSLColor.fromColor(value).hue;
    const thumb = 26.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(children: [
        Text(tr('Any colour')),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth - thumb;
            void pick(double x) {
              final h = ((x - thumb / 2) / w).clamp(0.0, 1.0) * 360;
              onChanged(HSLColor.fromAHSL(1, h, 0.7, lightness).toColor());
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => pick(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
              child: SizedBox(
                height: 40,
                child: Stack(alignment: Alignment.centerLeft, children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: thumb / 2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: SizedBox(
                        height: 14,
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (var h = 0; h < 360; h += 10)
                            Expanded(
                              child: ColoredBox(
                                  color: HSLColor.fromAHSL(1, h + 5.0, 0.7, 0.55).toColor()),
                            ),
                        ]),
                      ),
                    ),
                  ),
                  Positioned(
                    left: hue / 360 * w,
                    child: Container(
                      width: thumb,
                      height: thumb,
                      decoration: BoxDecoration(
                        color: value,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
                      ),
                    ),
                  ),
                ]),
              ),
            );
          }),
        ),
      ]),
    );
  }
}
