import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'editor_timing.dart';

/// One piece of the video track: a video (trimmed) or a photo.
class EClip {
  String path;
  bool image;
  int srcDurMs; // whole video length (photos: unused)
  int startMs; // trim start in the source (photos: 0)
  int endMs; // trim end in the source (photos: how long it shows)
  int width;
  int height;
  bool hasAudio;
  double speed;
  double volume;
  bool mute;
  int rotate; // clockwise: 0 / 90 / 180 / 270
  bool flipH;
  bool flipV;
  String filter;
  double brightness; // -1 .. 1
  double contrast; // -1 .. 1
  double saturation; // -1 .. 1
  double warmth; // -1 .. 1
  int fadeInMs;
  int fadeOutMs;

  EClip({
    required this.path,
    required this.image,
    required this.srcDurMs,
    required this.startMs,
    required this.endMs,
    required this.width,
    required this.height,
    this.hasAudio = true,
    this.speed = 1,
    this.volume = 1,
    this.mute = false,
    this.rotate = 0,
    this.flipH = false,
    this.flipV = false,
    this.filter = 'none',
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.warmth = 0,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
  });

  /// How long the clip lasts in the finished video.
  double get _timeScale => image ? 1 : speed;
  int get outMs => clipDurationMs(startMs, endMs, _timeScale);

  /// Map from edited timeline time to source time, using the exact trim bounds.
  int sourceAt(int localMs) => clipSourceMs(startMs, endMs, _timeScale, localMs);

  int outputAtSource(int sourceMs) => clipLocalMs(startMs, outMs, _timeScale, sourceMs);

  /// Source size after the clip's own rotation.
  double get shownAspect {
    final w = width <= 0 ? 16 : width;
    final h = height <= 0 ? 9 : height;
    return rotate % 180 == 0 ? w / h : h / w;
  }

  bool get hasColor =>
      filter != 'none' || brightness != 0 || contrast != 0 || saturation != 0 || warmth != 0;

  Map<String, dynamic> toJson() => {
        'path': path, 'image': image, 'src': srcDurMs, 's': startMs, 'e': endMs,
        'w': width, 'h': height, 'aud': hasAudio, 'sp': speed, 'vol': volume, 'mute': mute,
        'rot': rotate, 'fh': flipH, 'fv': flipV, 'f': filter, 'br': brightness, 'ct': contrast,
        'sat': saturation, 'wm': warmth, 'fi': fadeInMs, 'fo': fadeOutMs,
      };

  factory EClip.fromJson(Map<String, dynamic> j) => EClip(
        path: j['path'], image: j['image'] ?? false, srcDurMs: j['src'] ?? 0,
        startMs: j['s'] ?? 0, endMs: j['e'] ?? 0, width: j['w'] ?? 0, height: j['h'] ?? 0,
        hasAudio: j['aud'] ?? true, speed: (j['sp'] ?? 1).toDouble(),
        volume: (j['vol'] ?? 1).toDouble(), mute: j['mute'] ?? false, rotate: j['rot'] ?? 0,
        flipH: j['fh'] ?? false, flipV: j['fv'] ?? false, filter: j['f'] ?? 'none',
        brightness: (j['br'] ?? 0).toDouble(), contrast: (j['ct'] ?? 0).toDouble(),
        saturation: (j['sat'] ?? 0).toDouble(), warmth: (j['wm'] ?? 0).toDouble(),
        fadeInMs: j['fi'] ?? 0, fadeOutMs: j['fo'] ?? 0,
      );

  EClip copy() => EClip.fromJson(toJson());
}

/// Text on top of the video.
class EText {
  String text;
  int color;
  int style; // 0 plain (shadow), 1 box, 2 outline
  int boxColor;
  bool bold;
  double size; // font size as a part of the video's short side
  double x; // centre, 0..1 of the width
  double y; // centre, 0..1 of the height
  int startMs;
  int endMs;

  EText({
    required this.text,
    this.color = 0xFFFFFFFF,
    this.style = 0,
    this.boxColor = 0xCC000000,
    this.bold = true,
    this.size = 0.07,
    this.x = 0.5,
    this.y = 0.75,
    required this.startMs,
    required this.endMs,
  });

