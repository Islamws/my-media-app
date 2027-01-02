// The video player's newer tools, kept apart from the page so they can be
// tested on their own: a part that repeats (A-B), the subtitle lines as marks
// on the seek bar, the subtitle look he set, the subtitle language he picks
// most, and the sound: audio delay, a boost past 100% and night mode.
//
// The ideas come from VLC Redesigned (LGPL, ideas only); written anew here.

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// One subtitle line and when it is on screen.
class SubtitleCue {
  final int startMs;
  final int endMs;
  final String text;
  const SubtitleCue(this.startMs, this.endMs, this.text);
}

final RegExp _srtTime = RegExp(
    r'(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})');
final RegExp _vttTime = RegExp(
    r'(?:(\d{1,2}):)?(\d{2}):(\d{2})\.(\d{1,3})\s*-->\s*(?:(\d{1,2}):)?(\d{2}):(\d{2})\.(\d{1,3})');

int _ms(String? h, String m, String s, String frac) {
  final f = frac.padRight(3, '0').substring(0, 3);
  return ((int.tryParse(h ?? '0') ?? 0) * 3600 + int.parse(m) * 60 + int.parse(s)) * 1000 + int.parse(f);
}

String _plain(String text) => text
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll(RegExp(r'\{[^}]*\}'), '')
    .replaceAll(r'\N', '\n')
    .replaceAll(r'\n', '\n')
    .trim();

/// The lines of an .srt, .vtt or .ass/.ssa file, in time order. Anything it
/// can not read is skipped, so a damaged file gives what it can.
List<SubtitleCue> parseSubtitles(String content, String path) {
  final lower = path.toLowerCase();
  final out = <SubtitleCue>[];
  final text = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceFirst('\uFEFF', '');
  if (lower.endsWith('.ass') || lower.endsWith('.ssa')) {
    var fields = <String>[];
    for (final line in text.split('\n')) {
      if (line.startsWith('Format:') && fields.isEmpty) {
        fields = line.substring(7).split(',').map((f) => f.trim().toLowerCase()).toList();
      }
      if (!line.startsWith('Dialogue:')) continue;
      final f = fields.isEmpty ? ['layer', 'start', 'end', 'style', 'name', 'marginl', 'marginr', 'marginv', 'effect', 'text'] : fields;
      final parts = line.substring(9).split(',');
      if (parts.length < f.length) continue;
      final si = f.indexOf('start'), ei = f.indexOf('end'), ti = f.indexOf('text');
      if (si < 0 || ei < 0 || ti < 0) continue;
      final t = RegExp(r'(\d+):(\d{2}):(\d{2})[.](\d{1,3})');
      final a = t.firstMatch(parts[si].trim()), b = t.firstMatch(parts[ei].trim());
      if (a == null || b == null) continue;
      final words = _plain(parts.sublist(ti).join(','));
      if (words.isEmpty) continue;
      out.add(SubtitleCue(_ms(a[1], a[2]!, a[3]!, a[4]!), _ms(b[1], b[2]!, b[3]!, b[4]!), words));
    }
  } else {
    final vtt = lower.endsWith('.vtt');
    for (final block in text.split(RegExp(r'\n\s*\n'))) {
      final lines = block.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final m = (vtt ? _vttTime : _srtTime).firstMatch(lines[i]) ?? _srtTime.firstMatch(lines[i]);
        if (m == null) continue;
        final words = _plain(lines.sublist(i + 1).join('\n'));
        if (words.isNotEmpty) {
          out.add(SubtitleCue(_ms(m[1], m[2]!, m[3]!, m[4]!), _ms(m[5], m[6]!, m[7]!, m[8]!), words));
        }
        break;
      }
    }
  }
  out.sort((a, b) => a.startMs.compareTo(b.startMs));
  return out;
}

