import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:audio_metadata_reader/audio_metadata_reader.dart' as meta;
import 'package:flutter/services.dart';

const _channel = MethodChannel('allinone/audio');

String extOf(String path) {
  final slash = path.lastIndexOf('/');
  final dot = path.lastIndexOf('.');
  return dot > slash ? path.substring(dot + 1).toLowerCase() : '';
}

/// Formats the trimmer can cut, and the extension of the file it makes.
String? trimOutputExt(String path) {
  switch (extOf(path)) {
    case 'mp3':
      return 'mp3';
    case 'wav':
      return 'wav';
    case 'm4a':
    case 'aac':
    case 'mp4':
      return 'm4a';
  }
  return null;
}

/// Cuts [startMs]..[endMs] of [src] into the new file [out].
/// MP3 and WAV are cut here without re-encoding; M4A/AAC by Android.
Future<void> trimAudio(String src, String out, int startMs, int endMs,
    {String? title}) async {
  switch (extOf(src)) {
    case 'mp3':
      await Isolate.run(() => trimMp3(src, out, startMs, endMs, title: title));
    case 'wav':
      await Isolate.run(() => trimWav(src, out, startMs, endMs));
    default:
      await _channel.invokeMethod('trim',
          {'path': src, 'out': out, 'startMs': startMs, 'endMs': endMs});
  }
}

/// 'ok', 'permission' (the user must allow "Modify system settings")
/// or 'notfound'.
Future<String> setAsRingtone(String path, String type) async {
  final r = await _channel.invokeMethod<String>('setRingtone', {'path': path, 'type': type});
  return r ?? 'failed';
}

Future<bool> canWriteSettings() async =>
    await _channel.invokeMethod<bool>('canWriteSettings') ?? false;

Future<void> openWriteSettings() => _channel.invokeMethod('openWriteSettings');

/// Saves title / artist / album into the file (MP3, M4A or FLAC), off the
/// UI thread. Empty values remove the field.
Future<void> saveTags(String path, String title, String artist, String album) =>
    Isolate.run(() => _saveTags(path, title.trim(), artist.trim(), album.trim()));

void _saveTags(String path, String title, String artist, String album) {
  if (extOf(path) == 'mp3') {
    writeMp3Tags(path, title: title, artist: artist, album: album);
  } else {
    meta.updateMetadata(File(path), (m) {
      m.setTitle(title.isEmpty ? null : title);
      m.setArtist(artist.isEmpty ? null : artist);
      m.setAlbum(album.isEmpty ? null : album);
    });
  }
}

// ---------------------------------------------------------------- MP3 ---

const _br1 = [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448];
const _br2 = [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384];
const _br3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
const _brL1v2 = [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256];
const _brV2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];

/// One MPEG audio frame header: its length in bytes, samples, sample rate.
class _Frame {
  final int length;
  final int samples;
  final int rate;
  const _Frame(this.length, this.samples, this.rate);
}

_Frame? _frameAt(Uint8List b, int i) {
  if (i + 4 > b.length) return null;
  if (b[i] != 0xFF || b[i + 1] & 0xE0 != 0xE0) return null;
  final ver = (b[i + 1] >> 3) & 3; // 3 = MPEG1, 2 = MPEG2, 0 = MPEG2.5
  final layer = (b[i + 1] >> 1) & 3; // 1 = III, 2 = II, 3 = I
  final bri = b[i + 2] >> 4;
  final sri = (b[i + 2] >> 2) & 3;
  if (ver == 1 || layer == 0 || bri == 0 || bri == 15 || sri == 3) return null;
  final pad = (b[i + 2] >> 1) & 1;
  final v1 = ver == 3;
  final rate = [44100, 48000, 32000][sri] ~/ (v1 ? 1 : (ver == 2 ? 2 : 4));
  int kbps;
  if (v1) {
    kbps = (layer == 3 ? _br1 : layer == 2 ? _br2 : _br3)[bri];
  } else {
    kbps = (layer == 3 ? _brL1v2 : _brV2)[bri];
  }
  final bps = kbps * 1000;
  int len, samples;
  if (layer == 3) {
    len = (12 * bps ~/ rate + pad) * 4;
    samples = 384;
  } else if (layer == 2) {
    len = 144 * bps ~/ rate + pad;
    samples = 1152;
  } else {
    len = (v1 ? 144 : 72) * bps ~/ rate + pad;
    samples = v1 ? 1152 : 576;
  }
  if (len < 24) return null;
  return _Frame(len, samples, rate);
}

