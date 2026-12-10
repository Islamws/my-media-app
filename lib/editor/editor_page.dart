import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:share_plus/share_plus.dart';
import '../library.dart' show player, musicLibrary, Track;
import '../video_player_page.dart';
import 'editor_home.dart';
import 'editor_model.dart';
import 'editor_native.dart';

const _accent = Color(0xFF00E5CC);

enum _Sel { none, clip, text, music }

class EditorPage extends StatefulWidget {
  final EProject project;
  const EditorPage({super.key, required this.project});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> with SingleTickerProviderStateMixin {
  late EProject _p = widget.project;
  final _undo = <String>[];
  final _redo = <String>[];

  final mk.Player _vp = mk.Player();
  late final VideoController _vc = VideoController(_vp);
  final mk.Player _mp = mk.Player();
  String? _loadedVideo;
  String? _loadedMusic;

  final ValueNotifier<int> _time = ValueNotifier(0);
  bool _playing = false;
  late final Ticker _ticker = createTicker(_tick);
  Duration _lastTick = Duration.zero;
  int _clipShown = -1;

  _Sel _sel = _Sel.none;
  int _selIndex = -1;
  double _pps = 60; // timeline pixels per second
  double _zoomStart = 60;
  int? _dragText; // text being moved on the preview
  double _textSizeStart = 0.07;

  Timer? _saveTimer;
  bool _seeking = false;
  int? _pendingSeek;

  int get _t => _time.value;
  set _t(int v) => _time.value = v.clamp(0, math.max(0, _p.durationMs - 1));

  @override
  void initState() {
    super.initState();
    player.pause();
    _mp.setPlaylistMode(mk.PlaylistMode.single);
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(0));
  }

  @override
  void dispose() {
    _ticker.dispose();
    _saveTimer?.cancel();
    saveProject(_p);
    _vp.dispose();
    _mp.dispose();
    _time.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ editing

  void _checkpoint() {
    _undo.add(jsonEncode(_p.toJson()));
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  void _changed() {
    if (_sel == _Sel.clip && _selIndex >= _p.clips.length) _sel = _Sel.none;
    if (_sel == _Sel.text && _selIndex >= _p.texts.length) _sel = _Sel.none;
    if (_sel == _Sel.music && _p.music == null) _sel = _Sel.none;
    _t = _t;
    setState(() {});
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), () => saveProject(_p));
  }

  /// Changes the project as one step that Undo can take back.
  void _edit(VoidCallback change) {
    _checkpoint();
    change();
    _changed();
    _show(_t);
  }

  void _restore(List<String> from, List<String> to) {
    if (from.isEmpty) return;
    to.add(jsonEncode(_p.toJson()));
    final keep = _p;
    _p = EProject.fromJson(jsonDecode(from.removeLast()))
      ..id = keep.id
      ..name = keep.name;
    _loadedVideo = null;
    _changed();
    _show(_t);
  }

  void _toast(String s) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------ preview

  /// Puts the preview at [t] ms of the finished video.
  Future<void> _show(int t, {bool play = false}) async {
    if (_p.clips.isEmpty) return;
    final i = _p.clipAt(t);
    final c = _p.clips[i];
    if (_clipShown != i) setState(() => _clipShown = i);
    if (c.image) {
      await _vp.pause();
      return;
    }
    final local = t - _p.clipStart(i);
    final src = Duration(milliseconds: c.startMs + (local * c.speed).round());
    try {
      if (_loadedVideo != c.path) {
        _loadedVideo = c.path;
        await _vp.open(mk.Media(c.path, start: src), play: play);
      } else {
        await _vp.seek(src);
      }
      await _vp.setRate(c.speed);
      await _vp.setVolume(c.mute ? 0 : math.min(c.volume, 1.3) * 100);
      if (play) {
        await _vp.play();
      } else {
        await _vp.pause();
      }
    } catch (_) {}
  }

  /// Seeks while scrubbing, without piling up seeks.
  Future<void> _scrubTo(int t) async {
    if (_seeking) {
      _pendingSeek = t;
      return;
    }
    _seeking = true;
    await _show(t);
    _seeking = false;
    final next = _pendingSeek;
    _pendingSeek = null;
    if (next != null && next != t) _scrubTo(next);
  }

  void _togglePlay() => _playing ? _pause() : _play();

  Future<void> _play() async {
    if (_p.clips.isEmpty) return;
    if (_t >= _p.durationMs - 50) _t = 0;
    setState(() => _playing = true);
    await _show(_t, play: true);
    _syncMusic(true);
    _lastTick = Duration.zero;
    if (!_ticker.isActive) _ticker.start();
  }

  Future<void> _pause() async {
    _ticker.stop();
    setState(() => _playing = false);
    await _vp.pause();
    await _mp.pause();
  }

  Future<void> _syncMusic(bool play) async {
    final m = _p.music;
    if (m == null) {
      await _mp.pause();
      return;
    }
    final len = math.max(1000, m.srcDurMs - m.startMs);
    final pos = Duration(milliseconds: m.startMs + _t % len);
    if (_loadedMusic != m.path) {
      _loadedMusic = m.path;
      await _mp.open(mk.Media(m.path, start: pos), play: play);
    } else {
      await _mp.seek(pos);
      if (play) await _mp.play();
    }
    await _mp.setVolume(math.min(m.volume, 1.3) * 100);
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMilliseconds;
    _lastTick = elapsed;
    if (!_playing || dt <= 0) return;
    final next = _t + dt;
    if (next >= _p.durationMs) {
      _time.value = math.max(0, _p.durationMs - 1);
      _pause();
      return;
    }
    final before = _p.clipAt(_t);
    _time.value = next;
    if (_p.clipAt(next) != before) _show(next, play: true);
    if (mounted) setState(() {}); // fades and texts follow the time
  }