  Map<String, dynamic> toJson() => {
        't': text, 'c': color, 'st': style, 'bc': boxColor, 'b': bold, 'sz': size,
        'x': x, 'y': y, 's': startMs, 'e': endMs,
      };

  factory EText.fromJson(Map<String, dynamic> j) => EText(
        text: j['t'] ?? '', color: j['c'] ?? 0xFFFFFFFF, style: j['st'] ?? 0,
        boxColor: j['bc'] ?? 0xCC000000, bold: j['b'] ?? true,
        size: (j['sz'] ?? 0.07).toDouble(), x: (j['x'] ?? 0.5).toDouble(),
        y: (j['y'] ?? 0.75).toDouble(), startMs: j['s'] ?? 0, endMs: j['e'] ?? 3000,
      );
}

/// Background music (plays from the start of the video, repeats if short).
class EMusic {
  String path;
  String title;
  int srcDurMs;
  int startMs; // where in the song to begin
  double volume;

  EMusic({
    required this.path,
    required this.title,
    required this.srcDurMs,
    this.startMs = 0,
    this.volume = 0.8,
  });

  int get loopMs => musicLoopMs(startMs, srcDurMs);
  int sourceAt(int timelineMs) => musicSourceMs(startMs, srcDurMs, timelineMs);

  Map<String, dynamic> toJson() =>
      {'p': path, 't': title, 'd': srcDurMs, 's': startMs, 'v': volume};

  factory EMusic.fromJson(Map<String, dynamic> j) => EMusic(
        path: j['p'], title: j['t'] ?? '', srcDurMs: j['d'] ?? 0,
        startMs: j['s'] ?? 0, volume: (j['v'] ?? 0.8).toDouble(),
      );
}

const ratios = <String, double?>{
  'Original': null,
  '9:16': 9 / 16,
  '16:9': 16 / 9,
  '1:1': 1,
  '4:5': 4 / 5,
  '3:4': 3 / 4,
  '4:3': 4 / 3,
  '21:9': 21 / 9,
};

class EProject {
  String id;
  String name;
  int modified;
  String ratio;
  bool fill;
  List<EClip> clips;
  List<EText> texts;
  EMusic? music;

  EProject({
    required this.id,
    required this.name,
    required this.modified,
    this.ratio = 'Original',
    this.fill = false,
    List<EClip>? clips,
    List<EText>? texts,
    this.music,
  })  : clips = clips ?? [],
        texts = texts ?? [];

  int get durationMs => clips.fold(0, (a, c) => a + c.outMs);

  /// Where clip [i] starts in the finished video.
  int clipStart(int i) {
    var t = 0;
    for (var k = 0; k < i && k < clips.length; k++) {
      t += clips[k].outMs;
    }
    return t;
  }

  /// The clip at time [t] (ms) of the finished video.
  int clipAt(int t) {
    var acc = 0;
    for (var i = 0; i < clips.length; i++) {
      acc += clips[i].outMs;
      if (t < acc) return i;
    }
    return clips.length - 1;
  }

  double get aspect {
    final r = ratios[ratio];
    if (r != null) return r;
    if (clips.isEmpty) return 9 / 16;
    return clips.first.shownAspect;
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'm': modified, 'r': ratio, 'fill': fill,
        'clips': [for (final c in clips) c.toJson()],
        'texts': [for (final t in texts) t.toJson()],
        'music': music?.toJson(),
      };

  factory EProject.fromJson(Map<String, dynamic> j) => EProject(
        id: j['id'], name: j['name'] ?? 'Project', modified: j['m'] ?? 0,
        ratio: j['r'] ?? 'Original', fill: j['fill'] ?? false,
        clips: [for (final c in (j['clips'] as List? ?? [])) EClip.fromJson(Map<String, dynamic>.from(c))],
        texts: [for (final t in (j['texts'] as List? ?? [])) EText.fromJson(Map<String, dynamic>.from(t))],
        music: j['music'] == null ? null : EMusic.fromJson(Map<String, dynamic>.from(j['music'])),
      );
}

// ---------------------------------------------------------------- storage

Future<Directory> editorDir() async {
  final d = Directory('${(await getApplicationSupportDirectory()).path}/editor');
  await d.create(recursive: true);
  return d;
}