int _id3Size(Uint8List b) {
  if (b.length < 10 || b[0] != 0x49 || b[1] != 0x44 || b[2] != 0x33) return 0;
  final size = (b[6] & 0x7F) << 21 | (b[7] & 0x7F) << 14 | (b[8] & 0x7F) << 7 | (b[9] & 0x7F);
  final footer = b[3] == 4 && b[5] & 0x10 != 0 ? 10 : 0;
  return 10 + size + footer;
}

bool _isInfoFrame(Uint8List b, int i, int len) {
  final end = (i + len).clamp(0, b.length);
  final s = String.fromCharCodes(b.sublist(i + 4, end));
  return s.contains('Xing') || s.contains('Info') || s.contains('VBRI');
}

/// Cuts an MP3 at frame boundaries (no re-encoding, so no quality loss).
void trimMp3(String src, String out, int startMs, int endMs, {String? title}) {
  final b = File(src).readAsBytesSync();
  var i = _id3Size(b);
  final builder = BytesBuilder(copy: false);
  var samples = 0; // samples before the current frame
  var first = true;
  var kept = 0;
  while (i + 4 <= b.length) {
    final f = _frameAt(b, i);
    // A real frame is followed by another frame (or the end of the file).
    if (f == null ||
        (i + f.length + 4 <= b.length && _frameAt(b, i + f.length) == null &&
            !_tagAt(b, i + f.length))) {
      if (_tagAt(b, i)) break;
      i++;
      continue;
    }
    if (first) {
      first = false;
      if (_isInfoFrame(b, i, f.length)) {
        i += f.length;
        continue;
      }
    }
    final ms = samples * 1000 ~/ f.rate;
    if (ms >= endMs) break;
    if (ms >= startMs) {
      final end = (i + f.length).clamp(0, b.length);
      builder.add(Uint8List.sublistView(b, i, end));
      kept++;
    }
    samples += f.samples;
    i += f.length;
  }
  if (kept == 0) throw const FormatException('Nothing to save in that range');
  final f = File(out);
  final sink = f.openSync(mode: FileMode.write);
  try {
    if (title != null && title.isNotEmpty) {
      sink.writeFromSync(buildId3({'TIT2': title}));
    }
    sink.writeFromSync(builder.takeBytes());
  } finally {
    sink.closeSync();
  }
}

bool _tagAt(Uint8List b, int i) {
  if (i + 3 > b.length) return false;
  final s = String.fromCharCodes(b.sublist(i, (i + 8).clamp(0, b.length)));
  return s.startsWith('TAG') || s.startsWith('APETAGEX') || s.startsWith('ID3');
}

// ---------------------------------------------------------------- WAV ---