  // ------------------------------------------------------------ clips

  int get _curClip => _sel == _Sel.clip ? _selIndex : _p.clipAt(_t);

  void _selectClip(int i) => setState(() {
        _sel = _Sel.clip;
        _selIndex = i;
      });

  void _deselect() => setState(() => _sel = _Sel.none);

  Future<void> _addClips() async {
    await _pause();
    if (!mounted) return;
    final picked = await pickEditorMedia(context);
    if (picked == null || picked.isEmpty || !mounted) return;
    showDialog(context: context, barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
    final clips = await clipsFor(picked);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (clips.isEmpty) return;
    final at = _p.clips.isEmpty ? 0 : _p.clipAt(_t) + 1;
    _edit(() => _p.clips.insertAll(at, clips));
    _t = _p.clipStart(at);
    _selectClip(at);
    _show(_t);
  }

  void _split() {
    final i = _p.clipAt(_t);
    final c = _p.clips[i];
    final local = _t - _p.clipStart(i);
    if (local < 150 || c.outMs - local < 150) {
      _toast('Move the white line inside the clip to split it');
      return;
    }
    _edit(() {
      final b = c.copy();
      if (c.image) {
        c.endMs = local;
        b.startMs = 0;
        b.endMs = (b.outMs - local);
      } else {
        final cut = c.startMs + (local * c.speed).round();
        c.endMs = cut;
        b.startMs = cut;
      }
      c.fadeOutMs = 0;
      b.fadeInMs = 0;
      _p.clips.insert(i + 1, b);
      _sel = _Sel.clip;
      _selIndex = i + 1;
    });
  }

  void _deleteClip(int i) {
    if (_p.clips.length == 1) {
      _toast('A project needs at least one clip');
      return;
    }
    _edit(() {
      _p.clips.removeAt(i);
      _sel = _Sel.none;
    });
  }

  void _moveClip(int i, int by) {
    final j = i + by;
    if (j < 0 || j >= _p.clips.length) return;
    _edit(() {
      final c = _p.clips.removeAt(i);
      _p.clips.insert(j, c);
      _selIndex = j;
    });
    _t = _p.clipStart(j);
    _show(_t);
  }

  // ------------------------------------------------------------ texts

  Future<void> _addText() async {
    await _pause();
    final start = _t;
    final t = EText(text: '', startMs: start, endMs: math.min(_p.durationMs, start + 3000));
    if (t.endMs - t.startMs < 500) t.startMs = math.max(0, t.endMs - 3000);
    // Show it on the video while typing; drop it if left empty.
    _checkpoint();
    setState(() {
      _p.texts.add(t);
      _sel = _Sel.text;
      _selIndex = _p.texts.length - 1;
    });
    final ok = await _editText(t, isNew: true);
    if (ok != true || t.text.trim().isEmpty) {
      _p.texts.remove(t);
      if (_undo.isNotEmpty) _undo.removeLast();
      _sel = _Sel.none;
    }
    _changed();
  }

  Future<bool?> _editText(EText t, {bool isNew = false}) {
    if (!isNew) _checkpoint();
    final ctrl = TextEditingController(text: t.text);
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      barrierColor: Colors.transparent,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(builder: (context, set) {
        void up(VoidCallback f) {
          f();
          set(() {});
          if (isNew) {
            setState(() {});
          } else {
            _changed();
          }
        }

        const colors = [
          0xFFFFFFFF, 0xFF000000, 0xFFFFEB3B, 0xFFFF5252, 0xFFFF4081, 0xFFE040FB,
          0xFF7C4DFF, 0xFF448AFF, 0xFF18FFFF, 0xFF69F0AE, 0xFFFFAB40, 0xFF8D6E63,
        ];
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: ctrl,
              autofocus: isNew,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(hintText: 'Type your text', border: OutlineInputBorder()),
              onChanged: (v) => up(() => t.text = v),
            ),
            const SizedBox(height: 12),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Plain')),
                ButtonSegment(value: 1, label: Text('Box')),
                ButtonSegment(value: 2, label: Text('Outline')),
              ],
              selected: {t.style},
              onSelectionChanged: (s) => up(() => t.style = s.first),
            ),
            const SizedBox(height: 10),
            const Text('Text colour'),
            const SizedBox(height: 6),
            _Swatches(colors: colors, value: t.color, onPick: (c) => up(() => t.color = c)),
            if (t.style != 0) ...[
              const SizedBox(height: 10),
              Text(t.style == 1 ? 'Box colour' : 'Outline colour'),
              const SizedBox(height: 6),
              _Swatches(
                colors: [for (final c in colors) (c & 0x00FFFFFF) | 0xCC000000],
                value: t.boxColor,
                onPick: (c) => up(() => t.boxColor = c),
              ),
            ],
            Row(children: [
              const Text('Size'),
              Expanded(
                child: Slider(value: t.size.clamp(0.03, 0.2), min: 0.03, max: 0.2,
                    onChanged: (v) => up(() => t.size = v)),
              ),
              const Text('Bold'),
              Switch(value: t.bold, onChanged: (v) => up(() => t.bold = v)),
            ]),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Done')),
            ),
          ]),
        );
      }),
    );
  }

  // ------------------------------------------------------------ music

  Future<void> _pickMusic() async {
    await _pause();
    if (!mounted) return;
    final t = await Navigator.of(context).push<Track>(MaterialPageRoute(builder: (_) => const _SongPicker()));
    if (t == null || !mounted) return;
    var dur = t.durationMs;
    if (dur <= 0) dur = (await mediaInfo(t.path)).durationMs;
    _edit(() {
      _p.music = EMusic(path: t.path, title: t.title, srcDurMs: dur);
      _sel = _Sel.music;
    });
    _loadedMusic = null;
  }

  // ------------------------------------------------------------ export

  Future<void> _export() async {
    await _pause();
    if (!mounted) return;
    final res = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Export video', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          ListTile(leading: const Icon(Icons.hd), title: const Text('1080p'),
              subtitle: const Text('Best quality (recommended)'), onTap: () => Navigator.pop(context, 1080)),
          ListTile(leading: const Icon(Icons.sd), title: const Text('720p'),
              subtitle: const Text('Smaller file, faster'), onTap: () => Navigator.pop(context, 720)),
        ]),
      ),
    );
    if (res == null || !mounted) return;
    await saveProject(_p);
    final a = _p.aspect;
    var w = a >= 1 ? res * a : res.toDouble();
    var h = a >= 1 ? res.toDouble() : res / a;
    final cap = res == 1080 ? 1920.0 : 1280.0;
    final big = math.max(w, h);
    if (big > cap) {
      w = w * cap / big;
      h = h * cap / big;
    }
    final W = (w / 2).round() * 2;
    final H = (h / 2).round() * 2;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final safe = _p.name.replaceAll(RegExp(r'[^\w؀-ۿ -]'), '').trim();
    final out = '/storage/emulated/0/Movies/All in One/'
        '${safe.isEmpty ? 'Video' : safe}_${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}.mp4';

    final dir = Directory('${(await editorDir()).path}/export');
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final overlays = <Map<String, dynamic>>[];
    for (var i = 0; i < _p.texts.length; i++) {
      final t = _p.texts[i];
      if (t.text.trim().isEmpty) continue;
      final png = '${dir.path}/text_$i.png';
      await renderTextPng(t, W, H, png);
      overlays.add({'png': png, 'startMs': t.startMs, 'endMs': t.endMs});
    }
    final spec = {
      'out': out,
      'width': W,
      'height': H,
      'fill': _p.fill,
      'bitrate': res == 1080 ? 12000000 : 6000000,
      'clips': [
        for (final c in _p.clips)
          {
            'path': c.path, 'image': c.image, 'durationMs': c.outMs, 'startMs': c.startMs,
            'endMs': c.endMs, 'speed': c.speed, 'volume': c.volume, 'mute': c.mute,
            'rotate': c.rotate, 'flipH': c.flipH, 'flipV': c.flipV,
            'matrix': c.hasColor ? exportMatrix(clipMat(c)) : null,
            'fadeInMs': c.fadeInMs, 'fadeOutMs': c.fadeOutMs, 'outMs': c.outMs,
          },
      ],
      'overlays': overlays,
      if (_p.music != null)
        'music': {'path': _p.music!.path, 'startMs': _p.music!.startMs, 'volume': _p.music!.volume},
    };
    if (!mounted) return;
    final err = await showDialog<String?>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ExportDialog(spec: jsonEncode(spec)),
    );
    if (!mounted) return;
    if (err == 'cancelled') return;
    if (err != null) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Couldn't export"),
          content: Text(err),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
      return;
    }
    await mediaScan(out);
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: _accent, size: 48),
        title: const Text('Video saved'),
        content: Text('Movies/All in One/${out.split('/').last}'),
        actions: [
          TextButton(
            onPressed: () => SharePlus.instance.share(ShareParams(files: [XFile(out)])),
            child: const Text('Share'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.of(this.context).push(MaterialPageRoute(
                  builder: (_) => VideoPlayerPage(paths: [out], index: 0)));
            },
            child: const Text('Play'),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: Theme.of(context).colorScheme.copyWith(primary: _accent, onPrimary: Colors.black),
        sliderTheme: const SliderThemeData(showValueIndicator: ShowValueIndicator.onDrag),
      ),
      child: Builder(builder: (context) {
        return PopScope(
          canPop: _sel == _Sel.none,
          onPopInvokedWithResult: (did, _) {
            if (!did) _deselect();
          },
          child: Scaffold(
            backgroundColor: const Color(0xFF0E0E10),
            appBar: AppBar(
              backgroundColor: const Color(0xFF0E0E10),
              leading: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.maybePop(context)),
              title: Text(_p.name, style: const TextStyle(fontSize: 16)),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: _accent, foregroundColor: Colors.black,
                        visualDensity: VisualDensity.compact),
                    onPressed: _p.clips.isEmpty ? null : _export,
                    child: const Text('Export', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: Column(children: [
                Expanded(child: _preview()),
                _transport(),
                SizedBox(height: 168, child: _timeline()),
                _toolbar(),
              ]),
            ),
          ),
        );
      }),
    );
  }

  Widget _preview() {
    return LayoutBuilder(builder: (context, box) {
      final a = _p.aspect;
      var w = box.maxWidth - 16;
      var h = w / a;
      if (h > box.maxHeight - 8) {
        h = box.maxHeight - 8;
        w = h * a;
      }
      final size = Size(w, h);
      return Center(
        child: GestureDetector(
          onTapUp: (d) {
            final hit = _textAt(d.localPosition, size);
            if (hit != null) {
              setState(() {
                _sel = _Sel.text;
                _selIndex = hit;
              });
            } else {
              _togglePlay();
            }
          },
          onDoubleTapDown: (d) {
            final hit = _textAt(d.localPosition, size);
            if (hit != null) _editText(_p.texts[hit]);
          },
          onDoubleTap: () {},
          onScaleStart: (d) {
            final hit = _textAt(d.localFocalPoint, size);
            _dragText = hit;
            if (hit != null) {
              _checkpoint();
              _textSizeStart = _p.texts[hit].size;
              setState(() {
                _sel = _Sel.text;
                _selIndex = hit;
              });
            }
          },
          onScaleUpdate: (d) {
            final i = _dragText;
            if (i == null) return;
            final t = _p.texts[i];
            t.x = (t.x + d.focalPointDelta.dx / w).clamp(0.0, 1.0);
            t.y = (t.y + d.focalPointDelta.dy / h).clamp(0.0, 1.0);
            if (d.pointerCount > 1) t.size = (_textSizeStart * d.scale).clamp(0.03, 0.25);
            setState(() {});
          },
          onScaleEnd: (_) {
            if (_dragText != null) _changed();
            _dragText = null;
          },
          child: SizedBox(
            width: w,
            height: h,
            child: ClipRect(
              child: ColoredBox(
                color: Colors.black,
                child: Stack(fit: StackFit.expand, children: [
                  if (_p.clips.isNotEmpty) _clipView(_p.clipAt(_t)),
                  CustomPaint(
                    painter: _TextsPainter(
                      [for (final t in _p.texts) if (_t >= t.startMs && _t < t.endMs) t],
                      _sel == _Sel.text && _selIndex < _p.texts.length ? _p.texts[_selIndex] : null,
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }

  int? _textAt(Offset pos, Size size) {
    for (var i = _p.texts.length - 1; i >= 0; i--) {
      final t = _p.texts[i];
      if (_t < t.startMs || _t >= t.endMs) continue;
      if (textRect(t, size).inflate(12).contains(pos)) return i;
    }
    return null;
  }

  Widget _clipView(int i) {
    final c = _p.clips[i];
    final w = c.width > 0 ? c.width.toDouble() : 1920.0;
    final h = c.height > 0 ? c.height.toDouble() : 1080.0;
    Widget v = c.image
        ? Image.file(File(c.path), fit: BoxFit.fill, cacheWidth: 1280, gaplessPlayback: true)
        : Video(controller: _vc, controls: NoVideoControls, fit: BoxFit.fill);
    v = SizedBox(width: w, height: h, child: v);
    if (c.flipH || c.flipV) {
      v = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(c.flipH ? -1 : 1, c.flipV ? -1 : 1, 1),
        child: v,
      );
    }
    if (c.rotate != 0) v = RotatedBox(quarterTurns: c.rotate ~/ 90, child: v);
    v = FittedBox(fit: _p.fill ? BoxFit.cover : BoxFit.contain, child: v);
    if (c.hasColor) v = ColorFiltered(colorFilter: ColorFilter.matrix(flutterMatrix(clipMat(c))), child: v);
    final local = _t - _p.clipStart(i);
    var k = 1.0;
    if (c.fadeInMs > 0) k = math.min(k, local / c.fadeInMs);
    if (c.fadeOutMs > 0) k = math.min(k, (c.outMs - local) / c.fadeOutMs);
    k = k.clamp(0.0, 1.0);
    if (k < 1) v = Opacity(opacity: k, child: v);
    return v;
  }

  Widget _transport() {
    return SizedBox(
      height: 48,
      child: Row(children: [
        const SizedBox(width: 12),
        ValueListenableBuilder<int>(
          valueListenable: _time,
          builder: (_, t, __) => Text('${fmtMs(t, tenths: true)} / ${fmtMs(_p.durationMs)}',
              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()], fontSize: 13)),
        ),
        const Spacer(),
        IconButton(
          iconSize: 34,
          icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          onPressed: _togglePlay,
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Undo',
          icon: const Icon(Icons.undo),
          onPressed: _undo.isEmpty ? null : () => _restore(_undo, _redo),
        ),
        IconButton(
          tooltip: 'Redo',
          icon: const Icon(Icons.redo),
          onPressed: _redo.isEmpty ? null : () => _restore(_redo, _undo),
        ),
        const SizedBox(width: 4),
      ]),
    );
  }

  // ------------------------------------------------------------ timeline

  static const _rulerH = 20.0;
  static const _videoH = 56.0;
  static const _barH = 26.0;

  Widget _timeline() {
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _deselect,
        onScaleStart: (_) {
          _zoomStart = _pps;
          if (_playing) _pause();
        },
        onScaleUpdate: (d) {
          if (d.pointerCount > 1) {
            setState(() => _pps = (_zoomStart * d.horizontalScale).clamp(8.0, 400.0));
          } else {
            _t = _t - (d.focalPointDelta.dx * 1000 / _pps).round();
            _scrubTo(_t);
            setState(() {});
          }
        },
        child: ValueListenableBuilder<int>(
          valueListenable: _time,
          builder: (context, t, _) => ClipRect(child: _timelineAt(t, width)),
        ),
      );
    });
  }

  double _x(int ms, int t, double width) => width / 2 + (ms - t) * _pps / 1000;

  Widget _timelineAt(int t, double width) {
    final total = _p.durationMs;
    final children = <Widget>[];

    // Ruler
    final stepS = _pps >= 120 ? 1 : _pps >= 40 ? 2 : _pps >= 18 ? 5 : 10;
    final firstS = math.max(0, ((t - width / 2 * 1000 / _pps) / 1000).floor());
    final lastS = ((t + width / 2 * 1000 / _pps) / 1000).ceil();
    for (var s = firstS - firstS % stepS; s <= math.min(lastS, total ~/ 1000 + 1); s += stepS) {
      children.add(Positioned(
        left: _x(s * 1000, t, width) - 20,
        top: 2,
        width: 40,
        child: Text(fmtMs(s * 1000), textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10, color: Colors.white54)),
      ));
    }

    // Video track
    var start = 0;
    for (var i = 0; i < _p.clips.length; i++) {
      final c = _p.clips[i];
      final left = _x(start, t, width);
      final w = c.outMs * _pps / 1000;
      start += c.outMs;
      if (left > width || left + w < 0) continue;
      final sel = _sel == _Sel.clip && _selIndex == i;
      children.add(Positioned(
        left: left,
        top: _rulerH,
        width: w,
        height: _videoH,
        child: GestureDetector(
          onTap: () => sel ? _deselect() : _selectClip(i),
          child: _ClipStrip(clip: c, width: w, visibleFrom: math.max(0, -left), visibleTo: math.min(w, width - left)),
        ),
      ));
      if (c.fadeInMs > 0 || c.fadeOutMs > 0 || c.speed != 1 || c.mute) {
        children.add(Positioned(
          left: math.max(left + 4, 4),
          top: _rulerH + 3,
          child: IgnorePointer(
            child: Row(children: [
              if (c.speed != 1) _badge('${c.speed}x'),
              if (c.mute) _badge('🔇'),
              if (c.fadeInMs > 0 || c.fadeOutMs > 0) _badge('fade'),
            ]),
          ),
        ));
      }
      if (sel) children.addAll(_handles(left, w, _rulerH, _videoH, (dx, leftSide) => _trimClip(i, dx, leftSide)));
    }
    // Add button after the last clip
    children.add(Positioned(
      left: _x(total, t, width) + 10,
      top: _rulerH + 10,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _addClips,
          child: const SizedBox(width: 36, height: 36, child: Icon(Icons.add, color: Colors.black)),
        ),
      ),
    ));

    // Text track
    const textTop = _rulerH + _videoH + 8;
    for (var i = 0; i < _p.texts.length; i++) {
      final tx = _p.texts[i];
      final left = _x(tx.startMs, t, width);
      final w = math.max(8.0, (tx.endMs - tx.startMs) * _pps / 1000);
      final sel = _sel == _Sel.text && _selIndex == i;
      children.add(Positioned(
        left: left,
        top: textTop,
        width: w,
        height: _barH,
        child: GestureDetector(
          onTap: () => setState(() {
            _sel = _Sel.text;
            _selIndex = i;
          }),
          onHorizontalDragStart: sel ? (_) => _checkpoint() : null,
          onHorizontalDragUpdate: sel ? (d) => _moveText(i, d.delta.dx) : null,
          onHorizontalDragEnd: sel ? (_) => _changed() : null,
          child: _bar(const Color(0xFFFFA726), Icons.title, tx.text, sel),
        ),
      ));
      if (sel) children.addAll(_handles(left, w, textTop, _barH, (dx, l) => _trimText(i, dx, l)));
    }

    // Music track
    const musicTop = textTop + _barH + 6;
    final m = _p.music;
    if (m != null) {
      final sel = _sel == _Sel.music;
      children.add(Positioned(
        left: _x(0, t, width),
        top: musicTop,
        width: math.max(8.0, total * _pps / 1000),
        height: _barH,
        child: GestureDetector(
          onTap: () => setState(() => _sel = _Sel.music),
          child: _bar(const Color(0xFF26A69A), Icons.music_note, m.title, sel),
        ),
      ));
    } else {
      children.add(Positioned(
        left: math.max(8.0, _x(0, t, width)),
        top: musicTop,
        height: _barH,
        child: GestureDetector(
          onTap: _pickMusic,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Colors.white10, borderRadius: BorderRadius.circular(6)),
            child: const Row(children: [
              Icon(Icons.music_note, size: 15, color: Colors.white70),
              SizedBox(width: 4),
              Text('Add music', style: TextStyle(fontSize: 12, color: Colors.white70)),
            ]),
          ),
        ),
      ));
    }

    // Playhead
    children.add(Positioned(
      left: width / 2 - 1,
      top: 0,
      bottom: 0,
      child: IgnorePointer(
        child: Container(width: 2, decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(1),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 3)])),
      ),
    ));
    return Stack(clipBehavior: Clip.none, children: children);
  }

  Widget _badge(String s) => Container(
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
        child: Text(s, style: const TextStyle(fontSize: 10, color: Colors.white)),
      );

  Widget _bar(Color color, IconData icon, String label, bool sel) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: sel ? 0.95 : 0.7),
          borderRadius: BorderRadius.circular(6),
          border: sel ? Border.all(color: Colors.white, width: 2) : null,
        ),
        child: Row(children: [
          Icon(icon, size: 14, color: Colors.black87),
          const SizedBox(width: 4),
          Expanded(
            child: Text(label, maxLines: 1, overflow: TextOverflow.clip,
                style: const TextStyle(fontSize: 12, color: Colors.black87, fontWeight: FontWeight.w600)),
          ),
        ]),
      );

  List<Widget> _handles(double left, double w, double top, double h, void Function(double dx, bool left) drag) {
    Widget handle(bool l) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _checkpoint(),
          onHorizontalDragUpdate: (d) => drag(d.delta.dx, l),
          onHorizontalDragEnd: (_) {
            _changed();
            _show(_t);
          },
          child: Container(
            width: 18,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.horizontal(
                left: Radius.circular(l ? 6 : 0), right: Radius.circular(l ? 0 : 6)),
            ),
            child: Icon(l ? Icons.chevron_left : Icons.chevron_right, size: 18, color: Colors.black),
          ),
        );
    return [
      Positioned(
        left: left,
        top: top,
        width: w,
        height: h,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 2),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
      ),
      Positioned(left: left - 18, top: top, height: h, child: handle(true)),
      Positioned(left: left + w, top: top, height: h, child: handle(false)),
    ];
  }

  void _trimClip(int i, double dx, bool leftSide) {
    final c = _p.clips[i];
    final dOut = dx * 1000 / _pps; // ms of the finished video
    if (c.image) {
      if (leftSide) {
        final before = c.endMs;
        c.endMs = (c.endMs - dOut).round().clamp(500, 60000);
        _time.value = math.max(0, _t - (before - c.endMs));
      } else {
        c.endMs = (c.endMs + dOut).round().clamp(500, 60000);
      }
    } else {
      final dSrc = (dOut * c.speed).round();
      if (leftSide) {
        final before = c.outMs;
        c.startMs = (c.startMs + dSrc).clamp(0, c.endMs - 300);
        _time.value = math.max(0, _t - (before - c.outMs));
      } else {
        c.endMs = (c.endMs + dSrc).clamp(c.startMs + 300, c.srcDurMs);
      }
    }
    setState(() {});
  }

  void _trimText(int i, double dx, bool leftSide) {
    final tx = _p.texts[i];
    final d = (dx * 1000 / _pps).round();
    if (leftSide) {
      tx.startMs = (tx.startMs + d).clamp(0, tx.endMs - 300);
    } else {
      tx.endMs = (tx.endMs + d).clamp(tx.startMs + 300, math.max(tx.startMs + 300, _p.durationMs));
    }
    setState(() {});
  }

  void _moveText(int i, double dx) {
    final tx = _p.texts[i];
    final len = tx.endMs - tx.startMs;
    final int s = (tx.startMs + (dx * 1000 / _pps).round()).clamp(0, math.max(0, _p.durationMs - len)).toInt();
    tx.startMs = s;
    tx.endMs = s + len;
    setState(() {});
  }

  // ------------------------------------------------------------ toolbar

  Widget _toolbar() {
    final items = <_Tool>[];
    switch (_sel) {
      case _Sel.none:
        items.addAll([
          _Tool(Icons.content_cut, 'Edit', () => _selectClip(_p.clipAt(_t))),
          _Tool(Icons.add_photo_alternate_outlined, 'Add clip', _addClips),
          _Tool(Icons.music_note_outlined, 'Music', _p.music == null ? _pickMusic : () => setState(() => _sel = _Sel.music)),
          _Tool(Icons.title, 'Text', _addText),
          _Tool(Icons.auto_awesome_outlined, 'Filters', () {
            _selectClip(_p.clipAt(_t));
            _filtersSheet();
          }),
          _Tool(Icons.tune, 'Adjust', () {
            _selectClip(_p.clipAt(_t));
            _adjustSheet();
          }),
          _Tool(Icons.aspect_ratio, 'Ratio', _ratioSheet),
        ]);
      case _Sel.clip:
        final i = _selIndex;
        final c = _p.clips[i];
        items.addAll([
          _Tool(Icons.vertical_split_outlined, 'Split', _split),
          if (!c.image) _Tool(Icons.speed, 'Speed', () => _speedSheet(c)),
          if (!c.image) _Tool(c.mute ? Icons.volume_off : Icons.volume_up_outlined, 'Volume', () => _volumeSheet(c)),
          if (c.image) _Tool(Icons.timer_outlined, 'Duration', () => _durationSheet(c)),
          _Tool(Icons.auto_awesome_outlined, 'Filters', _filtersSheet),
          _Tool(Icons.tune, 'Adjust', _adjustSheet),
          _Tool(Icons.gradient, 'Fade', () => _fadeSheet(c)),
          _Tool(Icons.rotate_right, 'Rotate', () => _edit(() => c.rotate = (c.rotate + 90) % 360)),
          _Tool(Icons.flip, 'Mirror', () => _edit(() => c.flipH = !c.flipH)),
          _Tool(Icons.copy, 'Duplicate', () => _edit(() => _p.clips.insert(i + 1, c.copy()))),
          _Tool(Icons.arrow_back, 'Move left', () => _moveClip(i, -1)),
          _Tool(Icons.arrow_forward, 'Move right', () => _moveClip(i, 1)),
          _Tool(Icons.delete_outline, 'Delete', () => _deleteClip(i)),
        ]);
      case _Sel.text:
        final i = _selIndex;
        final tx = _p.texts[i];
        items.addAll([
          _Tool(Icons.edit_outlined, 'Edit', () => _editText(tx)),
          _Tool(Icons.first_page, 'Start here', () {
            if (_t < tx.endMs - 200) _edit(() => tx.startMs = _t);
          }),
          _Tool(Icons.last_page, 'End here', () {
            if (_t > tx.startMs + 200) _edit(() => tx.endMs = _t);
          }),
          _Tool(Icons.copy, 'Duplicate', () => _edit(() => _p.texts.add(EText.fromJson(tx.toJson())..y = (tx.y - 0.1).clamp(0.05, 0.95)))),
          _Tool(Icons.delete_outline, 'Delete', () => _edit(() => _p.texts.removeAt(i))),
        ]);
      case _Sel.music:
        final m = _p.music!;
        items.addAll([
          _Tool(Icons.volume_up_outlined, 'Volume', () => _musicVolumeSheet(m)),
          _Tool(Icons.start, 'Start from', () => _musicStartSheet(m)),
          _Tool(Icons.swap_horiz, 'Replace', _pickMusic),
          _Tool(Icons.delete_outline, 'Delete', () {
            _edit(() => _p.music = null);
            _mp.stop();
            _loadedMusic = null;
          }),
        ]);
    }
    return Container(
      height: 76,
      decoration: const BoxDecoration(
        color: Color(0xFF17171A),
        border: Border(top: BorderSide(color: Colors.white10)),
      ),
      child: Row(children: [
        if (_sel != _Sel.none)
          IconButton(icon: const Icon(Icons.keyboard_arrow_down), onPressed: _deselect, tooltip: 'Back'),
        Expanded(
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            children: [
              for (final it in items)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: it.onTap,
                  child: SizedBox(
                    width: 66,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(it.icon, size: 24),
                      const SizedBox(height: 5),
                      Text(it.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }

  // ------------------------------------------------------------ sheets

  /// A small panel at the bottom; the preview stays visible above it.
  Future<void> _sheet(String title, Widget Function(void Function(VoidCallback) up) body) async {
    await _pause();
    _checkpoint();
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      barrierColor: Colors.transparent,
      backgroundColor: const Color(0xFF1E1E22),
      showDragHandle: true,
      builder: (context) => StatefulBuilder(builder: (context, set) {
        void up(VoidCallback f) {
          f();
          set(() {});
          _changed();
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              body(up),
            ]),
          ),
        );
      }),
    );
    // Drop the undo step if nothing changed.
    if (_undo.isNotEmpty && _undo.last == jsonEncode(_p.toJson())) _undo.removeLast();
    _show(_t);
    if (mounted) setState(() {});
  }

  Widget _slider(String label, double v, double min, double max, ValueChanged<double> on,
          {String Function(double)? fmt, int? divisions}) =>
      Row(children: [
        SizedBox(width: 84, child: Text(label)),
        Expanded(child: Slider(value: v.clamp(min, max), min: min, max: max, divisions: divisions,
            label: fmt?.call(v) ?? v.toStringAsFixed(2), onChanged: on)),
        SizedBox(width: 48, child: Text(fmt?.call(v) ?? v.toStringAsFixed(2), textAlign: TextAlign.end)),
      ]);

  void _speedSheet(EClip c) => _sheet('Speed', (up) => Column(children: [
        Wrap(spacing: 8, children: [
          for (final s in const [0.25, 0.5, 1.0, 1.5, 2.0, 3.0, 4.0])
            ChoiceChip(label: Text('${s}x'), selected: c.speed == s, onSelected: (_) => up(() => c.speed = s)),
        ]),
        _slider('Speed', c.speed, 0.25, 4, (v) => up(() => c.speed = (v * 20).round() / 20),
            fmt: (v) => '${v.toStringAsFixed(2)}x'),
      ]));

  void _volumeSheet(EClip c) => _sheet('Volume', (up) => Column(children: [
        _slider('Volume', c.volume, 0, 2, (v) => up(() => c.volume = (v * 20).round() / 20),
            fmt: (v) => '${(v * 100).round()}%'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mute this clip'),
          value: c.mute,
          onChanged: (v) => up(() => c.mute = v),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            icon: const Icon(Icons.done_all),
            label: const Text('Apply to all clips'),
            onPressed: () => up(() {
              for (final o in _p.clips) {
                o.volume = c.volume;
                o.mute = c.mute;
              }
            }),
          ),
        ),
      ]));

  void _durationSheet(EClip c) => _sheet('Photo duration', (up) => _slider(
      'Duration', c.endMs / 1000, 0.5, 15, (v) => up(() => c.endMs = (v * 10).round() * 100),
      fmt: (v) => '${v.toStringAsFixed(1)}s'));

  void _fadeSheet(EClip c) => _sheet('Fade (from / to black)', (up) => Column(children: [
        _slider('Fade in', c.fadeInMs / 1000, 0, 3, (v) => up(() => c.fadeInMs = (v * 10).round() * 100),
            fmt: (v) => '${v.toStringAsFixed(1)}s'),
        _slider('Fade out', c.fadeOutMs / 1000, 0, 3, (v) => up(() => c.fadeOutMs = (v * 10).round() * 100),
            fmt: (v) => '${v.toStringAsFixed(1)}s'),
      ]));

  void _filtersSheet() {
    final c = _p.clips[_curClip];
    _sheet('Filters', (up) => Column(children: [
          SizedBox(
            height: 96,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final name in filterPresets.keys)
                  GestureDetector(
                    onTap: () => up(() => c.filter = name),
                    child: Container(
                      width: 68,
                      margin: const EdgeInsets.only(right: 8),
                      child: Column(children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: c.filter == name ? _accent : Colors.transparent, width: 2.5),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: ColorFiltered(
                              colorFilter: ColorFilter.matrix(flutterMatrix(filterPresets[name]!)),
                              child: ClipThumb(clip: c),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(name == 'none' ? 'None' : name, style: const TextStyle(fontSize: 11)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.done_all),
              label: const Text('Apply to all clips'),
              onPressed: () => up(() {
                for (final o in _p.clips) {
                  o.filter = c.filter;
                }
              }),
            ),
          ),
        ]));
  }

  void _adjustSheet() {
    final c = _p.clips[_curClip];
    String pct(double v) => '${(v * 100).round()}';
    _sheet('Adjust', (up) => Column(children: [
          _slider('Brightness', c.brightness, -1, 1, (v) => up(() => c.brightness = v), fmt: pct),
          _slider('Contrast', c.contrast, -1, 1, (v) => up(() => c.contrast = v), fmt: pct),
          _slider('Saturation', c.saturation, -1, 1, (v) => up(() => c.saturation = v), fmt: pct),
          _slider('Warmth', c.warmth, -1, 1, (v) => up(() => c.warmth = v), fmt: pct),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            TextButton(
              onPressed: () => up(() {
                c.brightness = 0;
                c.contrast = 0;
                c.saturation = 0;
                c.warmth = 0;
              }),
              child: const Text('Reset'),
            ),
            TextButton.icon(
              icon: const Icon(Icons.done_all),
              label: const Text('Apply to all clips'),
              onPressed: () => up(() {
                for (final o in _p.clips) {
                  o.brightness = c.brightness;
                  o.contrast = c.contrast;
                  o.saturation = c.saturation;
                  o.warmth = c.warmth;
                }
              }),
            ),
          ]),
        ]));
  }

  void _ratioSheet() => _sheet('Canvas', (up) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final r in ratios.keys)
            ChoiceChip(label: Text(r), selected: _p.ratio == r, onSelected: (_) => up(() => _p.ratio = r)),
        ]),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Fit (black bars)'), icon: Icon(Icons.fit_screen)),
            ButtonSegment(value: true, label: Text('Fill (crop)'), icon: Icon(Icons.crop)),
          ],
          selected: {_p.fill},
          onSelectionChanged: (s) => up(() => _p.fill = s.first),
        ),
      ]));

  void _musicVolumeSheet(EMusic m) => _sheet('Music volume', (up) => Column(children: [
        _slider('Music', m.volume, 0, 2, (v) {
          up(() => m.volume = (v * 20).round() / 20);
          _mp.setVolume(math.min(m.volume, 1.3) * 100);
        }, fmt: (v) => '${(v * 100).round()}%'),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => up(() {
              for (final c in _p.clips) {
                c.mute = true;
              }
            }),
            child: const Text('Mute the clips (music only)'),
          ),
        ),
      ]));

  void _musicStartSheet(EMusic m) => _sheet('Start the song from', (up) => _slider(
      'Start', m.startMs / 1000, 0, math.max(1, (m.srcDurMs - 1000) / 1000),
      (v) => up(() => m.startMs = (v * 1000).round()),
      fmt: (v) => fmtMs((v * 1000).round())));
}

