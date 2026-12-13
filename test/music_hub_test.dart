import '../lib/music_lyrics.dart';
import '../lib/music_podcasts.dart';
import '../lib/music_radio.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main() async {
  // ------------------------------------------------------------- radio
  final stations = RadioStation.listFrom([
    {
      'stationuuid': 'a',
      'name': 'Quran Radio',
      'url': 'http://old.example/stream',
      'url_resolved': 'http://new.example/stream',
      'country': 'Egypt',
      'tags': 'quran,islamic',
      'bitrate': 128,
    },
    // The same station under the same name is dropped.
    {'stationuuid': 'b', 'name': 'quran radio', 'url': 'http://other.example/s'},
    // No address at all is not a station.
    {'stationuuid': 'c', 'name': 'Broken'},
    // Not http is not playable.
    {'stationuuid': 'd', 'name': 'Odd', 'url': 'rtsp://x/y'},
  ]);
  check(stations.length == 1, 'one playable station expected, got ${stations.length}');
  check(stations.first.url == 'http://new.example/stream',
      'the resolved address wins: ${stations.first.url}');
  check(stations.first.detail.contains('Egypt'), 'country in the detail line');
  check(stations.first.detail.contains('quran'), 'tags in the detail line');
  check(RadioStation.listFrom('nonsense').isEmpty, 'a non-list answer is empty');

  // ---------------------------------------------------------- podcasts
  check(parseEpisodeDuration('1:02:03') == 3723, 'hours in a duration');
  check(parseEpisodeDuration('42:10') == 2530, 'minutes in a duration');
  check(parseEpisodeDuration('3723') == 3723, 'plain seconds');
  check(parseEpisodeDuration('') == 0, 'no duration');

  final date = parseFeedDate('Mon, 02 Jan 2006 15:04:05 +0000');
  check(date != null && date.year == 2006 && date.month == 1 && date.day == 2,
      'a feed date is read: $date');
  check(parseFeedDate('not a date') == null, 'rubbish dates are refused');

  const feedXml = '''<?xml version="1.0"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>My Show</title>
    <itunes:image href="http://img.example/show.jpg"/>
    <item>
      <title>Older</title>
      <pubDate>Mon, 02 Jan 2023 10:00:00 +0000</pubDate>
      <itunes:duration>25:00</itunes:duration>
      <enclosure url="http://audio.example/old.mp3" type="audio/mpeg"/>
    </item>
    <item>
      <title>Newer</title>
      <pubDate>Wed, 04 Jan 2023 10:00:00 +0000</pubDate>
      <itunes:duration>1:00:00</itunes:duration>
      <enclosure url="http://audio.example/new.mp3" type="audio/mpeg"/>
    </item>
    <item>
      <title>No audio</title>
      <pubDate>Thu, 05 Jan 2023 10:00:00 +0000</pubDate>
    </item>
  </channel>
</rss>''';
  final feed = parsePodcastFeed(feedXml);
  check(feed.title == 'My Show', 'channel title: ${feed.title}');
  check(feed.artwork == 'http://img.example/show.jpg', 'channel art: ${feed.artwork}');
  check(feed.episodes.length == 2, 'only episodes with audio, got ${feed.episodes.length}');
  check(feed.episodes.first.title == 'Newer', 'newest episode first');
  check(feed.episodes.first.durationSec == 3600, 'episode duration');
  check(feed.episodes.last.url == 'http://audio.example/old.mp3', 'episode audio address');

  check(safeFileName('a/b:c*d?') == 'a b c d', 'unsafe file name: ${safeFileName('a/b:c*d?')}');
  check(audioExtOf('http://x/y.mp3') == 'mp3', 'extension from the address');
  check(audioExtOf('http://x/stream') == 'mp3', 'mp3 when the address has none');

  // ------------------------------------------------------------ lyrics
  final lines = parseLrc('''
[00:12.50] First line
[00:20.00] Second line
[00:25.25][00:30.00] Twice
no timing here
''');
  check(lines.length == 4, 'every stamp makes a line, got ${lines.length}');
  check(lines.first.ms == 12500, 'first stamp in ms: ${lines.first.ms}');
  check(lines[1].text == 'Second line', 'the text without the stamp');
  check(lines[2].text == 'Twice' && lines[3].ms == 30000, 'a repeated line gets both times');

  check(lyricIndexAt(lines, 0) == -1, 'nothing before the first line');
  check(lyricIndexAt(lines, 12500) == 0, 'the line at its own time');
  check(lyricIndexAt(lines, 21999) == 1, 'the line still playing');
  check(lyricIndexAt(const [], 500) == -1, 'no lines');

  final picked = pickLyrics([
    {'trackName': 'Song', 'artistName': 'A', 'duration': 100.0, 'plainLyrics': 'only words'},
    {
      'trackName': 'Song',
      'artistName': 'A',
      'duration': 200.0,
      'plainLyrics': 'words',
      'syncedLyrics': '[00:01.00] one\n[00:02.00] two',
    },
    {'trackName': 'Song', 'artistName': 'A', 'instrumental': 'true'},
  ], durationMs: 201000);
  check(picked != null, 'a lyrics answer is picked');
  check(picked!.hasSynced, 'the timed version wins');
  check(picked.synced.length == 2, 'two timed lines');

  final saved = Lyrics.fromJson(picked.toJson());
  check(saved.synced.length == 2 && saved.synced.first.ms == 1000,
      'lyrics survive being saved');

  print('music hub helpers: all checks passed');
}
