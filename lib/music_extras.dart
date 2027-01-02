import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'activity_profile.dart';
import 'library.dart';

/// Small music choices kept together, saved in music_extras.json.
///
/// The quality line, the song details and the two shelves are shown from
/// the start; the little vibration on the controls stays off until he turns
/// it on.
class MusicExtras extends ChangeNotifier {
  bool showSpecs = true;
  bool songDetails = true;
  bool shelves = true;
  bool haptics = false;
  /// The seek bar drawn as the song's waveform. Off until he turns it on.
  bool waveSeek = false;
  /// Bars that move with the music above the seek bar. Off at first too.
  bool visualiser = false;
  File? _file;

  Future<void> load() async {
    try {
      _file = File('${(await getApplicationSupportDirectory()).path}/music_extras.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        showSpecs = j['showSpecs'] != false;
        songDetails = j['songDetails'] != false;
        shelves = j['shelves'] != false;
        haptics = j['haptics'] == true;
        waveSeek = j['waveSeek'] == true;
        visualiser = j['visualiser'] == true;
      }
    } catch (_) {}
    notifyListeners();
  }

  void set({bool? showSpecs, bool? songDetails, bool? shelves, bool? haptics, bool? waveSeek, bool? visualiser}) {
    this.showSpecs = showSpecs ?? this.showSpecs;
    this.songDetails = songDetails ?? this.songDetails;
    this.shelves = shelves ?? this.shelves;
    this.haptics = haptics ?? this.haptics;
    this.waveSeek = waveSeek ?? this.waveSeek;
    this.visualiser = visualiser ?? this.visualiser;
    notifyListeners();
    _file?.writeAsString(jsonEncode({
      'showSpecs': this.showSpecs,
      'songDetails': this.songDetails,
      'shelves': this.shelves,
      'haptics': this.haptics,
      'waveSeek': this.waveSeek,
      'visualiser': this.visualiser,
    }));
  }
}

final MusicExtras musicExtras = MusicExtras();

/// A light tick under the finger, when he has turned it on.
void tapFeel() {
  if (musicExtras.haptics) HapticFeedback.selectionClick();
}

// ------------------------------------------------------------ audio quality

/// What a song file is: its kind, how finely it was recorded, how much
/// data a second of it takes.
class AudioSpecs {
  final String format;
  final int sampleRate; // Hz, 0 when not known
  final int bits; // 16, 24…, 0 when not known
  final int kbps; // 0 when not known
  final bool lossless;
  const AudioSpecs(
      {required this.format,
      this.sampleRate = 0,
      this.bits = 0,
      this.kbps = 0,
      this.lossless = false});

  /// Lossless, or finer than a CD.
  bool get hd => lossless || sampleRate > 48000 || bits > 16;

  /// "MP3 · 44.1 kHz · 320 kbps", "FLAC · 24-bit · 96 kHz".
  String get line {
    final parts = <String>[format];
    if (bits > 16) parts.add('$bits-bit');
    if (sampleRate > 0) {
      final k = sampleRate / 1000;
      parts.add('${k == k.roundToDouble() ? k.round() : k.toStringAsFixed(1)} kHz');
    }
    if (kbps > 0 && !lossless) parts.add('$kbps kbps');
    return parts.join(' · ');
  }
}

const _lossless = {'FLAC', 'WAV', 'ALAC', 'AIFF', 'APE', 'WV'};

String formatOf(String path) {
  final dot = path.lastIndexOf('.');
  final ext = dot < 0 ? '' : path.substring(dot + 1).toUpperCase();
  return switch (ext) {
    'M4A' || 'MP4' || 'AAC' => 'AAC',
    'OGG' || 'OGA' => 'OGG',
    'AIF' || 'AIFF' => 'AIFF',
    '' => 'AUDIO',
    _ => ext,
  };
}

/// Average data rate from the file size and length, in kbps.
int averageKbps(int sizeBytes, int durationMs) =>
    durationMs <= 0 || sizeBytes <= 0 ? 0 : (sizeBytes * 8 / durationMs).round();

/// A quick line for a song list, from what the library already knows.
String quickSpecLine(Track t) {
  final f = formatOf(t.path);
  final k = averageKbps(t.size, t.durationMs);
  return k > 0 && !_lossless.contains(f) ? '$f · $k kbps' : f;
}

/// How many times this song has played, from the activity record.
int playsOf(Track t) => activityProfile.plays['Music\n${t.title}'] ?? 0;

final _specCache = <String, AudioSpecs>{};

/// Reads the start of the file for the sample rate and bit depth.
Future<AudioSpecs> readSpecs(String path, {int size = 0, int durationMs = 0}) async {
  final hit = _specCache[path];
  if (hit != null) return hit;
  var specs = AudioSpecs(
      format: formatOf(path),
      kbps: averageKbps(size, durationMs),
      lossless: _lossless.contains(formatOf(path)));
  try {
    final f = File(path);
    final raf = await f.open();
    final head = await raf.read(256 * 1024);
    await raf.close();
    specs = parseSpecs(head, specs);
  } catch (_) {}
  _specCache[path] = specs;
  return specs;
}

