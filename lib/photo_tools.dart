import 'diagnostics.dart';
import 'dart:convert';
import 'photo_display.dart';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'auth.dart';
import 'library.dart' show baseName;

/// Photo viewer tools: wallpaper, rotate, edit in other apps, notes,
/// hiding photos and making PDFs.

const _ch = MethodChannel('allinone/photo');
const _convert = MethodChannel('allinone/convert');

void _toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

Future<String> _call(String method, Map<String, Object?> args) async {
  try {
    return await _ch.invokeMethod<String>(method, args) ?? 'failed';
  } on MissingPluginException {
    return 'Not available on this device';
  } catch (e) {
    return '$e';
  }
}

// --------------------------------------------------------------------------
// Wallpaper

Future<void> setAsWallpaper(BuildContext context, String path) async {
  final which = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('Set as wallpaper',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        ),
        ListTile(
            leading: const Icon(Icons.home_outlined),
            title: const Text('Home screen'),
            onTap: () => Navigator.pop(ctx, 'home')),
        ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Lock screen'),
            onTap: () => Navigator.pop(ctx, 'lock')),
        ListTile(
            leading: const Icon(Icons.smartphone),
            title: const Text('Home and lock screens'),
            onTap: () => Navigator.pop(ctx, 'both')),
        ListTile(
            leading: const Icon(Icons.crop),
            title: const Text('Crop first (phone wallpaper app)'),
            onTap: () => Navigator.pop(ctx, 'system')),
      ]),
    ),
  );
  if (which == null || !context.mounted) return;
  if (which == 'system') {
    final r = await _call('systemWallpaper', {'path': path});
    if (r != 'ok' && context.mounted) _toast(context, r);
    return;
  }
  _toast(context, 'Setting wallpaper...');
  final r = await _call('wallpaper', {'path': path, 'which': which});
  if (!context.mounted) return;
  _toast(
      context, r == 'ok' ? 'Wallpaper set' : "Couldn't set the wallpaper: $r");
}

// --------------------------------------------------------------------------
// Rotate

/// Goes up when a photo file changes (rotated), so pictures are read again.
final ValueNotifier<int> photoVersion = ValueNotifier(0);

Future<int?> askRotation(BuildContext context) => showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.rotate_right),
              title: const Text('Rotate right'),
              onTap: () => Navigator.pop(ctx, 90)),
          ListTile(
              leading: const Icon(Icons.rotate_left),
              title: const Text('Rotate left'),
              onTap: () => Navigator.pop(ctx, -90)),
          ListTile(
              leading: const Icon(Icons.screen_rotation_alt),
              title: const Text('Upside down'),
              onTap: () => Navigator.pop(ctx, 180)),
        ]),
      ),
    );

/// Turns the photo file by [degrees] (90 right, -90 left). True when done.
Future<bool> rotatePhoto(BuildContext context, String path, int degrees) async {
  final r = await _call('rotate', {'path': path, 'degrees': degrees});
  if (r != 'ok') {
    if (context.mounted) _toast(context, r);
    return false;
  }
  // Forget the old (unturned) picture so it is read again.
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
  photoVersion.value++;
  return true;
}

// --------------------------------------------------------------------------
// Edit in another app

class EditorApp {
  final String package, name;
  final Uint8List? icon;
  EditorApp(this.package, this.name, this.icon);
}

List<EditorApp>? _editorsCache;

Future<List<EditorApp>> photoEditors() async {
  if (_editorsCache != null) return _editorsCache!;
  try {
    final list = await _ch.invokeListMethod<Map>('editors') ?? [];
    _editorsCache = [
      for (final m in list)
        EditorApp(m['package'] as String, m['name'] as String,
            m['icon'] as Uint8List?)
    ];
  } catch (_) {
    return [];
  }
  return _editorsCache!;
}

