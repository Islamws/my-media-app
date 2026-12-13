import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'library.dart';
import 'net_json.dart';

/// Covers found online for songs whose files have none. They are kept next to
/// the library index and never written into the song files.
class ArtworkStore extends ChangeNotifier {
  final Map<String, String> _files = {};
  File? _index;
  bool _loaded = false;
  bool busy = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      final d = Directory('${dir.path}/artwork');
      await d.create(recursive: true);
      _index = File('${d.path}/index.json');
      if (await _index!.exists()) {
        final j = jsonDecode(await _index!.readAsString()) as Map;
        j.forEach((key, value) {
          final path = value as String;
          if (File(path).existsSync()) _files[key as String] = path;
        });
      }
    } catch (_) {}
    notifyListeners();
  }

  /// The cover found online for this song, if there is one.
  String? coverFor(String songPath) {
    final file = _files[songPath];
    if (file == null) return null;
    return File(file).existsSync() ? file : null;
  }

  /// The best picture for a song: the one the user chose, the one inside the
  /// file, then the one found online.
  String? bestFor(Track? t) {
    if (t == null) return null;
    return t.cover ?? coverFor(t.path);
  }

  Future<void> _save() async {
    try {
      await _index?.writeAsString(jsonEncode(_files));
    } catch (_) {}
  }

  static String? _artUrl(Object? json, String title) {
    if (json is! Map) return null;
    final results = json['results'];
    if (results is! List) return null;
    final want = title.toLowerCase().trim();
    String? loose;
    for (final raw in results) {
      if (raw is! Map) continue;
      var art = (raw['artworkUrl100'] ?? raw['artworkUrl60'] ?? '').toString();
      if (art.isEmpty) continue;
      final name = (raw['trackName'] ?? raw['collectionName'] ?? '').toString().toLowerCase();
      art = art.replaceAll('100x100bb', '600x600bb').replaceAll('60x60bb', '600x600bb');
      if (want.isNotEmpty && name.contains(want)) return art;
      loose ??= art;
    }
    return loose;
  }

  /// Looks the song up online and keeps the cover it finds. Returns true when
  /// a new cover was stored.
  Future<bool> fetchFor(Track t, {bool force = false}) async {
    await load();
    if (!force && coverFor(t.path) != null) return false;
    final term = '${t.title} ${t.artist}'.trim();
    if (term.isEmpty) return false;
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': term,
      'media': 'music',
      'entity': 'song',
      'limit': '5',
    });
    final json = await httpGetJson(uri.toString());
    final art = _artUrl(json, t.title);
    if (art == null) return false;
    final bytes = await httpGetBytes(art);
    if (bytes.length < 100) return false;
    final dir = await getApplicationSupportDirectory();
    final f = File('${dir.path}/artwork/${t.path.hashCode.toUnsigned(32).toRadixString(16)}.jpg');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
    _files[t.path] = f.path;
    await _save();
    notifyListeners();
    return true;
  }

  /// Finds covers for songs that have none. [onProgress] gets how many are
  /// done and how many it will try.
  Future<int> fetchMissing(
    List<Track> songs, {
    int max = 25,
    void Function(int done, int total)? onProgress,
  }) async {
    if (busy) return 0;
    busy = true;
    notifyListeners();
    var found = 0;
    final todo = [
      for (final t in songs)
        if (t.cover == null && coverFor(t.path) == null) t
    ].take(max).toList();
    try {
      var done = 0;
      for (final t in todo) {
        onProgress?.call(done, todo.length);
        try {
          if (await fetchFor(t)) found++;
        } catch (_) {
          // One song failing (offline, not in the shop) must not stop the rest.
        }
        done++;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      onProgress?.call(done, todo.length);
    } finally {
      busy = false;
      notifyListeners();
    }
    return found;
  }
}

final ArtworkStore artworkStore = ArtworkStore();
