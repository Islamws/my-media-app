import '../diagnostics.dart';
import '../activity_profile.dart';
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
import '../media_texture.dart';
import '../resume_store.dart' show DebugLog;
import '../video_player_page.dart';
import 'editor_home.dart';
import 'editor_model.dart';
import 'editor_native.dart';
import 'editor_play_guard.dart';
import 'editor_preview_start.dart';

const _accent = Color(0xFF00E5CC);

enum _Sel { none, clip, text, music }

class EditorPage extends StatefulWidget {
  final EProject project;
  const EditorPage({super.key, required this.project});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage>
    with SingleTickerProviderStateMixin {
  late EProject _p = widget.project;
  final _undo = <String>[];
  final _redo = <String>[];

  final mk.Player _vp = mk.Player();
  late final VideoController _vc = VideoController(_vp);
  final mk.Player _mp = mk.Player();
  (String, int)? _loadedVideo;
  String? _loadedMusic;

  final ValueNotifier<int> _time = ValueNotifier(0);
  bool _playing = false;
  late final Ticker _ticker = createTicker(_tick);
  Duration _lastTick = Duration.zero;
  int _clipShown = -1;
  bool _clockReady = false;
  bool _scrubbing = false;
  bool _closed = false;
  int _request = 0;
  int _lastMusicCheck = 0;
  int _lastUiUpdate = 0;
  int? _startupSource;
  int _startupUntil = 0;
  bool _startupCorrected = false;
  Future<void> _transportWork = Future<void>.value();
  bool _musicCorrecting = false;
  int _scrubGesture = 0;
  final ValueNotifier<int> _previewClip = ValueNotifier(0);

  _Sel _sel = _Sel.none;
  int _selIndex = -1;
  double _pps = 60; // timeline pixels per second
  double _zoomStart = 60;
  int? _dragText; // text being moved on the preview
  double _textSizeStart = 0.07;

  Timer? _saveTimer;

  int get _t => _time.value;
  set _t(int v) => _time.value = v.clamp(0, math.max(0, _p.durationMs - 1));

  @override
  void initState() {
    super.initState();
    player.pause();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_show(0));
    });
  }

  @override
  void dispose() {
    _closed = true;
    _request++;
    _ticker.dispose();
    _saveTimer?.cancel();
    saveProject(_p);
    unawaited(_transportWork.whenComplete(() async {
      await _vp.dispose();
      await _mp.dispose();
    }));
    _previewClip.dispose();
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
    _saveTimer =
        Timer(const Duration(milliseconds: 700), () => saveProject(_p));
  }

  /// Changes the project as one step that Undo can take back.
  void _edit(VoidCallback change) {
    _checkpoint();
    change();
    _changed();
    _show(_t, play: _playing);
  }

  void _restore(List<String> from, List<String> to) {
    if (from.isEmpty) return;
    to.add(jsonEncode(_p.toJson()));
    final keep = _p;
    _p = EProject.fromJson(jsonDecode(from.removeLast()))
      ..id = keep.id
      ..name = keep.name;
    _changed();
    _show(_t, play: _playing);
  }

  void _toast(String s) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
          SnackBar(content: Text(s), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------ preview

  /// Cancel obsolete commands before they reach either native player.
  Future<void> _queueTransport(Future<void> Function(int) action) {
    final request = ++_request;
    _clockReady = false;
    // One failed command must never freeze the queue: that is how the play
    // button ended up doing nothing at all, with no message, until the editor
    // was closed and reopened.
    return _transportWork = chainTransport(_transportWork, () async {
      if (!_current(request)) return;
      try {
        await action(request);
      } catch (e) {
        DebugLog.add('editor: transport failed $e');
        _loadedVideo = null;
        _loadedMusic = null;
        _ticker.stop();
        if (mounted) setState(() => _playing = false);
        try {
          await Future.wait<void>([_vp.pause(), _mp.pause()]);
        } catch (_) {}
        if (!_current(request)) return;
        _toast("Couldn't preview this media");
      }
    }, onError: (e) {
      DebugLog.add('editor: transport queue error $e');
      if (mounted && _playing) setState(() => _playing = false);
    });
  }

  bool _current(int request) => !_closed && mounted && request == _request;

  /// Play must move the picture, not only the app's own flags.
  Future<void> _ensurePreviewPlaying(
      int request, EClip clip, int source) async {
    final native = _vp.platform;
    if (clip.image || native is! mk.NativePlayer) return;
    final running = await ensureEnginePlaying(
      current: () => _current(request) && _playing,
      readPause: () => native
          .getProperty('pause')
          .timeout(const Duration(milliseconds: 400)),
      unpause: () => native
          .setProperty('pause', 'no')
          .timeout(const Duration(milliseconds: 400)),
      reload: () async {
        if (!_current(request) || !_playing) return false;
        try {
          _loadedVideo = null;
          await _vp.open(
              mk.Media(clip.path,
                  start: Duration(milliseconds: source),
                  end: Duration(milliseconds: clip.endMs)),
              play: true);
          if (!_current(request)) return false;
          _loadedVideo = (clip.path, clip.endMs);
          return true;
        } catch (_) {
          return false;
        }
      },
    );
    if (!_current(request) || !_playing) return;
    if (running) {
      _clockReady = true;
      return;
    }
    // Never show a running preview that is not running.
    _ticker.stop();
    setState(() => _playing = false);
  }

  Future<void> _waitForSource(mk.Player player, int request) async {
    final clock = Stopwatch()..start();
    while (_current(request) && player.state.duration == Duration.zero) {
      if (clock.elapsedMilliseconds > 5000)
        throw TimeoutException('Loading preview');
      await Future<void>.delayed(const Duration(milliseconds: 12));
    }
  }

  Future<void> _seekExact(mk.Player player, int ms, int request,
      {bool awaitFrame = false}) async {
    final native = player.platform;
    if (native is mk.NativePlayer) await native.setProperty('hr-seek', 'yes');
    if (!_current(request)) return;
    // Player.seek also resets media_kit's completed flag after EOF.
    await player.seek(Duration(milliseconds: ms));
    if (!awaitFrame || native is! mk.NativePlayer) return;
    final clock = Stopwatch()..start();
    while (_current(request)) {
      final seeking = await native.getProperty('seeking');
      final position = await native.getProperty('time-pos');
      final source = (double.tryParse(position) ?? -1) * 1000;
      // Video timestamps can land on the next available source frame.
      if (seeking == 'no' && (source - ms).abs() <= 160) return;
      if (clock.elapsedMilliseconds > 350) return;
      await Future<void>.delayed(const Duration(milliseconds: 12));
    }
  }

  Future<void> _show(int t, {bool play = false}) {
    if (!mounted || _p.clips.isEmpty) return Future<void>.value();
    final time = t.clamp(0, math.max(0, _p.durationMs - 1)).toInt();
    final i = _p.clipAt(time);
    final clip = _p.clips[i].copy();
    final source = clip.sourceAt(time - _p.clipStart(i));
    final currentMusic = _p.music;
    final music =
        currentMusic == null ? null : EMusic.fromJson(currentMusic.toJson());
    return _queueTransport((request) async {
      await Future.wait<void>([_vp.pause(), _mp.pause()]);
      if (!_current(request)) return;
      await startEditedPreview(
        current: () => _current(request),
        prepare: () async {
          if (!clip.image) {
            // Native end bounds source audio at the trim edge.
            final key = (clip.path, clip.endMs);
            if (_loadedVideo != key) {
              _loadedVideo = null;
              await _vp.open(
                  mk.Media(clip.path,
                      start: Duration(milliseconds: source),
                      end: Duration(milliseconds: key.$2)),
                  play: false);
              await _waitForSource(_vp, request);
              if (!_current(request)) return;
              _loadedVideo = key;
            }
            if (_vp.state.rate != clip.speed) await _vp.setRate(clip.speed);
            await _setPreviewVolume(_vp, clip.mute ? 0 : clip.volume);
          }
          if (!_current(request) || !play || music == null || music.loopMs <= 0)
            return;
          if (_loadedMusic != music.path) {
            _loadedMusic = null;
            await _mp.open(mk.Media(music.path), play: false);
            await _waitForSource(_mp, request);
            if (!_current(request)) return;
            _loadedMusic = music.path;
          }
          final native = _mp.platform;
          if (native is mk.NativePlayer) {
            await native.setProperty(
                'ab-loop-a', (music.startMs / 1000).toStringAsFixed(3));
            await native.setProperty(
                'ab-loop-b', (music.srcDurMs / 1000).toStringAsFixed(3));
          }
          await _setPreviewVolume(_mp, music.volume);
        },
        playing: play,
        seek: ({required awaitFrame}) async {
          if (!clip.image)
            await _seekExact(_vp, source, request, awaitFrame: awaitFrame);
          if (!_current(request) || !play || music == null || music.loopMs <= 0)
            return;
          await _seekExact(_mp, music.sourceAt(time), request);
        },
        play: () async {
          _clipShown = i;
          _previewClip.value = i;
          if (!play || !_playing) return;
          _startupSource = clip.image ? null : source;
          _startupUntil = _lastTick.inMilliseconds + 1200;
          _startupCorrected = false;
          await Future.wait<void>([
            if (!clip.image) _vp.play(),
            if (music != null && music.loopMs > 0) _mp.play(),
          ]);
          if (!_current(request) || !_playing) return;
          // The engine can stay paused while media_kit reports playing.
          unawaited(_ensurePreviewPlaying(request, clip, source));
        },
      );
    });
  }

  Future<void> _setPreviewVolume(mk.Player player, double gain) async {
    final native = player.platform;
    if (gain > 1.3 && native is mk.NativePlayer) {
      await native.setProperty('volume-max', '200');
    }
    if (player.state.volume != gain * 100) await player.setVolume(gain * 100);
  }

  /// A press acts on its own. The decision comes from the engine, because the
  /// app's own flag could say "playing" while the player was paused, and the
  /// press then did nothing at all.
  void _togglePlay() {
    final enginePlaying = _vp.state.playing || _mp.state.playing;
    DebugLog.add('editor: press app=$_playing engine=$enginePlaying');
    pressPreview(
      decide: () => previewPress(appPlaying: _playing, enginePlaying: enginePlaying),
      play: _play,
      pause: _pause,
    );
  }

  Future<void> _play() async {
    if (_p.clips.isEmpty || _closed) {
      // Silent before: pressing play on a project with no clips, or on a page
      // that has closed, did nothing and said nothing.
      DebugLog.add('editor: play ignored clips=${_p.clips.length} closed=$_closed');
      return;
    }
    if (_t >= _p.durationMs - 1) _t = 0;
    setState(() {
      _playing = true;
      _scrubbing = false;
    });
    _lastTick = Duration.zero;
    _lastMusicCheck = 0;
    _lastUiUpdate = 0;
    if (!_ticker.isActive) _ticker.start();
    await _show(_t, play: true);
    if (!mounted || !_playing || _closed) return;
    // The command can be superseded while it runs, and then the picture never
    // starts even though the button says it did. The engine is the truth.
    final i = _p.clipAt(_t);
    final clip = _p.clips[i];
    if (clip.image || _vp.state.playing) return;
    DebugLog.add('editor: play did not start, nudging the engine');
    await _ensurePreviewPlaying(
        _request, clip, clip.sourceAt(_t - _p.clipStart(i)));
  }

  Future<void> _pause() {
    _ticker.stop();
    if (mounted && _playing) setState(() => _playing = false);
    return _queueTransport((_) async {
      await Future.wait<void>([_vp.pause(), _mp.pause()]);
    });
  }

  void _alignMusic(int time) {
    final music = _p.music;
    if (music == null || music.loopMs <= 0 || _musicCorrecting) return;
    final target = music.sourceAt(time);
    final actual = _mp.state.position.inMilliseconds;
    final delta = (actual - target).abs();
    // A small clock offset can straddle the loop boundary.
    final wrappedDelta =
        delta <= music.loopMs ? math.min(delta, music.loopMs - delta) : delta;
    if (!_mp.state.completed && wrappedDelta <= 160) return;
    final request = _request;
    _musicCorrecting = true;
    _transportWork = _transportWork
        .then((_) async {
          if (!_current(request) || !_playing) return;
          await _seekExact(_mp, music.sourceAt(_t), request);
          if (_current(request) && _playing) await _mp.play();
        })
        .catchError((Object _) {})
        .whenComplete(() => _musicCorrecting = false);
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMilliseconds;
    if (dt <= 0) return;
    _lastTick += Duration(milliseconds: dt);
    if (!_playing ||
        !_clockReady ||
        _clipShown < 0 ||
        _clipShown >= _p.clips.length) return;
    final clip = _p.clips[_clipShown];
    final start = _p.clipStart(_clipShown);
    final end = start + clip.outMs;
    int next;
    if (clip.image) {
      next = _t + dt;
    } else {
      if (_vp.state.buffering && !_vp.state.completed) return;
      final source = _vp.state.position.inMilliseconds;
      final startSource = _startupSource;
      if (startSource != null && !_vp.state.completed) {
        final wall = elapsed.inMilliseconds;
        if (source + 160 >= startSource) {
          if (wall >= _startupUntil) _startupSource = null;
        } else if (wall < _startupUntil) {
          if (!_startupCorrected && wall >= _startupUntil - 950) {
            _startupCorrected = true;
            final request = _request;
            _transportWork = _transportWork.then((_) async {
              if (_current(request) && _playing)
                await _seekExact(_vp, startSource, request);
            }).catchError((Object _) {});
          }
          return;
        } else {
          _startupSource = null;
          // If the native surface reset and couldn't reach the seek point,
          // let the timeline follow what is actually playing.
          _t = start + clip.outputAtSource(source);
        }
      }
      next = source >= clip.endMs || _vp.state.completed
          ? end
          : math.max(_t, start + clip.outputAtSource(source));
    }
    if (next >= _p.durationMs) {
      _t = _p.durationMs - 1;
      unawaited(_pause());
      return;
    }
    if (next >= end) {
      _t = end;
      unawaited(_show(end, play: true));
      return;
    }
    // The time label and timeline don't need a full widget rebuild per frame.
    final wall = elapsed.inMilliseconds;
    if (clip.image || wall - _lastUiUpdate >= 33) {
      _lastUiUpdate = wall;
      _t = next;
    }
    if (wall - _lastMusicCheck >= 250) {
      _lastMusicCheck = wall;
      _alignMusic(next);
    }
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
    showDialog(
        context: context,
        barrierDismissible: false,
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
    final t = EText(
        text: '', startMs: start, endMs: math.min(_p.durationMs, start + 3000));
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
          0xFFFFFFFF,
          0xFF000000,
          0xFFFFEB3B,
          0xFFFF5252,
          0xFFFF4081,
          0xFFE040FB,
          0xFF7C4DFF,
          0xFF448AFF,
          0xFF18FFFF,
          0xFF69F0AE,
          0xFFFFAB40,
          0xFF8D6E63,
        ];
        return Padding(
          padding: EdgeInsets.fromLTRB(
              16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: ctrl,
                  autofocus: isNew,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(
                      hintText: 'Type your text', border: OutlineInputBorder()),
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
                _Swatches(
                    colors: colors,
                    value: t.color,
                    onPick: (c) => up(() => t.color = c)),
                if (t.style != 0) ...[
                  const SizedBox(height: 10),
                  Text(t.style == 1 ? 'Box colour' : 'Outline colour'),
                  const SizedBox(height: 6),
                  _Swatches(
                    colors: [
                      for (final c in colors) (c & 0x00FFFFFF) | 0xCC000000
                    ],
                    value: t.boxColor,
                    onPick: (c) => up(() => t.boxColor = c),
                  ),
                ],
                Row(children: [
                  const Text('Size'),
                  Expanded(
                    child: Slider(
                        value: t.size.clamp(0.03, 0.2),
                        min: 0.03,
                        max: 0.2,
                        onChanged: (v) => up(() => t.size = v)),
                  ),
                  const Text('Bold'),
                  Switch(value: t.bold, onChanged: (v) => up(() => t.bold = v)),
                ]),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Done')),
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
    final t = await Navigator.of(context)
        .push<Track>(MaterialPageRoute(builder: (_) => const _SongPicker()));
    if (t == null || !mounted) return;
    var dur = t.durationMs;
    if (dur <= 0) dur = (await mediaInfo(t.path)).durationMs;
    _edit(() {
      _p.music = EMusic(path: t.path, title: t.title, srcDurMs: dur);
      _sel = _Sel.music;
    });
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
            child: Text('Export video',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          ListTile(
              leading: const Icon(Icons.hd),
              title: const Text('1080p'),
              subtitle: const Text('Best quality (recommended)'),
              onTap: () => Navigator.pop(context, 1080)),
          ListTile(
              leading: const Icon(Icons.sd),
              title: const Text('720p'),
              subtitle: const Text('Smaller file, faster'),
              onTap: () => Navigator.pop(context, 720)),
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
    final out = '/storage/emulated/0/Movies/Mediora/'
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
            'path': c.path,
            'image': c.image,
            'durationMs': c.outMs,
            'startMs': c.startMs,
            'endMs': c.endMs,
            'speed': c.speed,
            'volume': c.volume,
            'mute': c.mute,
            'rotate': c.rotate,
            'flipH': c.flipH,
            'flipV': c.flipV,
            'matrix': c.hasColor ? exportMatrix(clipMat(c)) : null,
            'fadeInMs': c.fadeInMs,
            'fadeOutMs': c.fadeOutMs,
            'outMs': c.outMs,
          },
      ],
      'overlays': overlays,
      if (_p.music case final music? when music.loopMs > 0)
        'music': {
          'path': music.path,
          'startMs': music.startMs,
          'endMs': music.srcDurMs,
          'volume': music.volume
        },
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
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'))
          ],
        ),
      );
      return;
    }
    await mediaScan(out);
    activityProfile.record('Video export', out.split('/').last, opened: true);
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: _accent, size: 48),
        title: const Text('Video saved'),
        content: Text('Movies/Mediora/${out.split('/').last}'),
        actions: [
          TextButton(
            onPressed: () =>
                SharePlus.instance.share(ShareParams(files: [XFile(out)])),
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
        colorScheme: Theme.of(context)
            .colorScheme
            .copyWith(primary: _accent, onPrimary: Colors.black),
        sliderTheme: const SliderThemeData(
            showValueIndicator: ShowValueIndicator.onDrag),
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
              leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.maybePop(context)),
              title: Text(_p.name, style: const TextStyle(fontSize: 16)),
              actions: [
const ReportAction(),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: _accent,
                        foregroundColor: Colors.black,
                        visualDensity: VisualDensity.compact),
                    onPressed: _p.clips.isEmpty ? null : _export,
                    child: const Text('Export',
                        style: TextStyle(fontWeight: FontWeight.w700)),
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
            if (d.pointerCount > 1)
              t.size = (_textSizeStart * d.scale).clamp(0.03, 0.25);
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
                  if (_p.clips.isNotEmpty)
                    ValueListenableBuilder<int>(
                        valueListenable: _previewClip,
                        builder: (_, index, __) {
                          final i = index.clamp(0, _p.clips.length - 1).toInt();
                          final clip = _p.clips[i];
                          final visual = _clipView(i, scrub: _scrubbing);
                          return ValueListenableBuilder<int>(
                              valueListenable: _time,
                              child: visual,
                              builder: (_, time, child) => Opacity(
                                  opacity: _fade(clip, time - _p.clipStart(i)),
                                  child: child));
                        }),
                  RepaintBoundary(
                      child: CustomPaint(
                    painter: _TextsPainter(
                        _p.texts,
                        _sel == _Sel.text && _selIndex < _p.texts.length
                            ? _p.texts[_selIndex]
                            : null,
                        _time),
                  )),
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

  Widget _clipView(int i, {bool scrub = false}) {
    final c = _p.clips[i];
    final w = c.width > 0 ? c.width.toDouble() : 1920.0;
    final h = c.height > 0 ? c.height.toDouble() : 1080.0;
    Widget v = c.image
        ? Image.file(File(c.path),
            fit: BoxFit.fill, cacheWidth: 1280, gaplessPlayback: true)
        : scrub
            ? _ScrubFrames(
                clip: c,
                clipStart: _p.clipStart(i),
                time: _time,
                // The player's texture drawn directly: media_kit's Video widget
                // hides itself until the player reports a size, and when that
                // report never arrives the preview is simply black. This is the
                // same fix the peek card and the cut screen already carry.
                fallback: _loadedVideo?.$1 == c.path
                    ? MediaTexture(controller: _vc, tag: 'editor-scrub')
                    : const SizedBox.expand())
            : MediaTexture(controller: _vc, tag: 'editor-preview');
    v = SizedBox(width: w, height: h, child: v);
    if (c.flipH || c.flipV) {
      v = Transform(
        alignment: Alignment.center,
        transform:
            Matrix4.diagonal3Values(c.flipH ? -1 : 1, c.flipV ? -1 : 1, 1),
        child: v,
      );
    }
    if (c.rotate != 0) v = RotatedBox(quarterTurns: c.rotate ~/ 90, child: v);
    v = FittedBox(fit: _p.fill ? BoxFit.cover : BoxFit.contain, child: v);
    if (c.hasColor)
      v = ColorFiltered(
          colorFilter: ColorFilter.matrix(flutterMatrix(clipMat(c))), child: v);
    return v;
  }

  double _fade(EClip c, int local) {
    var k = 1.0;
    if (c.fadeInMs > 0) k = math.min(k, local / c.fadeInMs);
    if (c.fadeOutMs > 0) k = math.min(k, (c.outMs - local) / c.fadeOutMs);
    return k.clamp(0.0, 1.0);
  }

  Widget _transport() {
    return SizedBox(
      height: 48,
      child: Row(children: [
        const SizedBox(width: 12),
        ValueListenableBuilder<int>(
          valueListenable: _time,
          builder: (_, t, __) => Text(
              '${fmtMs(t, tenths: true)} / ${fmtMs(_p.durationMs)}',
              style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()], fontSize: 13)),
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
          _scrubGesture++;
          unawaited(_pause());
        },
        onScaleEnd: (_) {
          if (!_scrubbing) return;
          // Keep the thumbnail on screen until the exact seek is queued.
          _finishScrub();
        },
        onScaleUpdate: (d) {
          if (d.pointerCount > 1) {
            setState(() =>
                _pps = (_zoomStart * d.horizontalScale).clamp(8.0, 400.0));
          } else {
            _t = _t - (d.focalPointDelta.dx * 1000 / _pps).round();
            _showScrubFrame();
          }
        },
        child: ValueListenableBuilder<int>(
          valueListenable: _time,
          builder: (context, t, _) => ClipRect(child: _timelineAt(t, width)),
        ),
      );
    });
  }

  void _showScrubFrame() {
    if (_p.clips.isEmpty) return;
    if (!_scrubbing) setState(() => _scrubbing = true);
    _previewClip.value = _p.clipAt(_t);
  }

  void _finishScrub() {
    final gesture = _scrubGesture;
    unawaited(_show(_t).whenComplete(() {
      if (mounted && _scrubGesture == gesture && _scrubbing) {
        setState(() => _scrubbing = false);
      }
    }));
  }

  double _x(int ms, int t, double width) => width / 2 + (ms - t) * _pps / 1000;

  Widget _timelineAt(int t, double width) {
    final total = _p.durationMs;
    final children = <Widget>[];

    // Ruler
    final stepS = _pps >= 120
        ? 1
        : _pps >= 40
            ? 2
            : _pps >= 18
                ? 5
                : 10;
    final firstS = math.max(0, ((t - width / 2 * 1000 / _pps) / 1000).floor());
    final lastS = ((t + width / 2 * 1000 / _pps) / 1000).ceil();
    for (var s = firstS - firstS % stepS;
        s <= math.min(lastS, total ~/ 1000 + 1);
        s += stepS) {
      children.add(Positioned(
        left: _x(s * 1000, t, width) - 20,
        top: 2,
        width: 40,
        child: Text(fmtMs(s * 1000),
            textAlign: TextAlign.center,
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
          child: _ClipStrip(
              clip: c,
              width: w,
              visibleFrom: math.max(0, -left),
              visibleTo: math.min(w, width - left)),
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
      if (sel)
        children.addAll(_handles(left, w, _rulerH, _videoH,
            (dx, leftSide) => _trimClip(i, dx, leftSide)));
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
          child: const SizedBox(
              width: 36,
              height: 36,
              child: Icon(Icons.add, color: Colors.black)),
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
      if (sel)
        children.addAll(
            _handles(left, w, textTop, _barH, (dx, l) => _trimText(i, dx, l)));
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
              Text('Add music',
                  style: TextStyle(fontSize: 12, color: Colors.white70)),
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
        child: Container(
            width: 2,
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(1),
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 3)
                ])),
      ),
    ));
    return Stack(clipBehavior: Clip.none, children: children);
  }

  Widget _badge(String s) => Container(
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
            color: Colors.black54, borderRadius: BorderRadius.circular(4)),
        child:
            Text(s, style: const TextStyle(fontSize: 10, color: Colors.white)),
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
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: const TextStyle(
                    fontSize: 12,
                    color: Colors.black87,
                    fontWeight: FontWeight.w600)),
          ),
        ]),
      );

  List<Widget> _handles(double left, double w, double top, double h,
      void Function(double dx, bool left) drag) {
    Widget handle(bool l) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            _checkpoint();
            _scrubGesture++;
            unawaited(_pause());
          },
          onHorizontalDragUpdate: (d) {
            drag(d.delta.dx, l);
            _t = _t;
            _showScrubFrame();
          },
          onHorizontalDragEnd: (_) {
            _changed();
            _finishScrub();
          },
          onHorizontalDragCancel: () {
            _changed();
            _finishScrub();
          },
          child: Container(
            width: 18,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(l ? 6 : 0),
                  right: Radius.circular(l ? 0 : 6)),
            ),
            child: Icon(l ? Icons.chevron_left : Icons.chevron_right,
                size: 18, color: Colors.black),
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
      tx.endMs = (tx.endMs + d)
          .clamp(tx.startMs + 300, math.max(tx.startMs + 300, _p.durationMs));
    }
    setState(() {});
  }

  void _moveText(int i, double dx) {
    final tx = _p.texts[i];
    final len = tx.endMs - tx.startMs;
    final int s = (tx.startMs + (dx * 1000 / _pps).round())
        .clamp(0, math.max(0, _p.durationMs - len))
        .toInt();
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
          _Tool(
              Icons.music_note_outlined,
              'Music',
              _p.music == null
                  ? _pickMusic
                  : () => setState(() => _sel = _Sel.music)),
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
          if (!c.image)
            _Tool(c.mute ? Icons.volume_off : Icons.volume_up_outlined,
                'Volume', () => _volumeSheet(c)),
          if (c.image)
            _Tool(Icons.timer_outlined, 'Duration', () => _durationSheet(c)),
          _Tool(Icons.auto_awesome_outlined, 'Filters', _filtersSheet),
          _Tool(Icons.tune, 'Adjust', _adjustSheet),
          _Tool(Icons.gradient, 'Fade', () => _fadeSheet(c)),
          _Tool(Icons.rotate_right, 'Rotate',
              () => _edit(() => c.rotate = (c.rotate + 90) % 360)),
          _Tool(Icons.flip, 'Mirror', () => _edit(() => c.flipH = !c.flipH)),
          _Tool(Icons.copy, 'Duplicate',
              () => _edit(() => _p.clips.insert(i + 1, c.copy()))),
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
          _Tool(
              Icons.copy,
              'Duplicate',
              () => _edit(() => _p.texts.add(EText.fromJson(tx.toJson())
                ..y = (tx.y - 0.1).clamp(0.05, 0.95)))),
          _Tool(Icons.delete_outline, 'Delete',
              () => _edit(() => _p.texts.removeAt(i))),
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
          IconButton(
              icon: const Icon(Icons.keyboard_arrow_down),
              onPressed: _deselect,
              tooltip: 'Back'),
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
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(it.icon, size: 24),
                          const SizedBox(height: 5),
                          Text(it.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
  Future<void> _sheet(String title,
      Widget Function(void Function(VoidCallback) up) body) async {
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
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  body(up),
                ]),
          ),
        );
      }),
    );
    // Drop the undo step if nothing changed.
    if (_undo.isNotEmpty && _undo.last == jsonEncode(_p.toJson()))
      _undo.removeLast();
    _show(_t);
    if (mounted) setState(() {});
  }

  Widget _slider(String label, double v, double min, double max,
          ValueChanged<double> on,
          {String Function(double)? fmt, int? divisions}) =>
      Row(children: [
        SizedBox(width: 84, child: Text(label)),
        Expanded(
            child: Slider(
                value: v.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                label: fmt?.call(v) ?? v.toStringAsFixed(2),
                onChanged: on)),
        SizedBox(
            width: 48,
            child: Text(fmt?.call(v) ?? v.toStringAsFixed(2),
                textAlign: TextAlign.end)),
      ]);

  void _speedSheet(EClip c) => _sheet(
      'Speed',
      (up) => Column(children: [
            Wrap(spacing: 8, children: [
              for (final s in const [0.25, 0.5, 1.0, 1.5, 2.0, 3.0, 4.0])
                ChoiceChip(
                    label: Text('${s}x'),
                    selected: c.speed == s,
                    onSelected: (_) => up(() => _setClipSpeed(c, s))),
            ]),
            _slider('Speed', c.speed, 0.25, 4,
                (v) => up(() => _setClipSpeed(c, (v * 20).round() / 20)),
                fmt: (v) => '${v.toStringAsFixed(2)}x'),
          ]));

  void _setClipSpeed(EClip clip, double speed) {
    final i = _p.clips.indexOf(clip);
    final active = _p.clipAt(_t);
    final local = _t - _p.clipStart(active);
    final source = active == i ? clip.sourceAt(local) : null;
    clip.speed = speed;
    if (i <= active) {
      _t = _p.clipStart(active) +
          (source == null ? local : clip.outputAtSource(source));
    }
    if (_scrubbing) _previewClip.value = _p.clipAt(_t);
  }

  void _volumeSheet(EClip c) => _sheet(
      'Volume',
      (up) => Column(children: [
            _slider('Volume', c.volume, 0, 2,
                (v) => up(() => c.volume = (v * 20).round() / 20),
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

  void _durationSheet(EClip c) => _sheet(
      'Photo duration',
      (up) => _slider('Duration', c.endMs / 1000, 0.5, 15,
          (v) => up(() => c.endMs = (v * 10).round() * 100),
          fmt: (v) => '${v.toStringAsFixed(1)}s'));

  void _fadeSheet(EClip c) => _sheet(
      'Fade (from / to black)',
      (up) => Column(children: [
            _slider('Fade in', c.fadeInMs / 1000, 0, 3,
                (v) => up(() => c.fadeInMs = (v * 10).round() * 100),
                fmt: (v) => '${v.toStringAsFixed(1)}s'),
            _slider('Fade out', c.fadeOutMs / 1000, 0, 3,
                (v) => up(() => c.fadeOutMs = (v * 10).round() * 100),
                fmt: (v) => '${v.toStringAsFixed(1)}s'),
          ]));

  void _filtersSheet() {
    final c = _p.clips[_curClip];
    _sheet(
        'Filters',
        (up) => Column(children: [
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
                                    color: c.filter == name
                                        ? _accent
                                        : Colors.transparent,
                                    width: 2.5),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: ColorFiltered(
                                  colorFilter: ColorFilter.matrix(
                                      flutterMatrix(filterPresets[name]!)),
                                  child: ClipThumb(clip: c),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(name == 'none' ? 'None' : name,
                                style: const TextStyle(fontSize: 11)),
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
    _sheet(
        'Adjust',
        (up) => Column(children: [
              _slider('Brightness', c.brightness, -1, 1,
                  (v) => up(() => c.brightness = v),
                  fmt: pct),
              _slider('Contrast', c.contrast, -1, 1,
                  (v) => up(() => c.contrast = v),
                  fmt: pct),
              _slider('Saturation', c.saturation, -1, 1,
                  (v) => up(() => c.saturation = v),
                  fmt: pct),
              _slider('Warmth', c.warmth, -1, 1, (v) => up(() => c.warmth = v),
                  fmt: pct),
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

  void _ratioSheet() => _sheet(
      'Canvas',
      (up) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final r in ratios.keys)
                ChoiceChip(
                    label: Text(r),
                    selected: _p.ratio == r,
                    onSelected: (_) => up(() => _p.ratio = r)),
            ]),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                    value: false,
                    label: Text('Fit (black bars)'),
                    icon: Icon(Icons.fit_screen)),
                ButtonSegment(
                    value: true,
                    label: Text('Fill (crop)'),
                    icon: Icon(Icons.crop)),
              ],
              selected: {_p.fill},
              onSelectionChanged: (s) => up(() => _p.fill = s.first),
            ),
          ]));

  void _musicVolumeSheet(EMusic m) => _sheet(
      'Music volume',
      (up) => Column(children: [
            _slider('Music', m.volume, 0, 2, (v) {
              up(() => m.volume = (v * 20).round() / 20);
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

  void _musicStartSheet(EMusic m) => _sheet(
      'Start the song from',
      (up) => _slider(
          'Start',
          m.startMs / 1000,
          0,
          math.max(0, (m.srcDurMs - 100) / 1000),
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
  const _Swatches(
      {required this.colors, required this.value, required this.onPick});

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
                  border: Border.all(
                      color: value == c ? _accent : Colors.white24,
                      width: value == c ? 3 : 1),
                ),
              ),
            ),
        ]),
      );
}

class _TextsPainter extends CustomPainter {
  final List<EText> texts;
  final EText? selected;
  final ValueNotifier<int> time;
  _TextsPainter(this.texts, this.selected, this.time) : super(repaint: time);

  @override
  void paint(Canvas canvas, Size size) {
    for (final t in texts) {
      if (time.value < t.startMs || time.value >= t.endMs) continue;
      paintText(canvas, size, t);
      if (identical(t, selected)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              textRect(t, size).inflate(4), const Radius.circular(6)),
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

/// Low-resolution cached frames during a drag. Release returns to the exact seek.
class _ScrubFrames extends StatelessWidget {
  final EClip clip;
  final int clipStart;
  final ValueNotifier<int> time;
  final Widget fallback;
  const _ScrubFrames(
      {required this.clip,
      required this.clipStart,
      required this.time,
      required this.fallback});

  @override
  Widget build(BuildContext context) => FutureBuilder<FrameStrip>(
        future: frameStrip(clip.path, clip.srcDurMs),
        builder: (_, snapshot) => ValueListenableBuilder<int>(
          valueListenable: time,
          builder: (_, t, __) {
            final frame = snapshot.data?.at(clip.sourceAt(t - clipStart)) ?? '';
            return frame.isEmpty
                ? fallback
                : Image.file(File(frame),
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.low,
                    errorBuilder: (_, __, ___) => fallback);
          },
        ),
      );
}

/// A clip on the timeline: a row of frames from the part that is used.
class _ClipStrip extends StatelessWidget {
  final EClip clip;
  final double width;
  final double visibleFrom;
  final double visibleTo;
  const _ClipStrip(
      {required this.clip,
      required this.width,
      required this.visibleFrom,
      required this.visibleTo});

  static const _tileW = 40.0;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ColoredBox(
        color: const Color(0xFF2A2A30),
        child: clip.image
            ? _tiles((_) => Image.file(File(clip.path),
                fit: BoxFit.cover, cacheWidth: 100, gaplessPlayback: true))
            : FutureBuilder<FrameStrip>(
                future: frameStrip(clip.path, clip.srcDurMs),
                builder: (context, s) {
                  final strip = s.data;
                  if (strip == null || strip.paths.isEmpty) {
                    return const Center(
                        child: Icon(Icons.movie_outlined,
                            size: 18, color: Colors.white38));
                  }
                  return _tiles((x) {
                    final src = clip.startMs +
                        ((x + _tileW / 2) / width * (clip.endMs - clip.startMs))
                            .round();
                    final f = strip.at(src);
                    return f.isEmpty
                        ? const SizedBox()
                        : Image.file(File(f),
                            fit: BoxFit.cover, gaplessPlayback: true);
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
        Positioned(
            left: i * _tileW,
            top: 0,
            bottom: 0,
            width: _tileW,
            child: tile(i * _tileW)),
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
          Text('$_pct%',
              style:
                  const TextStyle(fontSize: 32, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _pct / 100),
          const SizedBox(height: 12),
          const Text('Keep the app open until it finishes.',
              textAlign: TextAlign.center),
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
        if (q.isEmpty ||
            t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q))
          t,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],
        title: TextField(
          autofocus: false,
          decoration: const InputDecoration(
              hintText: 'Search songs', border: InputBorder.none),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: list.isEmpty
          ? const Center(
              child:
                  Text('No songs. Open the Music tab once to find your songs.'))
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final t = list[i];
                return ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text(t.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(t.artist,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(fmtMs(t.durationMs)),
                  onTap: () => Navigator.pop(context, t),
                );
              },
            ),
    );
  }
}