Future<void> editInApp(BuildContext context, String path) async {
  final apps = photoEditors();
  final pkg = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
        child: FutureBuilder<List<EditorApp>>(
          future: apps,
          builder: (ctx, snap) {
            final list = snap.data;
            return Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Edit with',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              ),
              if (list == null)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator())
              else
                Flexible(
                  child: list.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                              'No photo editing apps found on this phone.'),
                        )
                      : GridView.count(
                          shrinkWrap: true,
                          crossAxisCount: 4,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          childAspectRatio: 0.82,
                          children: [
                            for (final a in list)
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => Navigator.pop(ctx, a.package),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    a.icon != null
                                        ? Image.memory(a.icon!,
                                            width: 48, height: 48)
                                        : const Icon(Icons.android, size: 48),
                                    const SizedBox(height: 6),
                                    Text(a.name,
                                        maxLines: 2,
                                        textAlign: TextAlign.center,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
              ListTile(
                leading: const Icon(Icons.apps),
                title: const Text('Other apps...'),
                onTap: () => Navigator.pop(ctx, ''),
              ),
            ]);
          },
        ),
      ),
    ),
  );
  if (pkg == null) return;
  final r =
      await _call('edit', {'path': path, 'package': pkg.isEmpty ? null : pkg});
  if (r != 'ok' && context.mounted) _toast(context, r);
}

// --------------------------------------------------------------------------
// Notes

/// A short text note kept for a photo (saved inside the app).
class PhotoNotes extends ChangeNotifier {
  Map<String, String> _notes = {};
  File? _file;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      _file = File(
          '${(await getApplicationSupportDirectory()).path}/photo_notes.json');
      if (await _file!.exists()) {
        _notes = (jsonDecode(await _file!.readAsString()) as Map)
            .cast<String, String>();
        notifyListeners();
      }
    } catch (_) {}
  }

  String? of(String path) => _notes[path];

  Future<void> set(String path, String? text) async {
    await load();
    final t = text?.trim() ?? '';
    t.isEmpty ? _notes.remove(path) : _notes[path] = t;
    notifyListeners();
    await _save();
  }

  /// Keeps the note when a photo is renamed, moved, hidden or shown again.
  Future<void> moved(String from, String to) async {
    await load();
    final n = _notes.remove(from);
    if (n == null) return;
    _notes[to] = n;
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    try {
      await _file?.writeAsString(jsonEncode(_notes));
    } catch (_) {}
  }
}

final PhotoNotes photoNotes = PhotoNotes();

Future<void> editPhotoNote(BuildContext context, String path) async {
  await photoNotes.load();
  if (!context.mounted) return;
  final old = photoNotes.of(path);
  final c = TextEditingController(text: old ?? '');
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(old == null ? 'Add note' : 'Edit note'),
      content: TextField(
        controller: c,
        autofocus: true,
        minLines: 3,
        maxLines: 8,
        decoration: const InputDecoration(
          hintText: 'Write anything about this photo',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        if (old != null)
          TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('Delete note')),
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: const Text('Save')),
      ],
    ),
  );
  if (r == null) return;
  await photoNotes.set(path, r);
}

// --------------------------------------------------------------------------
// Hidden photos

class HiddenPhoto {
  final String hiddenPath, originalPath;
  final DateTime hiddenAt;
  HiddenPhoto(this.hiddenPath, this.originalPath, this.hiddenAt);

  Map<String, dynamic> toJson() => {
        'h': hiddenPath,
        'o': originalPath,
        'd': hiddenAt.millisecondsSinceEpoch
      };

  static HiddenPhoto fromJson(Map j) => HiddenPhoto(j['h'] as String,
      j['o'] as String, DateTime.fromMillisecondsSinceEpoch(j['d'] as int));
}

