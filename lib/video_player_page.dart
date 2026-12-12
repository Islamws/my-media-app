import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';
import 'library.dart' show player, baseName, titleOf;
import 'resume_store.dart';
import 'video_watch_store.dart';

String _fmt(Duration d) {
  final h = d.inHours;
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
}

// The phone's screen brightness for the video player's left-side swipe. It
// sets the brightness of this app's window only, so the phone's own setting
// is untouched and comes back when the player closes.
const _device = MethodChannel('allinone/audio');

class _Opt {
  final String id;
  final String label;
  final VoidCallback onPick;
  const _Opt(this.id, this.label, this.onPick);
}

class VideoPlayerPage extends StatefulWidget {
  final List<String> paths;
  final int index;
  final List<VideoVersion>? watchVersions;
  final int? resumeAtMs;
  const VideoPlayerPage({super.key, required this.paths, required this.index, this.watchVersions, this.resumeAtMs});

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  final mk.Player _vp = mk.Player();
    late final VideoController _controller;
  String? _error;
  final List<StreamSubscription> _subs = [];

  int _index = 0;
  bool _showControls = true;
  bool _locked = false;
  bool _landscape = true;
  BoxFit _fit = BoxFit.contain;
  double _volume = 100; // the phone's media volume, 0..100
  bool _nativeVolume = true; // volume goes to the phone's media stream
  bool _dragVolume = false;
  Timer? _hideTimer;
  Timer? _toastTimer;
  String? _toast;

  double _tapX = 0;
  Duration _dragBase = Duration.zero;
  double _dragDx = 0;
  Duration? _dragTarget;
  bool _vertRight = false;
  double _brightness = 0.5; // 0..1, the phone's own value until the first swipe
  IconData? _toastIcon;
    double _prevRate = 1.0;
    Timer? _saveTimer;
  Timer? _volTimer;
  bool _ready = false;
  int _expectedStart = 0;
  bool _preciseResume = false;
  int _openGen = 0;
  VideoVersion? _watchVersion;
  bool _openedForWatch = false;
  bool _watchSourceHasDuration = false;
  int _posLogs = 0;
  int _lastPos = 0; // last good position (ms), used to undo surprise resets
  DateTime _lastUserSeek = DateTime(2000);
  DateTime _lastGuardSeek = DateTime(2000);
  Timer? _fallbackTimer;

