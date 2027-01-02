// The song's loudness, moment by moment, for two things on Now playing:
// a seek bar drawn as the song's waveform, and bars that move with the music.
// The phone decodes the file once (tools/audio_wave.kt); the result is kept
// on disk, so the next time the song opens it is there at once. No
// microphone or recording permission: it is read from the file itself.
//
// The ideas come from VLC Redesigned (LGPL, ideas only); written anew here.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

const _channel = MethodChannel('allinone/audio');

/// Four bytes every [stepMs]: the whole loudness, then bass, middle, treble.
class SongWave {
  static const int stepMs = 50;
  final Uint8List data;
  SongWave(this.data);

  int get frames => data.length ~/ 4;
  int get lengthMs => frames * stepMs;

  /// 0..1 at [ms]; [band] 0 is the whole, 1 bass, 2 middle, 3 treble.
  double at(int ms, [int band = 0]) {
    if (frames == 0) return 0;
    final f = (ms ~/ stepMs).clamp(0, frames - 1);
    return data[f * 4 + band] / 255.0;
  }

  /// [count] bars for the seek bar: the loudest moment in each slice, so a
  /// short loud hit still shows.
  List<double> peaks(int count) {
    if (count <= 0 || frames == 0) return List.filled(math.max(count, 0), 0);
    final out = List<double>.filled(count, 0);
    for (var i = 0; i < count; i++) {
      final a = (i * frames) ~/ count;
      final b = math.max(a + 1, ((i + 1) * frames) ~/ count);
      var top = 0;
      for (var f = a; f < b && f < frames; f++) {
        final v = data[f * 4];
        if (v > top) top = v;
      }
      out[i] = top / 255.0;
    }
    // Quiet songs still fill the bar: scale so the loudest bar is full.
    final most = out.fold<double>(0, math.max);
    if (most > 0.05) {
      for (var i = 0; i < count; i++) {
        out[i] = (out[i] / most).clamp(0.0, 1.0);
      }
    }
    return out;
  }
}

final Map<String, SongWave?> _memory = {};
final Map<String, Future<SongWave?>> _working = {};

/// The waveform of the song at [path]; null for a stream or a file the phone
/// can not decode. Kept in memory for a few songs and on disk for the rest.
Future<SongWave?> waveOf(String path) {
  if (!path.startsWith('/')) return Future.value(null);
  if (_memory.containsKey(path)) return Future.value(_memory[path]);
  return _working[path] ??= _load(path).whenComplete(() => _working.remove(path));
}

/// What is already known, without waiting.
SongWave? waveNow(String path) => _memory[path];

Future<SongWave?> _load(String path) async {
  SongWave? wave;
  try {
    final file = File(path);
    final stat = await file.stat();
    final key = waveKey(path, stat.size, stat.modified.millisecondsSinceEpoch);
    final dir = Directory('${(await getApplicationCacheDirectory()).path}/waves');
    final cached = File('${dir.path}/$key.wave');
    if (await cached.exists()) {
      wave = SongWave(await cached.readAsBytes());
    } else {
      final bytes = await _channel.invokeMethod<Uint8List>('waveform', {'path': path});
      if (bytes != null && bytes.length >= 4) {
        wave = SongWave(bytes);
        await dir.create(recursive: true);
        await cached.writeAsBytes(bytes);
      }
    }
  } catch (_) {
    wave = null;
  }
  if (_memory.length > 12) _memory.remove(_memory.keys.first);
  _memory[path] = wave;
  return wave;
}

/// A file name for the song's saved waveform: a changed file gets a new one.
String waveKey(String path, int size, int modifiedMs) {
  var h = 0xcbf29ce484222325;
  for (final c in '$path|$size|$modifiedMs'.codeUnits) {
    h ^= c;
    h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return h.toUnsigned(64).toRadixString(16);
}

/// The seek bar as the song's waveform: played bars in [color], the rest
/// faded. Tap or drag to move.
class WaveSeek extends StatefulWidget {
  final SongWave wave;
  final double progress; // 0..1
  final Color color;
  final ValueChanged<double> onSeek; // 0..1
  const WaveSeek({super.key, required this.wave, required this.progress, required this.color, required this.onSeek});

  @override
  State<WaveSeek> createState() => _WaveSeekState();
}

class _WaveSeekState extends State<WaveSeek> {
  double? _drag;
  List<double> _peaks = const [];
  int _count = 0;
  SongWave? _for;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        final count = (w / 4).floor().clamp(16, 160);
        if (count != _count || !identical(_for, widget.wave)) {
          _count = count;
          _for = widget.wave;
          _peaks = widget.wave.peaks(count);
        }
        double at(Offset o) => (o.dx / w).clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => setState(() => _drag = at(d.localPosition)),
          onTapUp: (_) => _done(),
          onHorizontalDragStart: (d) => setState(() => _drag = at(d.localPosition)),
          onHorizontalDragUpdate: (d) => setState(() => _drag = at(d.localPosition)),
          onHorizontalDragEnd: (_) => _done(),
          child: SizedBox(
            height: 48,
            child: CustomPaint(
              size: Size(w, 48),
              painter: WavePainter(peaks: _peaks, progress: _drag ?? widget.progress, color: widget.color),
            ),
          ),
        );
      }),
    );
  }

  void _done() {
    final to = _drag;
    setState(() => _drag = null);
    if (to != null) widget.onSeek(to);
  }
}

