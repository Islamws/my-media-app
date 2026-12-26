import 'diagnostics.dart';
import 'dart:convert';
import 'photo_display.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'library.dart';
import 'photos_page.dart' show photoLibrary, PhotoFolder, albumPrefs;
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr(text))));
}

/// Asks where the new cover comes from (phone or internet). Returns the
/// picture (or remove = true), or (null, false) when cancelled.
Future<(Uint8List?, bool remove)> pickCover(BuildContext context,
    {required String title, required String subtitle, String? cover, required String query, bool canRemove = false}) async {
  final pick = await showGlassSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Cover(path: cover, size: 44),
            title: Text(tr(title)),
            subtitle: Text(tr(subtitle), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const Divider(height: 8),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(tr('Choose from the phone')),
            onTap: () => Navigator.pop(ctx, 'phone'),
          ),
          ListTile(
            leading: const Icon(Icons.travel_explore),
            title: Text(tr('Search the internet')),
            onTap: () => Navigator.pop(ctx, 'web'),
          ),
          if (canRemove)
            ListTile(
              leading: const Icon(Icons.hide_image_outlined),
              title: Text(tr('Remove the cover I added')),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
        ],
      ),
    ),
  );
  if (pick == null || !context.mounted) return (null, false);
  if (pick == 'remove') return (null, true);
  Uint8List? bytes;
  if (pick == 'phone') {
    final path = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const PhonePhotoPicker()));
    if (path == null) return (null, false);
    bytes = await File(await displayCopyOf(path) ?? path).readAsBytes();
  } else {
    bytes = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(builder: (_) => WebCoverSearch(query: query)));
  }
  if (bytes == null) return (null, false);
  try {
    return (await shrinkImage(bytes), false);
  } catch (_) {
    if (context.mounted) _snack(context, "Couldn't use that picture");
    return (null, false);
  }
}

/// Asks where the new cover comes from (phone or internet) and sets it.
Future<void> changeCover(BuildContext context, Track t) async {
  final (bytes, remove) = await pickCover(
    context,
    title: t.cover == null ? 'Add a cover' : 'Change the cover',
    subtitle: t.title,
    cover: t.cover,
    query: [t.artist, t.title].where((s) => s.isNotEmpty).join(' '),
    canRemove: musicLibrary.hasCustomCover(t.path),
  );
  if (remove) {
    await musicLibrary.removeCustomCover(t.path);
    return;
  }
  if (bytes == null || !context.mounted) return;
  try {
    await musicLibrary.setCustomCover(t.path, bytes);
    if (context.mounted) _snack(context, 'Cover saved');
  } catch (e) {
    if (context.mounted) _snack(context, "Couldn't use that picture");
  }
}

/// One cover for every song of a folder.
Future<void> changeFolderCover(BuildContext context, String name, List<Track> songs) async {
  if (songs.isEmpty) return;
  final artists = songs.map((t) => t.artist).where((a) => a.isNotEmpty).toSet();
  final albums = songs.map((t) => t.album).where((a) => a.isNotEmpty).toSet();
  final query = [
    if (artists.length == 1) artists.first,
    albums.length == 1 ? albums.first : name,
  ].join(' ');
  final (bytes, remove) = await pickCover(
    context,
    title: tr('Cover for the whole folder'),
    subtitle: '$name · ${songs.length} songs',
    cover: songs.first.cover,
    query: query,
    canRemove: songs.any((t) => musicLibrary.hasCustomCover(t.path)),
  );
  if (!context.mounted) return;
  if (remove) {
    await musicLibrary.removeCoversForAll([for (final t in songs) t.path]);
    if (context.mounted) _snack(context, 'Covers removed');
    return;
  }
  if (bytes == null) return;
  final done = ValueNotifier(0);
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder<int>(
          valueListenable: done,
          builder: (_, n, __) => Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(tr('Adding the cover… $n / ${songs.length}'))),
          ]),
        ),
      ),
    ),
  );
  try {
    await musicLibrary.setCoverForAll([for (final t in songs) t.path], bytes,
        onProgress: (n) => done.value = n);
  } catch (_) {}
  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
    _snack(context, 'Cover added to ${songs.length} songs');
  }
}

/// Makes a big photo cover-sized (max 800 px), as JPEG when possible.
Future<Uint8List> shrinkImage(Uint8List bytes, {int max = 800}) async {
  final buf = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buf);
  final w = desc.width, h = desc.height;
  if (w <= max && h <= max && bytes.length < 400 * 1024) {
    desc.dispose();
    buf.dispose();
    return bytes;
  }
  final scale = max / (w > h ? w : h);
  final codec = await desc.instantiateCodec(
      targetWidth: (w * scale).round().clamp(1, max), targetHeight: (h * scale).round().clamp(1, max));
  final img = (await codec.getNextFrame()).image;
  try {
    final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final tmp = '${(await getTemporaryDirectory()).path}/cover_${DateTime.now().microsecondsSinceEpoch}.jpg';
    await const MethodChannel('allinone/convert').invokeMethod('encodeJpg', {
      'rgba': rgba!.buffer.asUint8List(),
      'width': img.width,
      'height': img.height,
      'out': tmp,
    });
    final out = await File(tmp).readAsBytes();
    File(tmp).delete().ignore();
    return out;
  } on MissingPluginException {
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  } finally {
    img.dispose();
  }
}