void trimWav(String src, String out, int startMs, int endMs) {
  final b = File(src).readAsBytesSync();
  final bd = ByteData.sublistView(b);
  if (b.length < 12 || ascii.decode(b.sublist(0, 4)) != 'RIFF' ||
      ascii.decode(b.sublist(8, 12)) != 'WAVE') {
    throw const FormatException('Not a WAV file');
  }
  Uint8List? fmt;
  var dataStart = -1, dataLen = 0;
  var p = 12;
  while (p + 8 <= b.length) {
    final id = ascii.decode(b.sublist(p, p + 4), allowInvalid: true);
    var len = bd.getUint32(p + 4, Endian.little);
    final body = p + 8;
    if (id == 'fmt ') fmt = b.sublist(body, (body + len).clamp(0, b.length));
    if (id == 'data') {
      if (body + len > b.length) len = b.length - body;
      dataStart = body;
      dataLen = len;
      break;
    }
    p = body + len + (len & 1);
  }
  if (fmt == null || fmt.length < 16 || dataStart < 0) {
    throw const FormatException('Damaged WAV file');
  }
  final fd = ByteData.sublistView(fmt);
  final byteRate = fd.getUint32(8, Endian.little);
  final align = fd.getUint16(12, Endian.little).clamp(1, 1 << 16);
  int at(int ms) {
    final x = (byteRate * ms ~/ 1000) ~/ align * align;
    return x.clamp(0, dataLen - dataLen % align);
  }

  final s = at(startMs), e = at(endMs);
  if (e <= s) throw const FormatException('Nothing to save in that range');
  final len = e - s;
  final head = ByteData(12 + 8 + fmt.length + (fmt.length & 1) + 8);
  var o = 0;
  void tag(String t) {
    for (final c in t.codeUnits) {
      head.setUint8(o++, c);
    }
  }

  tag('RIFF');
  head.setUint32(o, head.lengthInBytes - 8 + len, Endian.little);
  o += 4;
  tag('WAVE');
  tag('fmt ');
  head.setUint32(o, fmt.length, Endian.little);
  o += 4;
  for (final x in fmt) {
    head.setUint8(o++, x);
  }
  if (fmt.length & 1 == 1) head.setUint8(o++, 0);
  tag('data');
  head.setUint32(o, len, Endian.little);
  final sink = File(out).openSync(mode: FileMode.write);
  try {
    sink.writeFromSync(head.buffer.asUint8List());
    sink.writeFromSync(Uint8List.sublistView(b, dataStart + s, dataStart + e));
  } finally {
    sink.closeSync();
  }
}

// ------------------------------------------------------------ ID3 tags ---

Uint8List _textFrameBody(String text) {
  // Encoding 1: UTF-16 with a byte-order mark; works in ID3 v2.3 and v2.4.
  final out = BytesBuilder();
  out.add([1, 0xFF, 0xFE]);
  for (final u in text.codeUnits) {
    out.add([u & 0xFF, u >> 8]);
  }
  return out.takeBytes();
}

