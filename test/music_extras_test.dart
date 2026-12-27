import 'dart:io';
import 'dart:typed_data';

import 'package:all_in_one/library.dart';
import 'package:all_in_one/music_extras.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const mp3 = AudioSpecs(format: 'MP3');

  test('an MP3 frame header gives the sample rate, after an ID3 tag', () {
    final b = Uint8List(64);
    b.setAll(0, 'ID3'.codeUnits);
    b[9] = 10; // a 10-byte tag
    b.setAll(20, [0xFF, 0xFB, 0x90, 0x00]); // MPEG1 layer 3, 44.1 kHz
    expect(parseSpecs(b, mp3).sampleRate, 44100);
    b[22] = 0x94; // 48 kHz
    expect(parseSpecs(b, mp3).sampleRate, 48000);
  });

  test('FLAC STREAMINFO gives 24-bit 96 kHz and HD', () {
    final b = Uint8List(64);
    b.setAll(0, 'fLaC'.codeUnits);
    // rate 96000 = 0x17700 over 20 bits, then channels-1 (3 bits), bits-1 (5 bits) = 23
    const s = 8;
    b[s + 10] = 0x17;
    b[s + 11] = 0x70;
    b[s + 12] = 0x02 | 0x01; // low rate nibble 0, channels 1 (stereo), top bit of 23
    b[s + 13] = 0x70; // rest of 23 (0b0111) in the high nibble
    final specs = parseSpecs(b, const AudioSpecs(format: 'FLAC', lossless: true));
    expect(specs.sampleRate, 96000);
    expect(specs.bits, 24);
    expect(specs.hd, isTrue);
    expect(specs.line, 'FLAC · 24-bit · 96 kHz');
  });

  test('WAV fmt chunk gives the rate and bits', () {
    final b = Uint8List(64);
    b.setAll(0, 'RIFF'.codeUnits);
    b.setAll(8, 'WAVEfmt '.codeUnits);
    final d = ByteData.sublistView(b);
    d.setUint32(24, 44100, Endian.little);
    d.setUint16(34, 16, Endian.little);
    final specs = parseSpecs(b, const AudioSpecs(format: 'WAV', lossless: true));
    expect(specs.sampleRate, 44100);
    expect(specs.bits, 16);
    expect(specs.hd, isTrue, reason: 'lossless counts as HD');
  });

  test('the line reads like a label', () {
    expect(const AudioSpecs(format: 'MP3', sampleRate: 44100, kbps: 320).line, 'MP3 · 44.1 kHz · 320 kbps');
    expect(const AudioSpecs(format: 'MP3', sampleRate: 44100, kbps: 320).hd, isFalse);
  });

  test('a song list line comes from size and length alone', () {
    const t = Track(path: '/a/song.mp3', title: 'x', durationMs: 240000, size: 9600000);
    expect(quickSpecLine(t), 'MP3 · 320 kbps');
    expect(quickSpecLine(const Track(path: '/a/b.flac', title: 'y', durationMs: 1000, size: 100000)), 'FLAC');
  });

  test('recently added is newest first', () {
    final list = recentlyAdded(const [
      Track(path: '/a', title: 'a', modified: 1),
      Track(path: '/b', title: 'b', modified: 3),
      Track(path: '/c', title: 'c', modified: 2),
    ]);
    expect(list.map((t) => t.path), ['/b', '/c', '/a']);
  });

  test('vibration stays off, and every turntable look keeps the volume bar', () {
    expect(MusicExtras().haptics, isFalse);
    final src = File('lib/now_playing_orbit.dart').readAsStringSync();
    expect(src, contains('VolumeBar(iconColor: look.mute)'));
    for (final body in ['_DialBody', '_BoxyBody', '_CassetteBody', '_RingBody']) {
      final start = src.indexOf('class $body');
      final end = src.indexOf('\nclass ', start + 10);
      expect(src.substring(start, end < 0 ? src.length : end), contains('_OrbitFoot(look: look)'),
          reason: '$body has the volume bar');
    }
  });
}
