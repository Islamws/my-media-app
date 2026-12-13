import 'dart:io';

import 'package:xml/xml.dart';

import 'net_json.dart';

/// A podcast found in the Apple directory.
class Podcast {
  final String name;
  final String artist;
  final String feedUrl;
  final String artwork;
  final String genre;
  final int episodes;

  const Podcast({
    required this.name,
    required this.artist,
    required this.feedUrl,
    this.artwork = '',
    this.genre = '',
    this.episodes = 0,
  });

  static Podcast? fromJson(Object? raw) {
    if (raw is! Map) return null;
    String s(String key) => (raw[key] ?? '').toString().trim();
    final feed = s('feedUrl');
    if (feed.isEmpty || !feed.toLowerCase().startsWith('http')) return null;
    final name = s('collectionName').isEmpty ? s('trackName') : s('collectionName');
    if (name.isEmpty) return null;
    final art = s('artworkUrl600').isNotEmpty ? s('artworkUrl600') : s('artworkUrl100');
    return Podcast(
      name: name,
      artist: s('artistName'),
      feedUrl: feed,
      artwork: art,
      genre: s('primaryGenreName'),
      episodes: int.tryParse(s('trackCount')) ?? 0,
    );
  }

  static List<Podcast> listFrom(Object? json) {
    if (json is! Map) return const [];
    final results = json['results'];
    if (results is! List) return const [];
    final out = <Podcast>[];
    final seen = <String>{};
    for (final raw in results) {
      final p = Podcast.fromJson(raw);
      if (p == null) continue;
      if (!seen.add(p.feedUrl)) continue;
      out.add(p);
    }
    return out;
  }
}

/// One episode of a podcast.
class PodcastEpisode {
  final String title;
  final String url;
  final String description;
  final int durationSec;
  final DateTime? date;

  const PodcastEpisode({
    required this.title,
    required this.url,
    this.description = '',
    this.durationSec = 0,
    this.date,
  });

  String get durationText {
    if (durationSec <= 0) return '';
    final h = durationSec ~/ 3600;
    final m = (durationSec % 3600) ~/ 60;
    return h > 0 ? '$h h $m min' : '$m min';
  }
}

/// What a podcast's feed says: the show and its episodes, newest first.
class PodcastFeed {
  final String title;
  final String artwork;
  final String description;
  final List<PodcastEpisode> episodes;

  const PodcastFeed({
    required this.title,
    required this.episodes,
    this.artwork = '',
    this.description = '',
  });
}

XmlElement? _kid(XmlElement parent, String local) {
  for (final child in parent.children.whereType<XmlElement>()) {
    if (child.name.local.toLowerCase() == local.toLowerCase()) return child;
  }
  return null;
}

List<XmlElement> _kids(XmlElement parent, String local) => [
      for (final child in parent.children.whereType<XmlElement>())
        if (child.name.local.toLowerCase() == local.toLowerCase()) child,
    ];

String _text(XmlElement parent, String local) =>
    _kid(parent, local)?.innerText.trim() ?? '';

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

/// Reads a feed date such as "Mon, 02 Jan 2006 15:04:05 +0000".
DateTime? parseFeedDate(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final direct = DateTime.tryParse(t);
  if (direct != null) return direct;
  final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?')
      .firstMatch(t);
  if (m == null) return null;
  final day = int.tryParse(m.group(1) ?? '');
  final month = _months[(m.group(2) ?? '').toLowerCase()];
  var year = int.tryParse(m.group(3) ?? '');
  final hour = int.tryParse(m.group(4) ?? '');
  final minute = int.tryParse(m.group(5) ?? '');
  final second = int.tryParse(m.group(6) ?? '0') ?? 0;
  if (day == null || month == null || year == null || hour == null || minute == null) {
    return null;
  }
  if (year < 100) year += 2000;
  return DateTime.utc(year, month, day, hour, minute, second);
}

/// Reads "1:02:03", "62:03" or plain seconds ("3723") into seconds.
int parseEpisodeDuration(String text) {
  final t = text.trim();
  if (t.isEmpty) return 0;
  final parts = t.split(':');
  if (parts.length == 1) {
    final v = double.tryParse(parts.first);
    return v == null ? 0 : v.round();
  }
  var total = 0;
  for (final p in parts) {
    final v = int.tryParse(p.trim());
    if (v == null) return 0;
    total = total * 60 + v;
  }
  return total;
}