List<int> _ss(int n) => [(n >> 21) & 0x7F, (n >> 14) & 0x7F, (n >> 7) & 0x7F, n & 0x7F];
List<int> _be(int n) => [(n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF];

Uint8List _frame(String id, Uint8List body, int major) => Uint8List.fromList([
      ...ascii.encode(id),
      ...(major == 4 ? _ss(body.length) : _be(body.length)),
      0,
      0,
      ...body,
    ]);

Uint8List _tag(List<Uint8List> frames, int major) {
  final body = BytesBuilder();
  for (final f in frames) {
    body.add(f);
  }
  body.add(Uint8List(256)); // padding, so the next edit can be quicker
  final bytes = body.takeBytes();
  return Uint8List.fromList([0x49, 0x44, 0x33, major, 0, 0, ..._ss(bytes.length), ...bytes]);
}

/// A new ID3v2.3 tag holding just these text frames.
Uint8List buildId3(Map<String, String> text) => _tag([
      for (final e in text.entries)
        if (e.value.trim().isNotEmpty) _frame(e.key, _textFrameBody(e.value.trim()), 3),
    ], 3);

/// Front-cover picture frame body.
Uint8List _apicBody(Uint8List image) {
  final png = image.length > 4 && image[0] == 0x89 && image[1] == 0x50;
  return Uint8List.fromList([
    0, // text encoding: latin-1
    ...ascii.encode(png ? 'image/png' : 'image/jpeg'), 0,
    3, // picture type: front cover
    0, // empty description
    ...image,
  ]);
}

/// Embeds [image] as the cover of an MP3 (other tags are kept).
Future<void> saveMp3Cover(String path, Uint8List image) =>
    Isolate.run(() => writeMp3Tags(path, cover: image));

Uint8List _deUnsync(Uint8List b) {
  final out = BytesBuilder();
  for (var i = 0; i < b.length; i++) {
    out.addByte(b[i]);
    if (b[i] == 0xFF && i + 1 < b.length && b[i + 1] == 0) i++;
  }
  return out.takeBytes();
}

/// Writes title / artist / album (and optionally the cover picture) into an
/// MP3's ID3 tag. A null value keeps what is there; an empty one removes
/// that field. Other frames (year, lyrics…) are kept.
void writeMp3Tags(String path, {String? title, String? artist, String? album, Uint8List? cover}) {
  final file = File(path);
  final b = file.readAsBytesSync();
  var major = 3;
  final kept = <Uint8List>[];
  var audioStart = 0;
  final size = _id3Size(b);
  if (size > 0 && size <= b.length) {
    audioStart = size;
    final ver = b[3];
    final flags = b[5];
    if (ver == 3 || ver == 4) {
      major = ver;
      var tag = Uint8List.sublistView(b, 10, 10 + (size - 10 - (ver == 4 && flags & 0x10 != 0 ? 10 : 0)));
      if (ver == 3 && flags & 0x80 != 0) tag = _deUnsync(tag);
      var pos = 0;
      if (flags & 0x40 != 0 && tag.length >= 4) {
        pos = ver == 4
            ? ((tag[0] & 0x7F) << 21 | (tag[1] & 0x7F) << 14 | (tag[2] & 0x7F) << 7 | (tag[3] & 0x7F))
            : ((tag[0] << 24 | tag[1] << 16 | tag[2] << 8 | tag[3]) + 4);
      }
      while (pos + 10 <= tag.length) {
        if (tag[pos] == 0) break; // padding
        final id = ascii.decode(tag.sublist(pos, pos + 4), allowInvalid: true);
        final fsize = ver == 4
            ? ((tag[pos + 4] & 0x7F) << 21 | (tag[pos + 5] & 0x7F) << 14 | (tag[pos + 6] & 0x7F) << 7 | (tag[pos + 7] & 0x7F))
            : (tag[pos + 4] << 24 | tag[pos + 5] << 16 | tag[pos + 6] << 8 | tag[pos + 7]);
        final f2 = tag[pos + 9];
        final start = pos + 10;
        final end = start + fsize;
        if (fsize <= 0 || end > tag.length || !RegExp(r'^[A-Z0-9]{4}$').hasMatch(id)) break;
        pos = end;
        if (id == 'TIT2' && title != null) continue;
        if (id == 'TPE1' && artist != null) continue;
        if (id == 'TALB' && album != null) continue;
        if (id == 'APIC' && cover != null) continue;
        var data = Uint8List.sublistView(tag, start, end);
        if (ver == 4) {
          // Compressed / encrypted frames are dropped; unsync is undone.
          if (f2 & 0x0C != 0) continue;
          if (f2 & 0x01 != 0) {
            if (data.length < 4) continue;
            data = Uint8List.sublistView(data, 4);
          }
          if (f2 & 0x02 != 0 || flags & 0x80 != 0) data = _deUnsync(data);
        } else if (f2 & 0xC0 != 0) {
          continue; // compressed / encrypted (v2.3)
        }
        kept.add(_frame(id, data, major));
      }
    }
    // ID3v2.2 tags are replaced by a fresh v2.3 tag.
  }
  final mine = [
    if (title != null && title.trim().isNotEmpty) _frame('TIT2', _textFrameBody(title.trim()), major),
    if (artist != null && artist.trim().isNotEmpty) _frame('TPE1', _textFrameBody(artist.trim()), major),
    if (album != null && album.trim().isNotEmpty) _frame('TALB', _textFrameBody(album.trim()), major),
    if (cover != null) _frame('APIC', _apicBody(cover), major),
  ];
  final newTag = _tag([...mine, ...kept], major);
  // Drop an old ID3v1 tag at the end: it would show the old names.
  var audioEnd = b.length;
  if (audioEnd - 128 >= audioStart &&
      b[audioEnd - 128] == 0x54 && b[audioEnd - 127] == 0x41 && b[audioEnd - 126] == 0x47) {
    audioEnd -= 128;
  }
  final tmp = File('${file.parent.path}/.${DateTime.now().microsecondsSinceEpoch}.tagtmp');
  final sink = tmp.openSync(mode: FileMode.write);
  try {
    sink.writeFromSync(newTag);
    sink.writeFromSync(Uint8List.sublistView(b, audioStart, audioEnd));
  } finally {
    sink.closeSync();
  }
  tmp.renameSync(path);
}
