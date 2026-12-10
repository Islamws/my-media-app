import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Windows-1256 (Arabic) characters for bytes 0x80..0xFF. Many older Arabic
/// MP3s store their titles in this code page.
const _cp1256 =
    '\u20AC\u067E\u201A\u0192\u201E\u2026\u2020\u2021\u02C6\u2030\u0679\u2039\u0152\u0686\u0698\u0688\u06AF\u2018\u2019\u201C\u201D\u2022\u2013\u2014\u06A9\u2122\u0691\u203A\u0153\u200C\u200D\u06BA\u00A0\u060C\u00A2\u00A3\u00A4\u00A5\u00A6\u00A7\u00A8\u00A9\u06BE\u00AB\u00AC\u00AD\u00AE\u00AF\u00B0\u00B1\u00B2\u00B3\u00B4\u00B5\u00B6\u00B7\u00B8\u00B9\u061B\u00BB\u00BC\u00BD\u00BE\u061F\u06C1\u0621\u0622\u0623\u0624\u0625\u0626\u0627\u0628\u0629\u062A\u062B\u062C\u062D\u062E\u062F\u0630\u0631\u0632\u0633\u0634\u0635\u0636\u00D7\u0637\u0638\u0639\u063A\u0640\u0641\u0642\u0643\u00E0\u0644\u00E2\u0645\u0646\u0647\u0648\u00E7\u00E8\u00E9\u00EA\u00EB\u0649\u064A\u00EE\u00EF\u064B\u064C\u064D\u064E\u00F4\u064F\u0650\u00F7\u0651\u00F9\u0652\u00FB\u00FC\u200E\u200F\u06D2';

/// Title / artist / album read straight from an MP3's ID3 tag, decoding the
/// text correctly (UTF-16 in either byte order, UTF-8, Arabic Windows-1256).
class TagText {
  final String? title, artist, album;
  const TagText(this.title, this.artist, this.album);
}

String _single(List<int> b) {
  if (b.every((c) => c < 0x80)) return String.fromCharCodes(b);
  // Many taggers write UTF-8 while saying "Latin-1".
  try {
    return const Utf8Decoder().convert(b);
  } catch (_) {}
  final arabic = b.where((c) => c >= 0xC1 && c <= 0xFE).length;
  if (arabic * 2 >= b.where((c) => c >= 0x80).length) {
    return String.fromCharCodes([for (final c in b) c < 0x80 ? c : _cp1256.codeUnitAt(c - 0x80)]);
  }
  return latin1.decode(b);
}

String _utf16(List<int> b, {required bool bigEndian}) {
  var start = 0;
  if (b.length >= 2) {
    if (b[0] == 0xFF && b[1] == 0xFE) {
      bigEndian = false;
      start = 2;
    } else if (b[0] == 0xFE && b[1] == 0xFF) {
      bigEndian = true;
      start = 2;
    }
  }
  final units = <int>[];
  for (var i = start; i + 1 < b.length; i += 2) {
    final u = bigEndian ? (b[i] << 8) | b[i + 1] : (b[i + 1] << 8) | b[i];
    if (u == 0) break;
    units.add(u);
  }
  return String.fromCharCodes(units);
}

String? _clean(String s) {
  final t = s.replaceAll('\u0000', '').replaceAll('﻿', '').trim();
  return t.isEmpty ? null : t;
}

/// Decodes a text frame (first byte = encoding).
String? _frameText(Uint8List f) {
  if (f.isEmpty) return null;
  final body = f.sublist(1);
  switch (f[0]) {
    case 1:
      return _clean(_utf16(body, bigEndian: false));
    case 2:
      return _clean(_utf16(body, bigEndian: true));
    case 3:
      final end = body.indexOf(0);
      return _clean(const Utf8Decoder(allowMalformed: true).convert(end < 0 ? body : body.sublist(0, end)));
    default:
      final end = body.indexOf(0);
      return _clean(_single(end < 0 ? body : body.sublist(0, end)));
  }
}

int _syncsafe(List<int> b, int o) =>
    (b[o] & 0x7F) << 21 | (b[o + 1] & 0x7F) << 14 | (b[o + 2] & 0x7F) << 7 | (b[o + 3] & 0x7F);