class _Tool {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Tool(this.icon, this.label, this.onTap);
}

class _Swatches extends StatelessWidget {
  final List<int> colors;
  final int value;
  final ValueChanged<int> onPick;
  const _Swatches({required this.colors, required this.value, required this.onPick});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 34,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final c in colors)
            GestureDetector(
              onTap: () => onPick(c),
              child: Container(
                width: 30,
                height: 30,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(color: value == c ? _accent : Colors.white24, width: value == c ? 3 : 1),
                ),
              ),
            ),
        ]),
      );
}

class _TextsPainter extends CustomPainter {
  final List<EText> texts;
  final EText? selected;
  _TextsPainter(this.texts, this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    for (final t in texts) {
      paintText(canvas, size, t);
      if (identical(t, selected)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(textRect(t, size).inflate(4), const Radius.circular(6)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Colors.white,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_TextsPainter old) => true;
}

/// A clip on the timeline: a row of frames from the part that is used.
class _ClipStrip extends StatelessWidget {
  final EClip clip;
  final double width;
  final double visibleFrom;
  final double visibleTo;
  const _ClipStrip({required this.clip, required this.width, required this.visibleFrom, required this.visibleTo});

  static const _tileW = 40.0;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ColoredBox(
        color: const Color(0xFF2A2A30),
        child: clip.image
            ? _tiles((_) => Image.file(File(clip.path), fit: BoxFit.cover, cacheWidth: 100, gaplessPlayback: true))
            : FutureBuilder<FrameStrip>(
                future: frameStrip(clip.path, clip.srcDurMs),
                builder: (context, s) {
                  final strip = s.data;
                  if (strip == null || strip.paths.isEmpty) {
                    return const Center(child: Icon(Icons.movie_outlined, size: 18, color: Colors.white38));
                  }
                  return _tiles((x) {
                    final src = clip.startMs + ((x + _tileW / 2) / width * (clip.endMs - clip.startMs)).round();
                    final f = strip.at(src);
                    return f.isEmpty
                        ? const SizedBox()
                        : Image.file(File(f), fit: BoxFit.cover, gaplessPlayback: true);
                  });
                },
              ),
      ),
    );
  }

  Widget _tiles(Widget Function(double x) tile) {
    final first = math.max(0, (visibleFrom / _tileW).floor());
    final last = (visibleTo / _tileW).ceil();
    return Stack(children: [
      for (var i = first; i <= last && i * _tileW < width; i++)
        Positioned(left: i * _tileW, top: 0, bottom: 0, width: _tileW, child: tile(i * _tileW)),
      Positioned(
        right: 0,
        bottom: 2,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          color: Colors.black45,
          child: Text('${(clip.outMs / 1000).toStringAsFixed(1)}s',
              style: const TextStyle(fontSize: 10, color: Colors.white)),
        ),
      ),
    ]);
  }
}

