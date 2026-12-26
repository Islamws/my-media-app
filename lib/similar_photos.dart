import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'app_language.dart' show tr;
import 'delete_flow.dart';
import 'diagnostics.dart';
import 'photo_display.dart' show thumbOf;
import 'photos_model.dart';

// ------------------------------------------------------------------ the maths

/// A 64-bit picture fingerprint (difference hash) from a 9×8 grey picture,
/// row by row: each bit says whether a pixel is brighter than its right
/// neighbour. Two photos that look alike, even at other sizes or after
/// WhatsApp's compression, get fingerprints a few bits apart.
int differenceHash(List<int> grey9x8) {
  assert(grey9x8.length == 72);
  var hash = 0;
  for (var y = 0; y < 8; y++) {
    for (var x = 0; x < 8; x++) {
      hash = (hash << 1) | (grey9x8[y * 9 + x] > grey9x8[y * 9 + x + 1] ? 1 : 0);
    }
  }
  return hash;
}

/// How many bits differ between two fingerprints.
int bitsApart(int a, int b) {
  var v = a ^ b;
  var n = 0;
  while (v != 0) {
    v &= v - 1;
    n++;
  }
  return n;
}

/// Photos whose fingerprints are at most [maxBits] apart, in groups of two or
/// more. Candidates are found by splitting the fingerprint into eight bytes:
/// two fingerprints at most seven bits apart always share at least one
/// whole byte, so only photos sharing a byte are compared.
List<List<String>> groupSimilar(Map<String, int> hashes, {int maxBits = 6}) {
  assert(maxBits <= 7);
  final paths = hashes.keys.toList();
  final parent = List<int>.generate(paths.length, (i) => i);
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  for (var chunk = 0; chunk < 8; chunk++) {
    final buckets = <int, List<int>>{};
    for (var i = 0; i < paths.length; i++) {
      final key = (hashes[paths[i]]! >> (chunk * 8)) & 0xff;
      buckets.putIfAbsent(key, () => []).add(i);
    }
    for (final b in buckets.values) {
      if (b.length < 2 || b.length > 400) continue; // a flat byte says little
      for (var x = 0; x < b.length; x++) {
        for (var y = x + 1; y < b.length; y++) {
          final i = b[x], j = b[y];
          if (find(i) == find(j)) continue;
          if (bitsApart(hashes[paths[i]]!, hashes[paths[j]]!) <= maxBits) {
            parent[find(i)] = find(j);
          }
        }
      }
    }
  }
  final groups = <int, List<String>>{};
  for (var i = 0; i < paths.length; i++) {
    groups.putIfAbsent(find(i), () => []).add(paths[i]);
  }
  return groups.values.where((g) => g.length > 1).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
}

// ------------------------------------------------------------ fingerprints

/// Fingerprints already worked out, kept so a second look is quick. A photo
/// that changed (size or date) is worked out again.
class _HashStore {
  final Map<String, List<int>> _saved = {};
  File? _file;

  Future<void> load() async {
    try {
      _file = File('${(await getApplicationSupportDirectory()).path}/similar_photos.json');
      if (await _file!.exists()) {
        final m = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
        m.forEach((k, v) => _saved[k] = (v as List).cast<int>());
      }
    } catch (_) {/* start fresh */}
  }

  int? get(PhotoFile p) {
    final s = _saved[p.path];
    if (s == null || s.length != 3) return null;
    return s[0] == p.size && s[1] == p.modified.millisecondsSinceEpoch ? s[2] : null;
  }

  void put(PhotoFile p, int hash) =>
      _saved[p.path] = [p.size, p.modified.millisecondsSinceEpoch, hash];

  Future<void> save(Set<String> keep) async {
    _saved.removeWhere((k, _) => !keep.contains(k));
    try {
      await _file?.writeAsString(jsonEncode(_saved));
    } catch (_) {}
  }
}

Future<int?> _fingerprint(String path) async {
  final small = await thumbOf(path, 256);
  if (small == null) return null;
  final codec = await ui.instantiateImageCodec(await File(small).readAsBytes(),
      targetWidth: 9, targetHeight: 8);
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  frame.image.dispose();
  codec.dispose();
  if (data == null) return null;
  final grey = <int>[
    for (var i = 0; i < 72; i++)
      (data.getUint8(i * 4) * 299 + data.getUint8(i * 4 + 1) * 587 + data.getUint8(i * 4 + 2) * 114) ~/ 1000
  ];
  return differenceHash(grey);
}

// ------------------------------------------------------------------ the page

/// Photos that look alike: bursts, the same picture saved twice at other
/// sizes, a photo and its WhatsApp copy. Nothing is ticked until he ticks it;
/// what he ticks goes to the Recycle Bin, so it can be brought back.
class SimilarPhotosPage extends StatefulWidget {
  const SimilarPhotosPage({super.key});