/// The line on screen at [ms], or the next one starting within [near] ms;
/// null when nothing is said there.
SubtitleCue? cueAt(List<SubtitleCue> cues, int ms, {int near = 1500}) {
  if (cues.isEmpty) return null;
  var lo = 0, hi = cues.length - 1, found = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (cues[mid].startMs <= ms) {
      found = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (found >= 0 && cues[found].endMs >= ms) return cues[found];
  final next = found + 1;
  if (next < cues.length && cues[next].startMs - ms <= near) return cues[next];
  return null;
}

/// A language as a short code, whatever form a track gives it in:
/// "ar", "ara", "ar-EG", "Arabic", "العربية" all read as "ar".
String? langCode(String? raw) {
  if (raw == null) return null;
  final s = raw.trim().toLowerCase();
  if (s.isEmpty || s == 'und' || s == 'unknown') return null;
  const names = {
    'arabic': 'ar', 'العربية': 'ar', 'عربي': 'ar', 'ara': 'ar',
    'english': 'en', 'eng': 'en', 'french': 'fr', 'fre': 'fr', 'fra': 'fr',
    'spanish': 'es', 'spa': 'es', 'german': 'de', 'ger': 'de', 'deu': 'de',
    'turkish': 'tr', 'tur': 'tr', 'italian': 'it', 'ita': 'it', 'portuguese': 'pt', 'por': 'pt',
    'russian': 'ru', 'rus': 'ru', 'japanese': 'ja', 'jpn': 'ja', 'korean': 'ko', 'kor': 'ko',
    'chinese': 'zh', 'chi': 'zh', 'zho': 'zh', 'hindi': 'hi', 'hin': 'hi', 'persian': 'fa', 'per': 'fa', 'fas': 'fa',
  };
  if (names.containsKey(s)) return names[s];
  final head = s.split(RegExp(r'[-_.\s]')).first;
  if (names.containsKey(head)) return names[head];
  if (head.length == 2 && RegExp(r'^[a-z]{2}$').hasMatch(head)) return head;
  return null;
}

/// How often each subtitle language was picked by hand. After [enough]
/// picks of one language, and more of it than of any other, new videos can
/// start with it.
class SubLangMemory {
  final Map<String, int> counts;
  SubLangMemory([Map<String, int>? counts]) : counts = counts ?? {};

  static const int enough = 3;

  void record(String? language) {
    final code = langCode(language);
    if (code == null) return;
    counts[code] = (counts[code] ?? 0) + 1;
  }

  String? preferred() {
    if (counts.isEmpty) return null;
    final sorted = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final top = sorted.first;
    if (top.value < enough) return null;
    if (sorted.length > 1 && sorted[1].value == top.value) return null;
    return top.key;
  }
}

/// The volumes past 100% he can pick: mpv's own gain, on top of the phone's.
const List<int> boostSteps = [100, 125, 150, 200];

/// Night mode: the booms of the low end turned down and the band where
/// voices sit turned up, so speech carries at a low volume. The app's mpv
/// is built with one audio filter from ffmpeg, the equalizer, so this is
/// made of equalizer bands alone (no compressor or loudness filter there).
const String nightFilter = 'lavfi=[equalizer=f=60:t=q:w=0.8:g=-9,'
    'equalizer=f=150:t=q:w=1:g=-5,'
    'equalizer=f=2200:t=q:w=1.2:g=4,'
    'equalizer=f=9000:t=q:w=1:g=-2]';

/// The ffmpeg filters the app's mpv build has (libmpv-android-video-build:
/// --disable-filters, then only overlay and equalizer).
const Set<String> builtFilters = {'equalizer', 'overlay'};

/// What the A-B button does next, from what is set now.
enum AbStep { setA, setB, clear }

AbStep abNext(int? a, int? b) => a == null ? AbStep.setA : (b == null ? AbStep.setB : AbStep.clear);

/// The look and the choices of the player that stay between videos.
class PlayerPrefs {
  static double subSize = 20;
  static double subY = 0.88;
  static int subColor = 0xFFFFFFFF;
  static bool subBackground = true;
  static bool subBold = false;
  /// Start new videos in the subtitle language he picks most. Off at first.
  static bool autoSubLang = false;
  static bool nightMode = false;
  static SubLangMemory langs = SubLangMemory();

  static bool _loaded = false;
  static File? _file;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/player_prefs.json');
      if (await _file!.exists()) read(jsonDecode(await _file!.readAsString()) as Map);
    } catch (_) {/* A bad file just means the defaults. */}
  }

  static void read(Map m) {
    subSize = ((m['subSize'] as num?)?.toDouble() ?? 20).clamp(12, 42).toDouble();
    subY = ((m['subY'] as num?)?.toDouble() ?? 0.88).clamp(0.08, 0.91).toDouble();
    subColor = (m['subColor'] as int?) ?? 0xFFFFFFFF;
    subBackground = m['subBackground'] != false;
    subBold = m['subBold'] == true;
    autoSubLang = m['autoSubLang'] == true;
    nightMode = m['nightMode'] == true;
    final raw = m['langs'];
    langs = SubLangMemory(raw is Map ? {for (final e in raw.entries) '${e.key}': (e.value as num).toInt()} : {});
  }

  static Map<String, Object> toJson() => {
        'subSize': subSize, 'subY': subY, 'subColor': subColor, 'subBackground': subBackground,
        'subBold': subBold, 'autoSubLang': autoSubLang, 'nightMode': nightMode, 'langs': langs.counts,
      };

  static Future<void> save() async {
    final f = _file;
    if (f == null) return;
    try {
      await f.writeAsString(jsonEncode(toJson()));
    } catch (_) {}
  }
}
