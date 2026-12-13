import 'net_json.dart';

/// One internet radio station.
class RadioStation {
  final String id;
  final String name;
  final String url; // the stream itself
  final String favicon;
  final String country;
  final String tags;
  final String codec;
  final int bitrate;
  final int clicks;

  const RadioStation({
    required this.name,
    required this.url,
    this.id = '',
    this.favicon = '',
    this.country = '',
    this.tags = '',
    this.codec = '',
    this.bitrate = 0,
    this.clicks = 0,
  });

  /// Reads one station out of the directory's JSON. Null when the entry has
  /// no playable address or no name.
  static RadioStation? fromJson(Object? raw) {
    if (raw is! Map) return null;
    // Some stations are published with HTML escapes (&amp;) in the address,
    // which would break the stream's own parameters.
    String s(String key) => (raw[key] ?? '')
        .toString()
        .replaceAll('&amp;', '&')
        .replaceAll('&#38;', '&')
        .trim();
    final resolved = s('url_resolved');
    final plain = s('url');
    final url = resolved.isNotEmpty ? resolved : plain;
    if (url.isEmpty || !url.toLowerCase().startsWith('http')) return null;
    final name = s('name');
    if (name.isEmpty) return null;
    return RadioStation(
      id: s('stationuuid'),
      name: name,
      url: url,
      favicon: s('favicon'),
      country: s('country'),
      tags: s('tags'),
      codec: s('codec'),
      bitrate: int.tryParse(s('bitrate')) ?? 0,
      clicks: int.tryParse(s('clickcount')) ?? 0,
    );
  }

  /// A whole answer from the directory, without the duplicates that many
  /// stations publish under the same name.
  static List<RadioStation> listFrom(Object? json) {
    if (json is! List) return const [];
    final out = <RadioStation>[];
    final seen = <String>{};
    for (final raw in json) {
      final s = RadioStation.fromJson(raw);
      if (s == null) continue;
      if (!seen.add(s.name.toLowerCase())) continue;
      out.add(s);
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'favicon': favicon,
        'country': country,
        'tags': tags,
        'codec': codec,
        'bitrate': bitrate,
        'clicks': clicks,
      };

  factory RadioStation.fromSaved(Map j) => RadioStation(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        url: (j['url'] ?? '') as String,
        favicon: (j['favicon'] ?? '') as String,
        country: (j['country'] ?? '') as String,
        tags: (j['tags'] ?? '') as String,
        codec: (j['codec'] ?? '') as String,
        bitrate: (j['bitrate'] ?? 0) as int,
        clicks: (j['clicks'] ?? 0) as int,
      );

  /// The line under the name: where it is from and what it plays.
  String get detail {
    final bits = <String>[];
    if (country.isNotEmpty) bits.add(country);
    if (tags.isNotEmpty) {
      final few = tags.split(',').where((e) => e.trim().isNotEmpty).take(2);
      if (few.isNotEmpty) bits.add(few.join(', '));
    }
    if (bitrate > 0) bits.add('$bitrate kbps');
    return bits.join(' · ');
  }
}

/// A station to look for in the directory: what the chip says and how to ask.
class RadioGroup {
  final String label;
  final Map<String, String> query;
  const RadioGroup(this.label, this.query);
}

/// The chips at the top of Radio.
const radioGroups = <RadioGroup>[
  RadioGroup('Egypt', {'countrycode': 'EG'}),
  RadioGroup('Quran', {'tag': 'quran'}),
  RadioGroup('Arabic', {'tag': 'arabic'}),
  RadioGroup('Pop', {'tag': 'pop'}),
  RadioGroup('Chill', {'tag': 'chillout'}),
  RadioGroup('Jazz', {'tag': 'jazz'}),
  RadioGroup('Rock', {'tag': 'rock'}),
  RadioGroup('News', {'tag': 'news'}),
];

/// The public radio directory (radio-browser.info). Several mirrors answer
/// the same questions, so one being down does not break the tab.
class RadioDirectory {
  /// Only mirrors that actually answer are listed: at1 and nl1 stopped
  /// resolving, and a dead one would only slow the tab down.
  static const hosts = [
    'de1.api.radio-browser.info',
    'all.api.radio-browser.info',
    'de2.api.radio-browser.info',
  ];

  /// Stations for one chip.
  static Future<List<RadioStation>> group(RadioGroup g, {int limit = 80}) =>
      search(g.query, limit: limit);

  /// Stations whose name contains [term].
  static Future<List<RadioStation>> byName(String term, {int limit = 60}) =>
      search({'name': term}, limit: limit);

  static Future<List<RadioStation>> search(Map<String, String> query,
      {int limit = 60}) async {
    final params = <String, String>{
      ...query,
      'limit': '$limit',
      'hidebroken': 'true',
      'order': 'clickcount',
      'reverse': 'true',
    };
    NetError? last;
    var lastHost = '';
    for (final host in hosts) {
      try {
        final uri = Uri.https(host, '/json/stations/search', params);
        // Short: if a mirror is unreachable the next one should be tried
        // quickly instead of leaving the tab spinning.
        final json = await httpGetJson(uri.toString(),
            timeout: const Duration(seconds: 8));
        return RadioStation.listFrom(json);
      } on NetError catch (e) {
        last = e;
        lastHost = host;
      }
    }
    // The host is part of the message so a report of the problem says which
    // one the phone could not reach.
    throw NetError(last == null
        ? 'The radio directory is not reachable'
        : '${last.message} ($lastHost)');
  }
}