Future<Directory> _projectsDir() async {
  final d = Directory('${(await editorDir()).path}/projects');
  await d.create(recursive: true);
  return d;
}

Future<List<EProject>> loadProjects() async {
  final out = <EProject>[];
  try {
    await for (final f in (await _projectsDir()).list()) {
      if (f is File && f.path.endsWith('.json')) {
        try {
          out.add(EProject.fromJson(jsonDecode(await f.readAsString())));
        } catch (_) {}
      }
    }
  } catch (_) {}
  out.sort((a, b) => b.modified.compareTo(a.modified));
  return out;
}

Future<void> saveProject(EProject p) async {
  p.modified = DateTime.now().millisecondsSinceEpoch;
  final f = File('${(await _projectsDir()).path}/${p.id}.json');
  await f.writeAsString(jsonEncode(p.toJson()));
}

Future<void> deleteProject(EProject p) async {
  try {
    await File('${(await _projectsDir()).path}/${p.id}.json').delete();
  } catch (_) {}
}

String newProjectId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

String fmtMs(int ms, {bool tenths = false}) {
  if (ms < 0) ms = 0;
  final s = ms ~/ 1000;
  final m = s ~/ 60;
  final ss = (s % 60).toString().padLeft(2, '0');
  final base = m >= 60
      ? '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:$ss'
      : '${m.toString().padLeft(2, '0')}:$ss';
  return tenths ? '$base.${(ms % 1000) ~/ 100}' : base;
}

// ---------------------------------------------------------------- colour

/// A colour change as rows [r, g, b] of [a, b, c, offset]; offsets are 0..1.
typedef Mat = List<double>; // 12 values

const Mat _identity = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];

Mat _mul(Mat a, Mat b) {
  // (a ∘ b)(x) = a(b(x))
  final o = List<double>.filled(12, 0);
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 3; c++) {
      o[r * 4 + c] = a[r * 4] * b[c] + a[r * 4 + 1] * b[4 + c] + a[r * 4 + 2] * b[8 + c];
    }
    o[r * 4 + 3] =
        a[r * 4] * b[3] + a[r * 4 + 1] * b[7] + a[r * 4 + 2] * b[11] + a[r * 4 + 3];
  }
  return o;
}

Mat _saturate(double s) {
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  return [
    lr * (1 - s) + s, lg * (1 - s), lb * (1 - s), 0,
    lr * (1 - s), lg * (1 - s) + s, lb * (1 - s), 0,
    lr * (1 - s), lg * (1 - s), lb * (1 - s) + s, 0,
  ];
}

Mat _contrast(double k) {
  final o = 0.5 * (1 - k);
  return [k, 0, 0, o, 0, k, 0, o, 0, 0, k, o];
}

Mat _bright(double b) => [1, 0, 0, b, 0, 1, 0, b, 0, 0, 1, b];

Mat _scale(double r, double g, double b) => [r, 0, 0, 0, 0, g, 0, 0, 0, 0, b, 0];

const Mat _sepia = [
  0.393, 0.769, 0.189, 0,
  0.349, 0.686, 0.168, 0,
  0.272, 0.534, 0.131, 0,
];

/// Ready-made looks.
final Map<String, Mat> filterPresets = {
  'none': _identity,
  'Vivid': _mul(_contrast(1.12), _saturate(1.45)),
  'Warm': _mul(_scale(1.08, 1.0, 0.86), _saturate(1.1)),
  'Cool': _mul(_scale(0.9, 1.0, 1.1), _saturate(1.05)),
  'B&W': _mul(_contrast(1.15), _saturate(0)),
  'Sepia': _sepia,
  'Vintage': _mul(_bright(0.04), _mul(_contrast(0.85), _mul(_scale(1.06, 1.0, 0.85), _saturate(0.7)))),
  'Fade': _mul(_bright(0.08), _mul(_contrast(0.78), _saturate(0.8))),
  'Drama': _mul(_contrast(1.35), _saturate(0.75)),
  'Pink': _mul(_scale(1.1, 0.95, 1.05), _saturate(1.15)),
  'Night': _mul(_scale(0.85, 0.95, 1.15), _mul(_contrast(1.2), _bright(-0.05))),
  'Gold': _mul(_scale(1.12, 1.03, 0.78), _contrast(1.08)),
};

