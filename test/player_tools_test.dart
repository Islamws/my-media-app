import 'dart:io';

import 'package:all_in_one/player_tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an .srt becomes lines with their times', () {
    const srt = '1\r\n00:00:01,500 --> 00:00:03,000\r\n<i>Hello</i>\r\nthere\r\n\r\n'
        '2\r\n00:01:02,000 --> 00:01:04,250\r\nمرحبا\r\n';
    final cues = parseSubtitles(srt, '/x/film.ar.srt');
    expect(cues.length, 2);
    expect(cues[0].startMs, 1500);
    expect(cues[0].endMs, 3000);
    expect(cues[0].text, 'Hello\nthere');
    expect(cues[1].startMs, 62000);
    expect(cues[1].text, 'مرحبا');
  });

  test('a .vtt, with or without hours', () {
    const vtt = 'WEBVTT\n\n00:05.000 --> 00:07.000\nShort\n\n01:00:00.100 --> 01:00:01.000 align:start\nLong\n';
    final cues = parseSubtitles(vtt, 'a.vtt');
    expect(cues.map((c) => c.startMs), [5000, 3600100]);
    expect(cues.last.text, 'Long');
  });

  test('an .ass reads its Dialogue lines and drops the styling', () {
    const ass = '[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
        r'Dialogue: 0,0:00:10.00,0:00:12.50,Default,,0,0,0,,{\i1}Hi, you\Nthere' '\n';
    final cues = parseSubtitles(ass, 'a.ass');
    expect(cues.length, 1);
    expect(cues.first.startMs, 10000);
    expect(cues.first.endMs, 12500);
    expect(cues.first.text, 'Hi, you\nthere');
  });

  test('the line at a moment, or the one about to start', () {
    final cues = [const SubtitleCue(1000, 2000, 'a'), const SubtitleCue(5000, 6000, 'b')];
    expect(cueAt(cues, 1500)?.text, 'a');
    expect(cueAt(cues, 4000)?.text, 'b'); // starts within a second and a half
    expect(cueAt(cues, 3000), isNull);
    expect(cueAt(const [], 10), isNull);
  });

  test('languages read the same whatever form a track gives', () {
    for (final s in ['ar', 'ara', 'ar-EG', 'Arabic', 'العربية']) {
      expect(langCode(s), 'ar', reason: s);
    }
    expect(langCode('eng'), 'en');
    expect(langCode('und'), isNull);
    expect(langCode(null), isNull);
  });

  test('a language is remembered after three picks, and only a clear favourite', () {
    final m = SubLangMemory();
    m.record('ara');
    m.record('ar');
    expect(m.preferred(), isNull);
    m.record('Arabic');
    expect(m.preferred(), 'ar');
    m..record('en')..record('en')..record('eng');
    expect(m.preferred(), isNull, reason: 'a tie picks nothing');
  });

  test('the A-B button goes start, end, off', () {
    expect(abNext(null, null), AbStep.setA);
    expect(abNext(1000, null), AbStep.setB);
    expect(abNext(1000, 5000), AbStep.clear);
  });

  test('the remembered language and night mode start off; the look is kept in range', () {
    PlayerPrefs.read({});
    expect(PlayerPrefs.autoSubLang, isFalse);
    expect(PlayerPrefs.nightMode, isFalse);
    PlayerPrefs.read({'subSize': 99, 'subY': -1, 'langs': {'ar': 4}});
    expect(PlayerPrefs.subSize, 42);
    expect(PlayerPrefs.subY, 0.08);
    expect(PlayerPrefs.langs.preferred(), 'ar');
    PlayerPrefs.read(PlayerPrefs.toJson());
    expect(PlayerPrefs.langs.preferred(), 'ar');
  });

  test('the player hands the work to mpv', () {
    final src = File('lib/video_player_page.dart').readAsStringSync();
    for (final p in ["'ab-loop-a'", "'ab-loop-b'", "'audio-delay'", "'volume-max'", "'af'"]) {
      expect(src, contains(p), reason: p);
    }
    expect(boostSteps.last, 200);
    // Only filters the app's mpv really has: anything else makes mpv refuse
    // the whole chain and night mode would do nothing.
    final used = RegExp(r'(?:\[|,)([a-z_]+)=').allMatches(nightFilter).map((m) => m[1]!).toSet();
    expect(used, isNotEmpty);
    expect(builtFilters.containsAll(used), isTrue, reason: '$used');
    // The boost is never kept: every video starts at 100%.
    expect(PlayerPrefs.toJson().containsKey('boost'), isFalse);
  });
}