/// Reads a podcast RSS feed. Throws [FormatException] when it is not XML.
PodcastFeed parsePodcastFeed(String xmlText) {
  final doc = XmlDocument.parse(xmlText);
  XmlElement? channel;
  for (final c in doc.findAllElements('channel')) {
    channel = c;
    break;
  }
  final root = channel ?? doc.rootElement;
  final title = _text(root, 'title');
  var artwork = '';
  final itunesImage = _kid(root, 'image');
  if (itunesImage != null) artwork = itunesImage.getAttribute('href') ?? '';
  if (artwork.isEmpty) {
    final image = _kid(root, 'image');
    if (image != null) artwork = _text(image, 'url');
  }
  final description = _text(root, 'description').isNotEmpty
      ? _text(root, 'description')
      : _text(root, 'summary');
  final episodes = <PodcastEpisode>[];
  final seen = <String>{};
  for (final item in _kids(root, 'item')) {
    final enclosure = _kid(item, 'enclosure');
    var url = enclosure?.getAttribute('url')?.trim() ?? '';
    if (url.isEmpty) {
      final media = _kid(item, 'content');
      url = media?.getAttribute('url')?.trim() ?? '';
    }
    if (url.isEmpty || !url.toLowerCase().startsWith('http')) continue;
    if (!seen.add(url)) continue;
    final name = _text(item, 'title');
    episodes.add(PodcastEpisode(
      title: name.isEmpty ? 'Episode ${episodes.length + 1}' : name,
      url: url,
      description: _text(item, 'description').isNotEmpty
          ? _text(item, 'description')
          : _text(item, 'summary'),
      durationSec: parseEpisodeDuration(_text(item, 'duration')),
      date: parseFeedDate(_text(item, 'pubDate')),
    ));
  }
  // Newest first; episodes without a date keep the feed order at the end.
  episodes.sort((a, b) {
    final da = a.date;
    final db = b.date;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  });
  return PodcastFeed(
    title: title,
    artwork: artwork,
    description: description,
    episodes: episodes,
  );
}

/// The Apple podcast directory: search and the show's feed.
class PodcastDirectory {
  static Future<List<Podcast>> search(String term, {int limit = 30}) async {
    final q = term.trim();
    if (q.isEmpty) return const [];
    for (final country in ['eg', '']) {
      final params = <String, String>{
        'media': 'podcast',
        'term': q,
        'limit': '$limit',
        if (country.isNotEmpty) 'country': country,
      };
      final uri = Uri.https('itunes.apple.com', '/search', params);
      final json = await httpGetJson(uri.toString());
      final found = Podcast.listFrom(json);
      if (found.isNotEmpty) return found;
    }
    return const [];
  }

  /// The episodes of a show, read from its own feed.
  static Future<PodcastFeed> feed(String feedUrl) async {
    final text = await httpGetText(feedUrl, timeout: const Duration(seconds: 30));
    try {
      return parsePodcastFeed(text);
    } on XmlException {
      throw const NetError('This podcast feed could not be read');
    }
  }
}

/// Keeps a file name safe on Android.
String safeFileName(String name) {
  final cleaned = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final cut = cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
  return cut.isEmpty ? 'episode' : cut;
}

/// The file extension a download should keep (mp3 when the URL says nothing).
String audioExtOf(String url) {
  final path = Uri.tryParse(url)?.path ?? '';
  final dot = path.lastIndexOf('.');
  if (dot == -1) return 'mp3';
  final ext = path.substring(dot + 1).toLowerCase();
  if (ext.length > 4 || ext.isEmpty) return 'mp3';
  return ext;
}

/// The file an episode downloads to.
File episodeFile(Directory dir, String podcastName, PodcastEpisode e) {
  final folder = Directory('${dir.path}/${safeFileName(podcastName)}');
  return File('${folder.path}/${safeFileName(e.title)}.${audioExtOf(e.url)}');
}