/// The clip's whole colour change (look + adjustments).
Mat clipMat(EClip c) {
  var m = filterPresets[c.filter] ?? _identity;
  if (c.saturation != 0) m = _mul(_saturate(1 + c.saturation), m);
  if (c.warmth != 0) {
    final w = c.warmth * 0.15;
    m = _mul(_scale(1 + w, 1, 1 - w), m);
  }
  if (c.contrast != 0) m = _mul(_contrast(1 + c.contrast * 0.6), m);
  if (c.brightness != 0) m = _mul(_bright(c.brightness * 0.35), m);
  return m;
}

/// For Flutter's ColorFilter.matrix (offsets are 0..255 there).
List<double> flutterMatrix(Mat m) => [
      m[0], m[1], m[2], 0, m[3] * 255,
      m[4], m[5], m[6], 0, m[7] * 255,
      m[8], m[9], m[10], 0, m[11] * 255,
      0, 0, 0, 1, 0,
    ];

/// For the exporter: 4x4, column-major, applied to (r, g, b, 1).
List<double> exportMatrix(Mat m) => [
      m[0], m[4], m[8], 0,
      m[1], m[5], m[9], 0,
      m[2], m[6], m[10], 0,
      m[3], m[7], m[11], 1,
    ];

// ---------------------------------------------------------------- text

final _rtl = RegExp(r'[֐-ࣿיִ-﷿ﹰ-﻿]');

TextPainter textPainter(EText t, Size canvas) {
  final short = math.min(canvas.width, canvas.height);
  final fs = t.size * short;
  final dir = _rtl.hasMatch(t.text) ? TextDirection.rtl : TextDirection.ltr;
  final base = TextStyle(
    fontSize: fs,
    height: 1.2,
    color: Color(t.color),
    fontWeight: t.bold ? FontWeight.w800 : FontWeight.w500,
    shadows: t.style == 0
        ? [Shadow(color: const Color(0xAA000000), blurRadius: fs * 0.18, offset: Offset(0, fs * 0.05))]
        : null,
  );
  return TextPainter(
    text: TextSpan(text: t.text.isEmpty ? ' ' : t.text, style: base),
    textAlign: TextAlign.center,
    textDirection: dir,
  )..layout(maxWidth: canvas.width * 0.92);
}

/// The text's box on a canvas of [canvas] size (padding included).
Rect textRect(EText t, Size canvas) {
  final tp = textPainter(t, canvas);
  final pad = tp.preferredLineHeight * 0.3;
  final c = Offset(t.x * canvas.width, t.y * canvas.height);
  return Rect.fromCenter(center: c, width: tp.width + pad * 2, height: tp.height + pad * 1.2);
}

/// Draws [t] the same way in the preview and in the exported video.
void paintText(Canvas canvas, Size size, EText t) {
  final tp = textPainter(t, size);
  final r = textRect(t, size);
  final pos = Offset(r.center.dx - tp.width / 2, r.center.dy - tp.height / 2);
  if (t.style == 1) {
    canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(tp.preferredLineHeight * 0.25)),
        Paint()..color = Color(t.boxColor));
  }
  if (t.style == 2) {
    final stroke = TextPainter(
      text: TextSpan(
        text: t.text.isEmpty ? ' ' : t.text,
        style: (tp.text as TextSpan).style!.copyWith(
          color: null,
          shadows: const [],
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = tp.preferredLineHeight * 0.1
            ..strokeJoin = StrokeJoin.round
            ..color = Color(t.boxColor | 0xFF000000),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: tp.textDirection,
    )..layout(maxWidth: size.width * 0.92);
    stroke.paint(canvas, pos);
  }
  tp.paint(canvas, pos);
}

/// Renders [t] alone on a transparent [w]x[h] PNG (for the exporter).
Future<void> renderTextPng(EText t, int w, int h, String out) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  paintText(canvas, Size(w.toDouble(), h.toDouble()), t);
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  await File(out).writeAsBytes(data!.buffer.asUint8List());
}