    @override
  void initState() {
    super.initState();
    _index = widget.index;
    _controller = VideoController(_vp);
    player.pause(); // stop the music player
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _subs.add(_vp.stream.position.listen((p) {
      if (!_ready && _posLogs < 6) {
        _posLogs++;
        DebugLog.add('  pos ${p.inMilliseconds}ms '
            '(dur ${_vp.state.duration.inSeconds}s, '
            'playing ${_vp.state.playing})');
      }
      _checkResumed(p);
      _guardAgainstReset(p);
    }));
    _subs.add(_vp.stream.duration.listen((d) {
      _watchSourceHasDuration = d > Duration.zero;
      DebugLog.add('  duration ${d.inSeconds}s');
      _checkResumed(_vp.state.position);
    }));
    _subs.add(_vp.stream.completed.listen((done) {
      if (done && mounted && _ready) {
        _saveWatchProgress(completed: true);
        _next();
      }
    }));
    _subs.add(_vp.stream.error.listen((e) {
      DebugLog.add('  player error: $e');
      if (mounted) setState(() => _error = '$e');
    }));
    _saveTimer =
        Timer.periodic(const Duration(seconds: 3), (_) {
          _savePosition();
          _rememberWatchPosition(notify: false);
        });
    _readBrightness();
    _readVolume();
    // Follow the phone's volume buttons too, so a swipe carries on from the
    // level the phone is really at.
    _volTimer = Timer.periodic(
        const Duration(milliseconds: 800), (_) => _readVolume());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Future.wait([ResumeStore.load(), videoWatch.load()]);
      if (!mounted) return;
      _openAt(widget.index, resumeAtMs: widget.resumeAtMs);
    });
    _scheduleHide();
  } 

  @override
  void dispose() {
    DebugLog.add('close player at ${_vp.state.position.inSeconds}s '
        '(ready $_ready)');
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _saveTimer?.cancel();
    _volTimer?.cancel();
    _fallbackTimer?.cancel();
    _savePosition();
    _saveWatchProgress();
    _resetBrightness();
    for (final s in _subs) {
      s.cancel();
    }
    _vp.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }
  // Each video is opened on its own (not as an mpv playlist). With a
  // playlist, mpv briefly loads the first file before jumping to the chosen
  // one, which mixed up which video a saved position belonged to.
  Future<void> _openAt(int i, {int? resumeAtMs}) async {
    if (i < 0 || i >= widget.paths.length) return;
    _savePosition();
    _saveWatchProgress();
    final gen = ++_openGen;
    _watchVersion = widget.watchVersions?[i];
    _openedForWatch = false;
    _watchSourceHasDuration = false;
    final saved = resumeAtMs ?? ResumeStore.get(widget.paths[i]) ?? 0;
    _posLogs = 0;
    _lastPos = saved;
    DebugLog.add('open "${baseName(widget.paths[i])}" saved=${saved ~/ 1000}s');
    setState(() {
      _index = i;
      _error = null;
      _ready = false;
    });
    _expectedStart = saved;
    _preciseResume = resumeAtMs != null;
    _fallbackTimer?.cancel();
    if (_watchVersion == null) {
      try {
        final file = await File(widget.paths[i]).stat();
        if (!mounted || gen != _openGen) return;
        if (file.type == FileSystemEntityType.file) {
          _watchVersion = (path: widget.paths[i], size: file.size,
              modified: file.modified.millisecondsSinceEpoch);
        }
      } on FileSystemException { /* Some routes can play non-file media. */ }
    }
    if (!mounted || gen != _openGen) return;
    await _vp.setVolume(0); // unmuted again in _markReady()
    if (!mounted || gen != _openGen) return;
    final platform = _vp.platform;
    if (_preciseResume && platform is mk.NativePlayer) {
      await platform.setProperty('hr-seek', 'yes');
    }
    if (!mounted || gen != _openGen) return;
    await _vp.open(
      mk.Media(widget.paths[i], start: Duration(milliseconds: saved)),
      play: true,
    );
    if (!mounted || gen != _openGen) return;
    // Opening paused broke the start position on Android, so play right away
    // but keep the video covered (and muted, above) until it reaches the
    // saved spot.
    _vp.play();
    // Fallback in case the start position was not applied by the player.
    _fallbackTimer = Timer(const Duration(seconds: 3), () async {
      if (!mounted || gen != _openGen || _ready) return;
      DebugLog.add('  fallback: pos ${_vp.state.position.inSeconds}s, '
          'dur ${_vp.state.duration.inSeconds}s -> seek');
      if (saved > 0 && _vp.state.duration > Duration.zero) {
        await _vp.seek(Duration(milliseconds: saved));
      }
      _fallbackTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && gen == _openGen) {
          DebugLog.add('  fallback gave up at ${_vp.state.position.inSeconds}s');
          _markReady();
        }
      });
    });
  }

  // Saving starts only once playback has really reached the expected start,
  // so the 0:00 shown while a file loads never overwrites the saved spot.
  void _checkResumed(Duration pos) {
    if (_ready || !mounted) return;
    if (!_watchSourceHasDuration || _vp.state.duration <= Duration.zero) return;
    final tolerance = _preciseResume ? 250 : 5000;
    if ((pos.inMilliseconds - _expectedStart).abs() > tolerance) return;
    _markReady();
    if (_expectedStart > 0) {
      _flash('Resumed at ${_fmt(Duration(milliseconds: _expectedStart))}');
    }
  }

  void _markReady() {
    if (_ready || !mounted) return;
    _fallbackTimer?.cancel();
    DebugLog.add('  ready at ${_vp.state.position.inSeconds}s');
    setState(() => _ready = true);
    final version = _watchVersion;
    if (version != null && _watchSourceHasDuration && _error == null) {
      _openedForWatch = true;
      videoWatch.played(version);
      videoWatch.remember(version, _vp.state.position.inMilliseconds.clamp(0,
        _vp.state.duration.inMilliseconds));
    }
    // The phone's own media volume does the work; the player's own gain stays
    // at full (it is only turned down to cover the jump to the saved spot).
    _vp.setVolume(_nativeVolume ? 100 : _volume);
    _vp.play();
  }

  // On Android, media_kit_video seeks the player to 0:00 every time it
  // (re)creates the video surface: shortly after a video starts, and again on
  // rotation. That threw resumed videos back to the beginning. When the
  // position suddenly drops to ~0 without the user asking, jump back.
  void _guardAgainstReset(Duration p) {
    if (!_ready) return;
    final ms = p.inMilliseconds;
    final userSeeked =
        DateTime.now().difference(_lastUserSeek).inMilliseconds < 1500;
    if (ms < 1500 && _lastPos > 5000 && !userSeeked) {
      final now = DateTime.now();
      if (now.difference(_lastGuardSeek).inMilliseconds > 700) {
        _lastGuardSeek = now;
        DebugLog.add('  player jumped to 0 -> back to ${_lastPos ~/ 1000}s');
        _vp.seek(Duration(milliseconds: _lastPos));
      }
      return;
    }
    _lastPos = ms;
  }

  void _userSeek(Duration t) {
    _lastUserSeek = DateTime.now();
    _lastPos = t.inMilliseconds;
    _vp.seek(t);
  }

  void _next() => _openAt(_index + 1);
  void _prev() => _openAt(_index - 1);

  void _savePosition() {
    if (!_ready || _index >= widget.paths.length) return;
    ResumeStore.put(
        widget.paths[_index], _vp.state.position, _vp.state.duration);
  }
  void _saveWatchProgress({bool completed = false}) {
    final version = _watchVersion;
    final duration = _vp.state.duration.inMilliseconds;
    if (!_openedForWatch || version == null || duration <= 0) return;
    final position = _lastPos.clamp(0, duration);
    _rememberWatchPosition(completed: completed);
    if (completed || _vp.state.completed) {
      videoWatch.played(version, percent: 100);
    } else {
      videoWatch.played(version, percent: (100 * position / duration).round());
    }
  }

  void _rememberWatchPosition({bool completed = false, bool notify = true}) {
    final version = _watchVersion;
    final duration = _vp.state.duration.inMilliseconds;
    if (!_openedForWatch || version == null || duration <= 0) return;
    final position = _lastPos.clamp(0, duration);
    videoWatch.remember(version, position, notify: notify,
      completed: completed || _vp.state.completed || position >= duration);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showControls = false);
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  void _flash(String text, {IconData? icon}) {
    _toastTimer?.cancel();
    setState(() {
      _toast = text;
      _toastIcon = icon;
    });
    _toastTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(() {
          _toast = null;
          _toastIcon = null;
        });
      }
    });
  }

  // Screen brightness for the left side of the video. The value belongs to
  // this app's window only; resetBrightness gives the screen back to the
  // phone's own setting when the player closes.
  Future<void> _readBrightness() async {
    try {
      final v = await _device.invokeMethod<double>('getBrightness');
      if (v != null) _brightness = v.clamp(0.02, 1.0).toDouble();
    } catch (_) {}
  }

  Future<void> _setBrightness(double v) async {
    try {
      await _device.invokeMethod('setBrightness', {'value': v});
    } catch (_) {}
  }

  Future<void> _resetBrightness() async {
    try {
      await _device.invokeMethod('resetBrightness');
    } catch (_) {}
  }

  // ---- volume: the phone's media stream, not the app's own gain ----
  // Changing only media_kit's gain made the readout say 100% while the phone
  // stayed quiet. This is the same route the music player's volume bar uses.
  Future<void> _readVolume() async {
    if (!_nativeVolume) return;
    try {
      final v = await _device.invokeMethod<double>('getVolume');
      if (v == null || !mounted || _dragVolume) return;
      final pct = (v * 100).clamp(0.0, 100.0).toDouble();
      if ((pct - _volume).abs() > 1) setState(() => _volume = pct);
    } catch (_) {}
  }

  Future<void> _setVolume(double pct) async {
    if (_nativeVolume) {
      try {
        await _device.invokeMethod('setVolume', {'value': pct / 100});
        return;
      } on MissingPluginException {
        _nativeVolume = false;
      } catch (_) {}
    }
    _vp.setVolume(pct);
  }

  void _seekBy(int seconds) {
    var t = _vp.state.position + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    final d = _vp.state.duration;
    if (d > Duration.zero && t > d) t = d;
    _userSeek(t);
    _flash(seconds > 0 ? '+${seconds}s' : '${seconds}s');
  }

  void _cycleFit() {
    setState(() {
      if (_fit == BoxFit.contain) {
        _fit = BoxFit.cover;
        _flash('Fill');
      } else if (_fit == BoxFit.cover) {
        _fit = BoxFit.fill;
        _flash('Stretch');
      } else {
        _fit = BoxFit.contain;
        _flash('Fit');
      }
    });
  }

  void _rotate() {
    _landscape = !_landscape;
    SystemChrome.setPreferredOrientations(_landscape
        ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : [DeviceOrientation.portraitUp]);
  }

  String _label(String id, String? title, String? lang) {
    if (id == 'auto') return 'Auto';
    if (id == 'no') return 'Off';
    final parts = [lang, title].where((s) => s != null && s.isNotEmpty).toList();
    return parts.isEmpty ? 'Track $id' : parts.join(' - ');
  }

  void _openSheet(String title, List<_Opt> opts, String? currentId) {
    _hideTimer?.cancel();
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(title, style: Theme.of(ctx).textTheme.titleMedium),
            ),
            for (final o in opts)
              ListTile(
                title: Text(o.label),
                trailing: o.id == currentId ? const Icon(Icons.check) : null,
                onTap: () {
                  o.onPick();
                  Navigator.of(ctx).pop();
                },
              ),
          ],
        ),
      ),
    ).whenComplete(_scheduleHide);
  }

  void _pickAudio() {
    _openSheet(
      'Audio track',
      [
        for (final t in _vp.state.tracks.audio)
          _Opt(t.id, _label(t.id, t.title, t.language),
              () => _vp.setAudioTrack(t)),
      ],
      _vp.state.track.audio.id,
    );
  }

  void _pickSubtitle() {
    _openSheet(
      'Subtitles',
      [
        for (final t in _vp.state.tracks.subtitle)
          _Opt(t.id, _label(t.id, t.title, t.language),
              () => _vp.setSubtitleTrack(t)),
      ],
      _vp.state.track.subtitle.id,
    );
  }

  void _pickSpeed() {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    _openSheet(
      'Speed',
      [
        for (final s in speeds)
          _Opt('$s', '${s}x', () => _vp.setRate(s)),
      ],
      '${_vp.state.rate}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          return Stack(
            children: [
              Positioned.fill(
                child: Video(
                  controller: _controller,
                  controls: NoVideoControls,
                  fit: _fit,
                ),
              ),
              // Cover the video while it is being moved to the saved spot.
              if (!_ready && _error == null)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleControls,
                                    onLongPressStart: _locked
                      ? null
                      : (_) {
                          _prevRate = _vp.state.rate;
                          _vp.setRate(2.0);
                          _toastTimer?.cancel();
                          setState(() => _toast = '2x');
                        },
                  onLongPressEnd: _locked
                      ? null
                      : (_) {
                          _vp.setRate(_prevRate);
                          setState(() => _toast = null);
                        },
                  onDoubleTapDown: (d) => _tapX = d.localPosition.dx,
                  onDoubleTap: _locked
                      ? null
                      : () {
                          if (_tapX < w / 3) {
                            _seekBy(-10);
                          } else if (_tapX > 2 * w / 3) {
                            _seekBy(10);
                          } else {
                            _vp.playOrPause();
                          }
                        },
                  onHorizontalDragStart: _locked
                      ? null
                      : (_) {
                          _dragBase = _vp.state.position;
                          _dragDx = 0;
                          _dragTarget = _dragBase;
                        },
                  onHorizontalDragUpdate: _locked
                      ? null
                      : (d) {
                          final dur = _vp.state.duration;
                          if (dur <= Duration.zero) return;
                          _dragDx += d.delta.dx;
                          var t = _dragBase +
                              Duration(seconds: (_dragDx / w * 120).round());
                          if (t < Duration.zero) t = Duration.zero;
                          if (t > dur) t = dur;
                          setState(() => _dragTarget = t);
                        },
                  onHorizontalDragEnd: _locked
                      ? null
                      : (_) {
                          final t = _dragTarget;
                          if (t != null) _userSeek(t);
                          setState(() => _dragTarget = null);
                        },
                  onVerticalDragStart: _locked
                      ? null
                      : (d) {
                          _vertRight = d.localPosition.dx > w / 2;
                          _dragVolume = _vertRight;
                        },
                  onVerticalDragUpdate: _locked
                      ? null
                      : (d) {
                          if (_vertRight) {
                            _volume = (_volume - d.delta.dy / h * 120)
                                .clamp(0.0, 100.0)
                                .toDouble();
                            _setVolume(_volume);
                            _flash('Volume ${_volume.round()}%',
                                icon: Icons.volume_up_rounded);
                          } else {
                            // Left half: screen brightness, same feel as the
                            // volume swipe on the right.
                            _brightness = (_brightness - d.delta.dy / h * 1.2)
                                .clamp(0.02, 1.0)
                                .toDouble();
                            _setBrightness(_brightness);
                            _flash('Brightness ${(_brightness * 100).round()}%',
                                icon: _brightness < 0.34
                                    ? Icons.brightness_low_rounded
                                    : (_brightness < 0.67
                                        ? Icons.brightness_medium_rounded
                                        : Icons.brightness_high_rounded));
                          }
                        },
                  onVerticalDragEnd: _locked
                      ? null
                      : (_) => _dragVolume = false,
                  onVerticalDragCancel:
                      _locked ? null : () => _dragVolume = false,
                ),
              ),
              if (_dragTarget != null || _toast != null)
                Center(
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: _dragTarget != null
                          ? Text(
                              _fmt(_dragTarget!),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 28),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_toastIcon != null) ...[
                                  Icon(_toastIcon,
                                      color: Colors.white, size: 26),
                                  const SizedBox(width: 10),
                                ],
                                Text(
                                  _toast!,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 28),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
                            if (_error != null)
                Center(
                  child: Container(
                    margin: const EdgeInsets.all(24),
                    padding: const EdgeInsets.all(12),
                    color: Colors.black87,
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              if (_showControls)
                _locked ? _lockOverlay() : _controlsOverlay(),
            ],
          );
        },
      ),
    );
  }

  Widget _lockOverlay() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: IconButton.filledTonal(
          icon: const Icon(Icons.lock),
          onPressed: () {
            setState(() => _locked = false);
            _scheduleHide();
          },
        ),
      ),
    );
  }

  Widget _controlsOverlay() {
    const white = Colors.white;
    final title = baseName(widget.paths[_index.clamp(0, widget.paths.length - 1)]);
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black87, Colors.transparent],
              ),
            ),
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back, color: white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: Text(
                    titleOf(title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: white, fontSize: 16),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.subtitles, color: white),
                  onPressed: _pickSubtitle,
                ),
                IconButton(
                  icon: const Icon(Icons.audiotrack, color: white),
                  onPressed: _pickAudio,
                ),
                IconButton(
                  icon: const Icon(Icons.speed, color: white),
                  onPressed: _pickSpeed,
                ),
                IconButton(
                  icon: const Icon(Icons.aspect_ratio, color: white),
                  onPressed: _cycleFit,
                ),
                IconButton(
                  icon: const Icon(Icons.screen_rotation, color: white),
                  onPressed: _rotate,
                ),
                IconButton(
                  icon: const Icon(Icons.lock_open, color: white),
                  onPressed: () => setState(() {
                    _locked = true;
                    _showControls = true;
                    _scheduleHide();
                  }),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.black87, Colors.transparent],
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                StreamBuilder<Duration>(
                  stream: _vp.stream.duration,
                  initialData: _vp.state.duration,
                  builder: (context, ds) {
                    final dur = ds.data ?? Duration.zero;
                    return StreamBuilder<Duration>(
                      stream: _vp.stream.position,
                      initialData: _vp.state.position,
                      builder: (context, ps) {
                        final pos = ps.data ?? Duration.zero;
                        final maxMs =
                            dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
                        final value = pos.inMilliseconds
                            .toDouble()
                            .clamp(0.0, maxMs)
                            .toDouble();
                        return Row(
                          children: [
                            Text(_fmt(pos), style: const TextStyle(color: white)),
                            Expanded(
                              child: Slider(
                                value: value,
                                max: maxMs,
                                onChanged: dur.inMilliseconds > 0
                                    ? (v) {
                                        _scheduleHide();
                                        _userSeek(Duration(milliseconds: v.round()));
                                      }
                                    : null,
                              ),
                            ),
                            Text(_fmt(dur), style: const TextStyle(color: white)),
                          ],
                        );
                      },
                    );
                  },
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                                          StreamBuilder<double>(
                        stream: _vp.stream.rate,
                        initialData: _vp.state.rate,
                        builder: (context, s) => TextButton(
                          onPressed: _pickSpeed,
                          child: Text(
                            '${s.data ?? 1.0}x',
                            style: const TextStyle(color: white),
                          ),
                        ),
                      ),
                    IconButton(
                      iconSize: 32,
                      icon: const Icon(Icons.skip_previous, color: white),
                      onPressed: _prev,
                    ),
                    IconButton(
                      iconSize: 32,
                      icon: const Icon(Icons.replay_10, color: white),
                      onPressed: () => _seekBy(-10),
                    ),
                    StreamBuilder<bool>(
                      stream: _vp.stream.playing,
                      initialData: _vp.state.playing,
                      builder: (context, s) => IconButton(
                        iconSize: 48,
                        icon: Icon(
                          (s.data ?? false) ? Icons.pause_circle : Icons.play_circle,
                          color: white,
                        ),
                        onPressed: _vp.playOrPause,
                      ),
                    ),
                    IconButton(
                      iconSize: 32,
                      icon: const Icon(Icons.forward_10, color: white),
                      onPressed: () => _seekBy(10),
                    ),
                    IconButton(
                      iconSize: 32,
                      icon: const Icon(Icons.skip_next, color: white),
                      onPressed: _next,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