int _int32(List<int> b, int o) => b[o] << 24 | b[o + 1] << 16 | b[o + 2] << 8 | b[o + 3];

/// Undo ID3 "unsynchronisation" (FF 00 → FF).
Uint8List _unsync(Uint8List b) {
  final out = BytesBuilder();
  for (var i = 0; i < b.length; i++) {
    out.addByte(b[i]);
    if (b[i] == 0xFF && i + 1 < b.length && b[i + 1] == 0) i++;
  }
  return out.toBytes();
}

/// Reads the ID3v2 tag at the start of [file], or the ID3v1 tag at its end.
/// Returns null when there is no tag or the file isn't an MP3.
TagText? readTagText(File file) {
  RandomAccessFile? raf;
  try {
    raf = file.openSync();
    final head = raf.readSync(10);
    if (head.length == 10 && head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
      final t = _v2(raf, head);
      if (t != null && (t.title != null || t.artist != null)) return t;
    }
    final len = raf.lengthSync();
    if (len > 128) {
      raf.setPositionSync(len - 128);
      final v1 = raf.readSync(128);
      if (v1[0] == 0x54 && v1[1] == 0x41 && v1[2] == 0x47) {
        String? field(int a, int n) {
          final b = v1.sublist(a, a + n);
          final end = b.indexOf(0);
          return _clean(_single(end < 0 ? b : b.sublist(0, end)));
        }

        return TagText(field(3, 30), field(33, 30), field(63, 30));
      }
    }
  } catch (_) {
  } finally {
    raf?.closeSync();
  }
  return null;
}

TagText? _v2(RandomAccessFile raf, Uint8List head) {
  final major = head[3];
  final flags = head[5];
  final size = _syncsafe(head, 6);
  if (size <= 0 || size > 64 * 1024 * 1024) return null;
  var tag = raf.readSync(size);
  if (major < 4 && flags & 0x80 != 0) tag = _unsync(tag);
  var pos = 0;
  if (flags & 0x40 != 0 && tag.length >= 4) {
    // Extended header.
    pos = major == 4 ? _syncsafe(tag, 0) : _int32(tag, 0) + 4;
  }
  final ids = major == 2 ? const ['TT2', 'TP1', 'TAL'] : const ['TIT2', 'TPE1', 'TALB'];
  final found = <String, String>{};
  final idLen = major == 2 ? 3 : 4;
  final hdrLen = major == 2 ? 6 : 10;
  while (pos + hdrLen <= tag.length && found.length < 3) {
    if (tag[pos] == 0) break; // padding
    final id = String.fromCharCodes(tag.sublist(pos, pos + idLen));
    final int fsize;
    if (major == 2) {
      fsize = tag[pos + 3] << 16 | tag[pos + 4] << 8 | tag[pos + 5];
    } else if (major == 4) {
      fsize = _syncsafe(tag, pos + 4);
    } else {
      fsize = _int32(tag, pos + 4);
    }
    final start = pos + hdrLen;
    if (fsize <= 0 || start + fsize > tag.length) break;
    if (ids.contains(id)) {
      var data = tag.sublist(start, start + fsize);
      // v2.4 frame flags: unsynchronised / has data-length indicator.
      if (major == 4) {
        final ff = tag[pos + 9];
        if (ff & 0x01 != 0 && data.length > 4) data = data.sublist(4);
        if (ff & 0x02 != 0) data = _unsync(data);
      }
      final text = _frameText(data);
      if (text != null) found[id] = text;
    }
    pos = start + fsize;
  }
  if (found.isEmpty) return null;
  return TagText(found[ids[0]], found[ids[1]], found[ids[2]]);
}

final _cjk = RegExp(r'[　-鿿가-힯豈-﫿℀-⯿�]');

/// True when [text] looks like wrongly decoded bytes (Chinese-looking
/// characters or symbols while the file name has none).
bool looksGarbled(String text, String fileName) =>
    _cjk.hasMatch(text) && !_cjk.hasMatch(fileName);