/// Hiding moves a photo into a hidden folder that gallery apps skip. The
/// list of hidden photos opens with the fingerprint.
class HiddenPhotos {
  static final Directory dir = Directory('/storage/emulated/0/.AllInOneHidden');
  static File get _index => File('${dir.path}/index.json');
  static List<HiddenPhoto> entries = [];
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    try {
      if (await _index.exists()) {
        final list = jsonDecode(await _index.readAsString()) as List;
        entries = [for (final j in list) HiddenPhoto.fromJson(j as Map)];
      }
    } catch (_) {}
    entries.removeWhere((e) => !File(e.hiddenPath).existsSync());
    entries.sort((a, b) => b.hiddenAt.compareTo(a.hiddenAt));
    _loaded = true;
  }

  static Future<void> _save() async {
    await dir.create(recursive: true);
    final nomedia = File('${dir.path}/.nomedia');
    if (!await nomedia.exists()) await nomedia.create();
    await _index
        .writeAsString(jsonEncode([for (final e in entries) e.toJson()]));
  }

  static Future<void> _move(String from, String to) async {
    try {
      await File(from).rename(to);
    } on FileSystemException {
      await File(from).copy(to);
      await File(from).delete();
    }
  }

  static Future<HiddenPhoto> hide(String path) async {
    await load();
    await dir.create(recursive: true);
    final target =
        '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${baseName(path)}';
    await _move(path, target);
    final e = HiddenPhoto(target, path, DateTime.now());
    entries.insert(0, e);
    await _save();
    await photoNotes.moved(path, target);
    _scan([path]);
    return e;
  }

  /// Puts the photo back where it was. Returns where it went.
  static Future<String> unhide(HiddenPhoto e) async {
    var dest = e.originalPath;
    await Directory(dest.substring(0, dest.lastIndexOf('/')))
        .create(recursive: true);
    if (File(dest).existsSync()) {
      final dot = dest.lastIndexOf('.');
      final stem = dot > dest.lastIndexOf('/') ? dest.substring(0, dot) : dest;
      final ext = dot > dest.lastIndexOf('/') ? dest.substring(dot) : '';
      var n = 1;
      while (File('$stem ($n)$ext').existsSync()) {
        n++;
      }
      dest = '$stem ($n)$ext';
    }
    await _move(e.hiddenPath, dest);
    entries.remove(e);
    await _save();
    await photoNotes.moved(e.hiddenPath, dest);
    _scan([dest]);
    return dest;
  }

  static Future<void> deleteForever(HiddenPhoto e) async {
    try {
      await File(e.hiddenPath).delete();
    } catch (_) {}
    entries.remove(e);
    await _save();
    await photoNotes.set(e.hiddenPath, null);
  }

  static void _scan(List<String> paths) => _convert
      .invokeMethod('mediaScan', {'paths': paths}).catchError((_) => null);
}

/// The fingerprint-locked list of hidden photos.
class HiddenPhotosPage extends StatefulWidget {
  /// Called with the path a photo was put back to.
  final void Function(String path)? onUnhidden;
  const HiddenPhotosPage({super.key, this.onUnhidden});

  static Future<void> open(BuildContext context,
      {void Function(String path)? onUnhidden}) async {
    if (!await authenticate(context, 'Hidden photos')) return;
    await HiddenPhotos.load();
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => HiddenPhotosPage(onUnhidden: onUnhidden)));
  }

  @override
  State<HiddenPhotosPage> createState() => _HiddenPhotosPageState();
}

class _HiddenPhotosPageState extends State<HiddenPhotosPage> {
  final Set<HiddenPhoto> _sel = {};

  Future<void> _unhide(List<HiddenPhoto> list) async {
    for (final e in list) {
      try {
        final p = await HiddenPhotos.unhide(e);
        widget.onUnhidden?.call(p);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(_sel.clear);
    _toast(
        context,
        list.length == 1
            ? 'Photo is back in its album'
            : '${list.length} photos are back');
  }

  Future<void> _delete(List<HiddenPhoto> list) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(list.length == 1
            ? 'Delete this photo forever?'
            : 'Delete ${list.length} photos forever?'),
        content: const Text("This can't be undone."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    for (final e in list) {
      await HiddenPhotos.deleteForever(e);
    }
    if (mounted) setState(_sel.clear);
  }

  @override
  Widget build(BuildContext context) {
    final items = HiddenPhotos.entries;
    final selecting = _sel.isNotEmpty;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_sel.clear);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: selecting
              ? IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(_sel.clear))
              : null,
          title: Text(selecting ? '${_sel.length} selected' : 'Hidden photos'),
          actions: [
            const ReportAction(),
            if (selecting) ...[
              IconButton(
                tooltip: 'Select all',
                icon: const Icon(Icons.select_all),
                onPressed: () => setState(() => _sel.addAll(items)),
              ),
              IconButton(
                tooltip: 'Unhide',
                icon: const Icon(Icons.visibility_outlined),
                onPressed: () => _unhide(_sel.toList()),
              ),
              IconButton(
                tooltip: 'Delete forever',
                icon: const Icon(Icons.delete_forever_outlined),
                onPressed: () => _delete(_sel.toList()),
              ),
            ],
          ],
        ),
        body: items.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'No hidden photos.\nOpen a photo, tap More, then Hide.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : GridView.builder(
                padding: const EdgeInsets.all(4),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3, mainAxisSpacing: 4, crossAxisSpacing: 4),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final e = items[i];
                  final on = _sel.contains(e);
                  return GestureDetector(
                    onTap: () {
                      if (selecting) {
                        setState(() => on ? _sel.remove(e) : _sel.add(e));
                      } else {
                        _openViewer(i);
                      }
                    },
                    onLongPress: () =>
                        setState(() => on ? _sel.remove(e) : _sel.add(e)),
                    child: Stack(fit: StackFit.expand, children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SmartPhoto(e.hiddenPath,
                            fit: BoxFit.cover,
                            cacheWidth: (140 * dpr).round(),
                            onError: const ColoredBox(color: Colors.black26)),
                      ),
                      if (selecting)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Icon(
                              on
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              color: on
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.white),
                        ),
                    ]),
                  );
                },
              ),
      ),
    );
  }

  Future<void> _openViewer(int index) async {
    final items = [...HiddenPhotos.entries];
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _HiddenViewer(
          items: items, index: index, onUnhide: (e) => _unhide([e])),
    ));
    if (mounted) setState(() {});
  }
}