/// The sample rate and bits from a file's first bytes, over [base].
AudioSpecs parseSpecs(Uint8List b, AudioSpecs base) {
  int at(int i) => i < b.length ? b[i] : 0;
  bool tag(int i, String s) {
    for (var k = 0; k < s.length; k++) {
      if (at(i + k) != s.codeUnitAt(k)) return false;
    }
    return true;
  }

  int find(String s, [int from = 0]) {
    for (var i = from; i + s.length <= b.length; i++) {
      if (tag(i, s)) return i;
    }
    return -1;
  }

  AudioSpecs make({int rate = 0, int bits = 0, String? format, bool? lossless, int? kbps}) =>
      AudioSpecs(
          format: format ?? base.format,
          sampleRate: rate,
          bits: bits,
          kbps: kbps ?? base.kbps,
          lossless: lossless ?? base.lossless);

  // FLAC: STREAMINFO right after "fLaC" (an ID3 tag may come first).
  final flac = find('fLaC');
  if (flac >= 0 && flac < 200000) {
    final s = flac + 8; // block header is 4 bytes
    final rate = (at(s + 10) << 12) | (at(s + 11) << 4) | (at(s + 12) >> 4);
    final bits = (((at(s + 12) & 0x1) << 4) | (at(s + 13) >> 4)) + 1;
    return make(rate: rate, bits: bits, format: 'FLAC', lossless: true);
  }
  // WAV: the "fmt " chunk.
  if (tag(0, 'RIFF') && tag(8, 'WAVE')) {
    final fmt = find('fmt ');
    if (fmt > 0) {
      final rate = at(fmt + 12) | (at(fmt + 13) << 8) | (at(fmt + 14) << 16) | (at(fmt + 15) << 24);
      final bits = at(fmt + 22) | (at(fmt + 23) << 8);
      return make(rate: rate, bits: bits, format: 'WAV', lossless: true);
    }
  }
  // Ogg: Opus always plays at 48 kHz; Vorbis says its rate.
  if (tag(0, 'OggS')) {
    if (find('OpusHead') >= 0) return make(rate: 48000, format: 'OPUS');
    final v = find('vorbis');
    if (v > 0) {
      final r = v + 6 + 5;
      return make(rate: at(r) | (at(r + 1) << 8) | (at(r + 2) << 16) | (at(r + 3) << 24));
    }
  }
  // MP4 / M4A: the sample entry (mp4a or alac) carries the rate.
  for (final kind in ['mp4a', 'alac']) {
    final e = find(kind);
    if (e > 4 && find('ftyp') >= 0) {
      final bits = (at(e + 22) << 8) | at(e + 23);
      final rate = (at(e + 28) << 8) | at(e + 29);
      if (rate > 0) {
        return make(
            rate: rate,
            bits: kind == 'alac' ? bits : 0,
            format: kind == 'alac' ? 'ALAC' : 'AAC',
            lossless: kind == 'alac');
      }
    }
  }
  // MP3: skip an ID3 tag, then read the first frame header.
  var i = 0;
  if (tag(0, 'ID3')) {
    final size = ((at(6) & 0x7f) << 21) | ((at(7) & 0x7f) << 14) | ((at(8) & 0x7f) << 7) | (at(9) & 0x7f);
    i = 10 + size;
  }
  final end = b.length - 4;
  for (var n = 0; i < end && n < 64 * 1024; i++, n++) {
    if (at(i) == 0xFF && (at(i + 1) & 0xE0) == 0xE0) {
      final version = (at(i + 1) >> 3) & 0x3; // 3 = MPEG1, 2 = MPEG2, 0 = MPEG2.5
      final layer = (at(i + 1) >> 1) & 0x3;
      final rateIndex = (at(i + 2) >> 2) & 0x3;
      if (version == 1 || layer == 0 || rateIndex == 3) continue;
      const rates = [44100, 48000, 32000];
      var rate = rates[rateIndex];
      if (version == 2) rate ~/= 2;
      if (version == 0) rate ~/= 4;
      return make(rate: rate, format: base.format == 'AUDIO' ? 'MP3' : base.format);
    }
  }
  return base;
}

// ------------------------------------------------------------ shelves

/// The songs he played last, newest first, without repeats.
List<Track> recentlyPlayed(List<Track> tracks, {int most = 12}) {
  final byTitle = <String, Track>{for (final t in tracks) t.title: t};
  final out = <Track>[];
  final seen = <String>{};
  for (final r in activityProfile.recent) {
    if (r['kind'] != 'Music') continue;
    final label = r['label'] as String? ?? '';
    final t = byTitle[label];
    if (t == null || !seen.add(t.path)) continue;
    out.add(t);
    if (out.length >= most) break;
  }
  return out;
}

/// The songs that came onto the phone last.
List<Track> recentlyAdded(List<Track> tracks, {int most = 12}) =>
    ([...tracks]..sort((a, b) => b.modified.compareTo(a.modified))).take(most).toList();
