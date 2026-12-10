import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'library.dart';
import 'photos_page.dart' show photoLibrary, PhotoFolder;

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Asks where the new cover comes from (phone or internet) and sets it.
Future<void> changeCover(BuildContext context, Track t) async {
  final custom = musicLibrary.hasCustomCover(t.path);
  final pick = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Cover(path: t.cover, size: 44),
            title: Text(t.cover == null ? 'Add a cover' : 'Change the cover'),
            subtitle: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const Divider(height: 8),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from the phone'),
            onTap: () => Navigator.pop(ctx, 'phone'),
          ),
          ListTile(
            leading: const Icon(Icons.travel_explore),
            title: const Text('Search the internet'),
            onTap: () => Navigator.pop(ctx, 'web'),
          ),
          if (custom)
            ListTile(
              leading: const Icon(Icons.hide_image_outlined),
              title: const Text('Remove the cover I added'),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
        ],
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  Uint8List? bytes;
  if (pick == 'remove') {
    await musicLibrary.removeCustomCover(t.path);
    return;
  } else if (pick == 'phone') {
    final path = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const PhonePhotoPicker()));
    if (path == null) return;
    bytes = await File(path).readAsBytes();
  } else {
    final q = [t.artist, t.title].where((s) => s.isNotEmpty).join(' ');
    bytes = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(builder: (_) => WebCoverSearch(query: q)));
  }
  if (bytes == null || !context.mounted) return;
  try {
    final small = await shrinkImage(bytes);
    await musicLibrary.setCustomCover(t.path, small);
    if (context.mounted) _snack(context, 'Cover saved');
  } catch (e) {
    if (context.mounted) _snack(context, "Couldn't use that picture");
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
        appBar: AppBar(title: Text(_album == null ? 'Choose a picture' : baseName(_album!.path))),
        body: ListenableBuilder(
          listenable: photoLibrary,
          builder: (context, _) {
            final folders = photoLibrary.folders;
            if (folders.isEmpty) {
              return Center(
                child: photoLibrary.scanning
                    ? const CircularProgressIndicator()
                    : const Text('No photos found on the phone'),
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
      appBar: AppBar(title: const Text('Cover from the internet')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: TextField(
              controller: _q,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'Song or artist name',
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
                            Text(r.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall),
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