/// Simple viewer for hidden photos: swipe, zoom, unhide.
class _HiddenViewer extends StatefulWidget {
  final List<HiddenPhoto> items;
  final int index;
  final Future<void> Function(HiddenPhoto) onUnhide;
  const _HiddenViewer(
      {required this.items, required this.index, required this.onUnhide});

  @override
  State<_HiddenViewer> createState() => _HiddenViewerState();
}

class _HiddenViewerState extends State<_HiddenViewer> {
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _i = widget.index;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.items[_i];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_i + 1} / ${widget.items.length}'),
        actions: [
          const ReportAction(),
          IconButton(
            tooltip: 'Share',
            icon: const Icon(Icons.share),
            onPressed: () => SharePlus.instance
                .share(ShareParams(files: [XFile(e.hiddenPath)])),
          ),
          TextButton.icon(
            icon: const Icon(Icons.visibility_outlined, color: Colors.white),
            label: const Text('Unhide', style: TextStyle(color: Colors.white)),
            onPressed: () async {
              await widget.onUnhide(e);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.items.length,
        onPageChanged: (i) => setState(() => _i = i),
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 6,
          child: Center(
              child:
                  SmartPhoto(widget.items[i].hiddenPath, fit: BoxFit.contain)),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------------
// PDF

const pdfFolder = '/storage/emulated/0/Documents/All in One';

/// Asks for a name and options, then turns [paths] into one PDF.
Future<void> photosToPdf(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return;
  final stamp = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final defName = paths.length == 1
      ? baseName(paths.first).replaceAll(RegExp(r'\.[^.]+$'), '')
      : 'Photos ${stamp.year}-${two(stamp.month)}-${two(stamp.day)} ${two(stamp.hour)}.${two(stamp.minute)}';
  final name = TextEditingController(text: defName);
  var a4 = false;
  var small = true;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(paths.length == 1
            ? 'Make PDF'
            : 'Make PDF from ${paths.length} photos'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(
                    labelText: 'File name', suffixText: '.pdf'),
              ),
              const SizedBox(height: 16),
              const Text('Page size'),
              const SizedBox(height: 6),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Fit photo')),
                  ButtonSegment(value: true, label: Text('A4 paper')),
                ],
                selected: {a4},
                onSelectionChanged: (s) => set(() => a4 = s.first),
              ),
              const SizedBox(height: 16),
              const Text('Quality'),
              const SizedBox(height: 6),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Smaller file')),
                  ButtonSegment(value: false, label: Text('Original')),
                ],
                selected: {small},
                onSelectionChanged: (s) => set(() => small = s.first),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Make PDF')),
        ],
      ),
    ),
  );
  if (go != true || !context.mounted) return;
  var fileName = name.text.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  if (fileName.isEmpty) fileName = defName;

  final progress = ValueNotifier<int>(0);
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (_, n, __) => Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(
                child: Text(
                    'Making PDF... ${n < paths.length ? '${n + 1} / ${paths.length}' : 'saving'}')),
          ]),
        ),
      ),
    ),
  );
  String? out;
  String? error;
  try {
    out = await makePdf(paths, '$pdfFolder/$fileName.pdf',
        a4: a4, small: small, onPhoto: (i) => progress.value = i);
  } catch (e) {
    error = '$e';
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (out == null) {
    _toast(context, "Couldn't make the PDF: $error");
    return;
  }
  final shown = out.replaceFirst('/storage/emulated/0/', '');
  final kb = File(out).lengthSync() / 1024;
  final size = kb >= 1024
      ? '${(kb / 1024).toStringAsFixed(1)} MB'
      : '${kb.toStringAsFixed(0)} KB';
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.picture_as_pdf, size: 40),
      title: const Text('PDF ready'),
      content: Text('$shown\n$size'),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            SharePlus.instance.share(ShareParams(files: [XFile(out!)]));
          },
          child: const Text('Share'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            OpenFilex.open(out!);
          },
          child: const Text('Open'),
        ),
      ],
    ),
  );
}

