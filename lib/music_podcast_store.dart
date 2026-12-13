import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'music_podcasts.dart';
import 'net_json.dart';

/// One episode kept on the phone.
class DownloadedEpisode {
  final String podcast;
  final String title;
  final String path;
  final String url;
  final String artwork;
  final int savedAt;

  const DownloadedEpisode({
    required this.podcast,
    required this.title,
    required this.path,
    required this.url,
    this.artwork = '',
    this.savedAt = 0,
  });

  Map<String, dynamic> toJson() => {
        'podcast': podcast,
        'title': title,
        'path': path,
        'url': url,
        'artwork': artwork,
        'saved': savedAt,
      };

  factory DownloadedEpisode.fromJson(Map j) => DownloadedEpisode(
        podcast: (j['podcast'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        path: (j['path'] ?? '') as String,
        url: (j['url'] ?? '') as String,
        artwork: (j['artwork'] ?? '') as String,
        savedAt: (j['saved'] ?? 0) as int,
      );
}

/// Podcast episodes downloaded for listening without internet.
class PodcastDownloads extends ChangeNotifier {
  final List<DownloadedEpisode> items = [];

  /// url → 0..1 while an episode is downloading.
  final Map<String, double> progress = {};
  final Map<String, String> errors = {};

  File? _index;
  Directory? _dir;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final base = await getApplicationSupportDirectory();
      _dir = Directory('${base.path}/podcasts');
      await _dir!.create(recursive: true);
      _index = File('${_dir!.path}/index.json');
      if (await _index!.exists()) {
        final list = jsonDecode(await _index!.readAsString()) as List;
        for (final raw in list) {
          final e = DownloadedEpisode.fromJson(Map<String, dynamic>.from(raw as Map));
          if (File(e.path).existsSync()) items.add(e);
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  bool isDownloaded(String url) => items.any((e) => e.url == url);

  DownloadedEpisode? byUrl(String url) {
    for (final e in items) {
      if (e.url == url) return e;
    }
    return null;
  }

  Future<void> _save() async {
    try {
      await _index?.writeAsString(jsonEncode([for (final e in items) e.toJson()]));
    } catch (_) {}
  }

  /// Downloads one episode next to the app's own files, never into the
  /// phone's music folders.
  Future<DownloadedEpisode?> download(Podcast p, PodcastEpisode ep) async {
    await load();
    if (!ep.url.toLowerCase().startsWith('https://')) {
      errors[ep.url] = 'This episode is only offered over an insecure address';
      notifyListeners();
      return null;
    }
    if (isDownloaded(ep.url)) return byUrl(ep.url);
    final dir = _dir;
    if (dir == null) return null;
    final dest = episodeFile(dir, p.name, ep);
    progress[ep.url] = 0;
    errors.remove(ep.url);
    notifyListeners();
    try {
      await httpDownload(
        ep.url,
        dest,
        onProgress: (got, total) {
          if (total > 0) {
            progress[ep.url] = (got / total).clamp(0.0, 1.0);
            notifyListeners();
          }
        },
      );
      final saved = DownloadedEpisode(
        podcast: p.name,
        title: ep.title,
        path: dest.path,
        url: ep.url,
        artwork: p.artwork,
        savedAt: DateTime.now().millisecondsSinceEpoch,
      );
      items.insert(0, saved);
      await _save();
      return saved;
    } on NetError catch (e) {
      errors[ep.url] = e.message;
      try {
        if (await dest.exists()) await dest.delete();
      } catch (_) {}
      return null;
    } catch (_) {
      errors[ep.url] = 'The download did not finish';
      try {
        if (await dest.exists()) await dest.delete();
      } catch (_) {}
      return null;
    } finally {
      progress.remove(ep.url);
      notifyListeners();
    }
  }

  Future<void> remove(DownloadedEpisode e) async {
    items.remove(e);
    await _save();
    try {
      final f = File(e.path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    notifyListeners();
  }
}

final PodcastDownloads podcastDownloads = PodcastDownloads();
