import 'dart:io';
import 'dart:typed_data';

import 'package:all_in_one/music_extras.dart';
import 'package:all_in_one/music_wave.dart';
import 'package:flutter_test/flutter_test.dart';

SongWave wave(List<List<int>> frames) => SongWave(Uint8List.fromList([for (final f in frames) ...f]));

void main() {
  test('the loudness at a moment, by band', () {
    final w = wave([
      [10, 20, 30, 40],
      [255, 200, 100, 0],
    ]);
    expect(w.frames, 2);
    expect(w.lengthMs, 100);
    expect(w.at(0), closeTo(10 / 255, 1e-9));
    expect(w.at(60, 1), closeTo(200 / 255, 1e-9));
    expect(w.at(99999, 3), 0, reason: 'past the end reads the last moment');
  });

  test('the seek bar keeps a short loud hit and fills the bar', () {
    final frames = List.generate(100, (i) => [i == 57 ? 200 : 20, 0, 0, 0]);
    final p = wave(frames).peaks(10);
    expect(p.length, 10);
    expect(p[5], 1.0, reason: 'the slice with the hit is the loudest, scaled to full');
    expect(p[0], closeTo(0.1, 1e-9));
  });

  test('bars rest when paused or silent, and lean bass left, treble right', () {
    final loud = wave(List.generate(40, (_) => [255, 255, 60, 60]));
    expect(visualiserBars(loud, 500, 8, playing: false).every((v) => v == 0), isTrue);
    expect(visualiserBars(wave(List.generate(40, (_) => [0, 0, 0, 0])), 500, 8).every((v) => v == 0), isTrue);
    final bars = visualiserBars(loud, 500, 8);
    expect(bars.first, greaterThan(bars.last));
  });

  test('a changed file gets a new saved waveform', () {
    expect(waveKey('/a.mp3', 10, 1), waveKey('/a.mp3', 10, 1));
    expect(waveKey('/a.mp3', 10, 1), isNot(waveKey('/a.mp3', 11, 1)));
    expect(waveKey('/a.mp3', 10, 1), isNot(waveKey('/a.mp3', 10, 2)));
  });

  test('streams have no waveform', () async {
    expect(await waveOf('https://radio.example/live'), isNull);
  });

  test('both start off', () {
    final m = MusicExtras();
    expect(m.waveSeek, isFalse);
    expect(m.visualiser, isFalse);
  });

  test('the phone side decodes the file and is added to the build', () {
    final kt = File('tools/audio_wave.kt').readAsStringSync();
    expect(kt, contains('MediaCodec'));
    expect(kt, isNot(contains('RECORD_AUDIO')));
    final patch = File('tools/patch_android.py').readAsStringSync();
    expect(patch, contains("'audio_wave.kt'"));
    expect(patch, contains('"waveform" -> background(result)'));
    expect(File('lib/now_playing_page.dart').readAsStringSync(), contains('WaveSeek('));
  });
}