/// Builds the PDF: one photo per page. Returns where it was saved.
Future<String> makePdf(List<String> paths, String target,
    {bool a4 = false,
    bool small = true,
    void Function(int done)? onPhoto}) async {
  final pages = <Uint8List>[];
  for (var i = 0; i < paths.length; i++) {
    onPhoto?.call(i);
    final b = await _pdfImageBytes(paths[i], small);
    if (b != null) pages.add(b);
  }
  onPhoto?.call(paths.length);
  if (pages.isEmpty) throw "the photos couldn't be read";
  var out = target;
  await Directory(out.substring(0, out.lastIndexOf('/')))
      .create(recursive: true);
  if (File(out).existsSync()) {
    final stem = out.substring(0, out.length - 4);
    var n = 1;
    while (File('$stem ($n).pdf').existsSync()) {
      n++;
    }
    out = '$stem ($n).pdf';
  }
  final bytes = await Isolate.run(() => _buildPdf(pages, a4));
  await File(out).writeAsBytes(bytes, flush: true);
  _convert.invokeMethod('mediaScan', {
    'paths': [out]
  }).catchError((_) => null);
  return out;
}

Future<Uint8List> _buildPdf(List<Uint8List> pages, bool a4) async {
  final doc = pw.Document(title: 'Photos', creator: 'All in One');
  for (final b in pages) {
    final img = pw.MemoryImage(b);
    final w = (img.width ?? 1).toDouble();
    final h = (img.height ?? 1).toDouble();
    final format = a4
        ? (w > h ? PdfPageFormat.a4.landscape : PdfPageFormat.a4)
        : PdfPageFormat(595, 595 * h / w);
    doc.addPage(pw.Page(
      pageFormat: format,
      margin: a4 ? const pw.EdgeInsets.all(24) : pw.EdgeInsets.zero,
      build: (_) => pw.Center(child: pw.Image(img, fit: pw.BoxFit.contain)),
    ));
  }
  return doc.save();
}

/// JPEG (or PNG) bytes for one photo. JPEGs are used as they are unless a
/// smaller file was asked for; other kinds are converted.
Future<Uint8List?> _pdfImageBytes(String path, bool small) async {
  try {
    final lower = path.toLowerCase();
    final jpg = lower.endsWith('.jpg') || lower.endsWith('.jpeg');
    // A HEIC photo has to go through the phone's decoder first.
    final source = await displayCopyOf(path, max: 2400) ?? path;
    final raw = await File(source).readAsBytes();
    if (jpg && (!small || raw.length < 600 * 1024)) return raw;
    const maxSide = 2000;
    final buf = await ui.ImmutableBuffer.fromUint8List(raw);
    final codec =
        await ui.instantiateImageCodecWithSize(buf, getTargetSize: (w, h) {
      final big = w > h ? w : h;
      if (!small || big <= maxSide)
        return ui.TargetImageSize(width: w, height: h);
      return ui.TargetImageSize(width: (w * maxSide / big).round());
    });
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgba != null) {
        final tmp =
            '${(await getTemporaryDirectory()).path}/pdf_${DateTime.now().microsecondsSinceEpoch}.jpg';
        try {
          await _convert.invokeMethod('encodeJpg', {
            'rgba': rgba.buffer.asUint8List(),
            'width': image.width,
            'height': image.height,
            'out': tmp,
          });
          final b = await File(tmp).readAsBytes();
          await File(tmp).delete();
          return b;
        } on MissingPluginException {
          // Desktop test build: no JPEG encoder, use PNG.
        }
      }
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return png?.buffer.asUint8List();
    } finally {
      image.dispose();
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}