class _ExportDialog extends StatefulWidget {
  final String spec;
  const _ExportDialog({required this.spec});

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  int _pct = 0;
  Timer? _poll;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(milliseconds: 400), (_) async {
      final p = await exportProgress();
      if (mounted && p >= 0) setState(() => _pct = p);
    });
    exportVideo(widget.spec).then((err) {
      _poll?.cancel();
      if (mounted) Navigator.of(context).pop(_cancelled ? 'cancelled' : err);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Exporting…'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('$_pct%', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _pct / 100),
          const SizedBox(height: 12),
          const Text('Keep the app open until it finishes.', textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              _cancelled = true;
              cancelExport();
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}

/// Pick a song from the music library for the background.
class _SongPicker extends StatefulWidget {
  const _SongPicker();

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = [
      for (final t in musicLibrary.tracks)
        if (q.isEmpty || t.title.toLowerCase().contains(q) || t.artist.toLowerCase().contains(q)) t,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: false,
          decoration: const InputDecoration(hintText: 'Search songs', border: InputBorder.none),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: list.isEmpty
          ? const Center(child: Text('No songs. Open the Music tab once to find your songs.'))
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final t = list[i];
                return ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(fmtMs(t.durationMs)),
                  onTap: () => Navigator.pop(context, t),
                );
              },
            ),
    );
  }
}
