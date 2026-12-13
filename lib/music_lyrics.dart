import 'net_json.dart';

/// One line of a timed lyric.
class LyricLine {
  final int ms;
  final String text;
  const LyricLine(this.ms, this.text);
}

/// A song's words, timed when the source has timings.
class Lyrics {
  final String trackName;
  final String artistName;
  final String plain;
  final List<LyricLine> synced;

  const Lyrics({
    required this.trackName,
    required this.artistName,
    this.plain = '',
    this.synced = const [],
  });

  bool get hasSynced => synced.length > 1;
  bool get isEmpty => plain.trim().isEmpty && synced.isEmpty;

  Map<String, dynamic> toJson() => {
        'track': trackName,
        'artist': artistName,
        'plain': plain,
        'synced': [
          for (final l in synced) {'ms': l.ms, 't': l.text}
        ],
      };

  factory Lyrics.fromJson(Map j) => Lyrics(
        trackName: (j['track'] ?? '') as String,
        artistName: (j['artist'] ?? '') as String,
        plain: (j['plain'] ?? '') as String,
        synced: [
          for (final raw in (j['synced'] as List? ?? const []))
            if (raw is Map)
              LyricLine(
                (raw['ms'] ?? 0) as int,
                (raw['t'] ?? '') as String,
              )
        ],
      );
}

final _stamp = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');

/// Reads LRC text ("[00:12.34] line") into timed lines, in order.
List<LyricLine> parseLrc(String lrc) {
  final out = <LyricLine>[];
  for (final rawLine in lrc.split('\n')) {
    final line = rawLine.replaceAll('\r', '');
    final stamps = _stamp.allMatches(line).toList();
    if (stamps.isEmpty) continue;
    final text = line.replaceAll(_stamp, '').trim();
    if (text.isEmpty) continue;
    for (final m in stamps) {
      final min = int.tryParse(m.group(1) ?? '') ?? 0;
      final sec = int.tryParse(m.group(2) ?? '') ?? 0;
      final fracText = m.group(3) ?? '';
      var frac = 0;
      if (fracText.isNotEmpty) {
        final padded = fracText.padRight(3, '0').substring(0, 3);
        frac = int.tryParse(padded) ?? 0;
      }
      out.add(LyricLine(min * 60000 + sec * 1000 + frac, text));
    }
  }
  out.sort((a, b) => a.ms.compareTo(b.ms));
  return out;
}

/// The line that is playing at [positionMs]. Null before the first line.
int lyricIndexAt(List<LyricLine> lines, int positionMs) {
  if (lines.isEmpty) return -1;
  var lo = 0;
  var hi = lines.length - 1;
  var found = -1;
  while (lo <= hi) {
    final mid = (lo + hi) ~/ 2;
    if (lines[mid].ms <= positionMs) {
      found = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return found;
}

/// Picks the best of several answers: the right song first, then a timed
/// version, then the one whose length is closest to the file's.
Lyrics? pickLyrics(List answers, {int durationMs = 0}) {
  Lyrics? best;
  var bestScore = -1 << 30;
  for (final raw in answers) {
    if (raw is! Map) continue;
    String s(String key) => (raw[key] ?? '').toString().trim();
    final plain = s('plainLyrics');
    final syncedText = s('syncedLyrics');
    final synced = syncedText.isEmpty ? <LyricLine>[] : parseLrc(syncedText);
    if (plain.isEmpty && synced.isEmpty) continue;
    if (s('instrumental') == 'true' && plain.isEmpty) continue;
    var score = 0;
    if (synced.length > 1) score += 40;
    if (plain.isNotEmpty) score += 10;
    final duration = double.tryParse(s('duration'));
    if (durationMs > 0 && duration != null && duration > 0) {
      final diff = (duration * 1000 - durationMs).abs();
      if (diff < 2000) {
        score += 50;
      } else if (diff < 6000) {
        score += 20;
      } else if (diff > 30000) {
        score -= 30;
      }
    }
    if (score > bestScore) {
      bestScore = score;
      best = Lyrics(
        trackName: s('trackName'),
        artistName: s('artistName'),
        plain: plain,
        synced: synced,
      );
    }
  }
  return best;
}

/// Lyrics from lrclib.net, a free and openly licensed lyrics database.
class LyricsApi {
  static Future<Lyrics?> find(
    String title,
    String artist, {
    int durationMs = 0,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return null;
    final params = <String, String>{'track_name': cleanTitle};
    if (artist.trim().isNotEmpty) params['artist_name'] = artist.trim();
    final uri = Uri.https('lrclib.net', '/api/search', params);
    final json = await httpGetJson(uri.toString());
    if (json is! List) return null;
    return pickLyrics(json, durationMs: durationMs);
  }
}