class WavePainter extends CustomPainter {
  final List<double> peaks;
  final double progress;
  final Color color;
  WavePainter({required this.peaks, required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty) return;
    final slot = size.width / peaks.length;
    final bar = math.max(1.5, slot * 0.6);
    final mid = size.height / 2;
    final played = Paint()..color = color;
    final rest = Paint()..color = color.withValues(alpha: 0.28);
    for (var i = 0; i < peaks.length; i++) {
      final h = math.max(2.0, peaks[i] * size.height);
      final x = i * slot + (slot - bar) / 2;
      final on = (i + 0.5) / peaks.length <= progress;
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, mid - h / 2, bar, h), Radius.circular(bar / 2)),
          on ? played : rest);
    }
  }

  @override
  bool shouldRepaint(WavePainter old) =>
      old.progress != progress || !identical(old.peaks, peaks) || old.color != color;
}

/// Bars that move with the music, from bass on the left to treble on the
/// right, read from the song's saved loudness at the playing moment.
class MusicVisualiser extends StatefulWidget {
  final SongWave wave;
  final Duration Function() position;
  final bool Function() playing;
  final Color color;
  final double height;
  const MusicVisualiser(
      {super.key, required this.wave, required this.position, required this.playing, required this.color, this.height = 40});

  @override
  State<MusicVisualiser> createState() => _MusicVisualiserState();
}

class _MusicVisualiserState extends State<MusicVisualiser> with SingleTickerProviderStateMixin {
  static const int bars = 28;
  late final Ticker _ticker;
  final List<double> _level = List.filled(bars, 0);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _step())..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _step() {
    final target = visualiserBars(widget.wave, widget.position().inMilliseconds, bars, playing: widget.playing());
    var moved = false;
    for (var i = 0; i < bars; i++) {
      // Up at once, down slowly, as a meter does.
      final next = target[i] > _level[i] ? target[i] : _level[i] + (target[i] - _level[i]) * 0.18;
      if ((next - _level[i]).abs() > 0.002) moved = true;
      _level[i] = next;
    }
    if (moved && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: widget.height,
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: CustomPaint(painter: _BarsPainter(List.of(_level), widget.color)),
        ),
      );
}

/// The [count] bar heights (0..1) at [ms]: each bar leans on bass, middle or
/// treble by where it stands, and on a nearby moment, so the bars differ.
List<double> visualiserBars(SongWave wave, int ms, int count, {bool playing = true}) {
  final out = List<double>.filled(count, 0);
  if (!playing || wave.frames == 0) return out;
  for (var i = 0; i < count; i++) {
    final t = count == 1 ? 0.0 : i / (count - 1); // 0 bass .. 1 treble
    final low = wave.at(ms, 1), mid = wave.at(ms, 2), high = wave.at(ms, 3);
    final mix = t < 0.5 ? low + (mid - low) * (t * 2) : mid + (high - mid) * ((t - 0.5) * 2);
    // A neighbour moment a few steps away gives each bar its own motion.
    final near = wave.at(ms + ((i * 7) % 5 - 2) * SongWave.stepMs, i % 3 + 1);
    final v = mix * 0.75 + near * 0.25;
    // Quiet parts stay low: the bottom third of the scale is near silence.
    out[i] = ((v - 0.3) / 0.7).clamp(0.0, 1.0);
  }
  return out;
}

class _BarsPainter extends CustomPainter {
  final List<double> level;
  final Color color;
  _BarsPainter(this.level, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (level.isEmpty) return;
    final slot = size.width / level.length;
    final bar = slot * 0.62;
    final paint = Paint()..color = color.withValues(alpha: 0.85);
    for (var i = 0; i < level.length; i++) {
      final h = math.max(2.0, level[i] * size.height);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(i * slot + (slot - bar) / 2, size.height - h, bar, h),
              Radius.circular(bar / 2)),
          paint);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}