// ------------------------------------------------------------- phone ---

/// The phone's photo albums; tapping a photo returns its path.
class PhonePhotoPicker extends StatefulWidget {
  const PhonePhotoPicker({super.key});

  @override
  State<PhonePhotoPicker> createState() => _PhonePhotoPickerState();
}

class _PhonePhotoPickerState extends State<PhonePhotoPicker> {
  PhotoFolder? _album;

  @override
  void initState() {
    super.initState();
    if (photoLibrary.folders.isEmpty) photoLibrary.scan();
  }

  Widget _thumb(String path) => Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 300,
        errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black26),
      );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _album == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _album = null);
      },
      child: Scaffold(
        appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: Text(_album == null ? 'Choose a picture' : baseName(_album!.path))),
        body: ListenableBuilder(
          listenable: photoLibrary,
          builder: (context, _) {
            // Locked (fingerprint) and hidden albums stay private here.
            final folders = [
              for (final f in photoLibrary.folders)
                if (!albumPrefs.isLocked(f.path) && !albumPrefs.isHidden(f.path)) f
            ];
            if (folders.isEmpty) {
              return Center(
                child: photoLibrary.scanning
                    ? const CircularProgressIndicator()
                    : Text(tr('No photos found on the phone')),
              );
            }
            final a = _album;
            if (a == null) {
              return GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.82),
                itemCount: folders.length,
                itemBuilder: (_, i) {
                  final f = folders[i];
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _album = f),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox.expand(child: _thumb(f.photos.first.path)),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(baseName(f.path), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text('${f.photos.length}', style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  );
                },
              );
            }
            return GridView.builder(
              padding: const EdgeInsets.all(4),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 130, mainAxisSpacing: 4, crossAxisSpacing: 4),
              itemCount: a.photos.length,
              itemBuilder: (_, i) => InkWell(
                onTap: () => Navigator.pop(context, a.photos[i].path),
                child: _thumb(a.photos[i].path),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------- internet ---

class _WebResult {
  final String thumb;
  final String big;
  final String label;
  const _WebResult(this.thumb, this.big, this.label);
}

Future<Uint8List> _get(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    final b = BytesBuilder(copy: false);
    await for (final chunk in res) {
      b.add(chunk);
    }
    return b.takeBytes();
  } finally {
    client.close();
  }
}

/// Searches album art online (iTunes catalogue); returns the picked image.
class WebCoverSearch extends StatefulWidget {
  final String query;
  const WebCoverSearch({super.key, required this.query});

  @override
  State<WebCoverSearch> createState() => _WebCoverSearchState();
}

class _WebCoverSearchState extends State<WebCoverSearch> {
  late final _q = TextEditingController(text: widget.query);
  List<_WebResult> _results = [];
  bool _loading = false;
  bool _downloading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.query.trim().isNotEmpty) _search();
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final seen = <String>{};
      final out = <_WebResult>[];
      for (final entity in ['song', 'album']) {
        final url = Uri.https('itunes.apple.com', '/search',
            {'term': q, 'media': 'music', 'entity': entity, 'limit': '25'}).toString();
        final j = jsonDecode(utf8.decode(await _get(url))) as Map;
        for (final r in (j['results'] as List? ?? [])) {
          final m = r as Map;
          final art = m['artworkUrl100'] as String?;
          if (art == null || !seen.add(art)) continue;
          final name = (m['trackName'] ?? m['collectionName'] ?? '') as String;
          final who = (m['artistName'] ?? '') as String;
          out.add(_WebResult(art, art.replaceAll('100x100bb', '600x600bb'), '$name\n$who'));
        }
      }
      if (!mounted) return;
      setState(() {
        _results = out;
        _loading = false;
        if (out.isEmpty) _error = 'Nothing found. Try other words (song or artist name).';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = "Couldn't search. Check the internet connection.";
      });
    }
  }

  Future<void> _pick(_WebResult r) async {
    setState(() => _downloading = true);
    try {
      final bytes = await _get(r.big);
      if (mounted) Navigator.pop(context, bytes);
    } catch (_) {
      try {
        final bytes = await _get(r.thumb);
        if (mounted) Navigator.pop(context, bytes);
      } catch (_) {
        if (mounted) {
          setState(() => _downloading = false);
          _snack(context, "Couldn't download that picture");
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: Text(tr('Cover from the internet'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: TextField(
              controller: _q,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: tr('Song or artist name'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _search),
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
              ),
            ),
          ),
          if (_loading || _downloading) const LinearProgressIndicator(),
          Expanded(
            child: _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 170, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.74),
                    itemCount: _results.length,
                    itemBuilder: (_, i) {
                      final r = _results[i];
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _downloading ? null : () => _pick(r),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AspectRatio(
                              aspectRatio: 1,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.network(
                                  r.thumb.replaceAll('100x100bb', '300x300bb'),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black26),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(tr(r.label), maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