  @override
  State<SimilarPhotosPage> createState() => _SimilarPhotosPageState();
}

class _SimilarPhotosPageState extends State<SimilarPhotosPage> {
  List<List<String>>? _groups;
  final _ticked = <String>{};
  final _sizes = <String, int>{};
  int _done = 0, _total = 0;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _groups = null;
      _ticked.clear();
      _done = 0;
    });
    final photos = [for (final f in photoLibrary.folders) ...f.photos];
    _total = photos.length;
    final store = _HashStore();
    await store.load();
    final hashes = <String, int>{};
    for (final p in photos) {
      if (!mounted) return;
      _sizes[p.path] = p.size;
      var h = store.get(p);
      if (h == null) {
        try {
          h = await _fingerprint(p.path);
        } catch (_) {
          h = null;
        }
        if (h != null) store.put(p, h);
      }
      if (h != null) hashes[p.path] = h;
      _done++;
      if (_done % 25 == 0 && mounted) setState(() {});
    }
    await store.save(hashes.keys.toSet());
    if (!mounted) return;
    setState(() => _groups = groupSimilar(hashes));
  }

  void _keepBest(List<String> g) {
    final best = g.reduce((a, b) => (_sizes[a] ?? 0) >= (_sizes[b] ?? 0) ? a : b);
    setState(() {
      for (final p in g) {
        if (p == best) {
          _ticked.remove(p);
        } else {
          _ticked.add(p);
        }
      }
    });
  }

  Future<void> _moveTicked() async {
    final paths = _ticked.toList();
    setState(() => _moving = true);
    final moved = await binPaths(context, paths, afterDelete: photoLibrary.remove);
    if (!mounted) return;
    setState(() {
      _moving = false;
      _ticked.removeAll(paths);
      _groups = [
        for (final g in _groups ?? const <List<String>>[])
          if (g.where((p) => !paths.contains(p)).length > 1)
            g.where((p) => !paths.contains(p)).toList()
      ];
    });
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('$moved moved to the Recycle Bin'))));
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Similar photos')), actions: [
        const ReportAction(),
        IconButton(
            onPressed: groups == null || _moving ? null : _scan,
            icon: const Icon(Icons.refresh),
            tooltip: tr('Scan again')),
      ]),
      bottomNavigationBar: groups == null || groups.isEmpty
          ? null
          : SafeArea(
              child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: _ticked.isEmpty || _moving ? null : _moveTicked,
                icon: const Icon(Icons.delete_outline),
                label: Text(_ticked.isEmpty
                    ? tr('Tick the photos to remove')
                    : tr('Move ${_ticked.length} to the Recycle Bin')),
              ),
            )),
      body: SafeArea(child: () {
        if (groups == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
                const SizedBox(height: 12),
                Text(tr('Looking at photos $_done of $_total'), textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text(tr('The first look takes a while; the next ones are quick.'),
                    textAlign: TextAlign.center, style: TextStyle(color: muted)),
              ]),
            ),
          );
        }
        if (groups.isEmpty) {
          return Center(
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('No similar photos found.'), textAlign: TextAlign.center)));
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: groups.length,
          itemBuilder: (context, i) {
            final g = groups[i];
            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(tr('${g.length} similar photos'))),
                    TextButton(onPressed: () => _keepBest(g), child: Text(tr('Keep the largest'))),
                  ]),
                  SizedBox(
                    height: 112,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      for (final p in g) _tile(p),
                    ]),
                  ),
                ]),
              ),
            );
          },
        );
      }()),
    );
  }

  Widget _tile(String path) {
    final ticked = _ticked.contains(path);
    return GestureDetector(
      onTap: () => setState(() => ticked ? _ticked.remove(path) : _ticked.add(path)),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Stack(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: FutureBuilder<String?>(
              future: thumbOf(path, 256),
              builder: (context, snap) => SizedBox(
                width: 112,
                height: 112,
                child: snap.data == null
                    ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest)
                    : Image.file(File(snap.data!), fit: BoxFit.cover, cacheWidth: 224),
              ),
            ),
          ),
          if (ticked)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black45,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.delete_outline, color: Colors.white, size: 32),
              ),
            ),
          PositionedDirectional(
            bottom: 4,
            start: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
              child: Text(_sizeText(_sizes[path] ?? 0),
                  style: const TextStyle(color: Colors.white, fontSize: 11)),
            ),
          ),
        ]),
      ),
    );
  }

  String _sizeText(int b) => b >= 1024 * 1024
      ? '${(b / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(b / 1024).round()} KB';
}
