import 'dart:async';
import 'recent_media.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';
import 'seek_area.dart';
import 'zoom_gesture.dart';
import 'library.dart' show player, baseName, titleOf;
import 'resume_store.dart';
import 'playback_failure.dart';
import 'video_watch_store.dart';
import 'video_bookmarks.dart';
import 'activity_profile.dart';
import 'diagnostics.dart';
import 'glass_sheet.dart';
import 'delete_flow.dart' show binPaths;
import 'app_language.dart' show tr;
import 'video_extras.dart';
import 'player_tools.dart';

part 'video_looks.dart';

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
  String? _error;        // the technical text: the log and the report only
  bool _failed = false;  // what he sees: the plain failure panel
  Timer? _deadTimer;
  final List<StreamSubscription> _subs = [];

  int _index = 0;
  bool _showControls = true;
  bool _locked = false;
  bool _landscape = true;
  bool _inSmallWindow = false; // picture-in-picture: the video alone, no controls
  bool _smallWindowOk = false; // the phone has picture-in-picture
  BoxFit _fit = BoxFit.contain;
  double _volume = 100; // the phone's media volume, 0..100
  bool _nativeVolume = true; // volume goes to the phone's media stream
  bool _dragVolume = false;
  Timer? _hideTimer;
  Timer? _toastTimer;
  String? _toast;

  Duration _dragBase = Duration.zero;
  double _dragDx = 0;
  Duration? _dragTarget;
  bool _vertRight = false;
  double _brightness = 0.5; // 0..1, the phone's own value until the first swipe
  IconData? _toastIcon;
  // Two-finger zoom: screen = picture * zoom + offset.
  final ZoomGesture _zoomState = ZoomGesture();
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
  bool _profileStarted = false;
  Timer? _profileTimer;
  String _secondary = 'no';
  double _subSize = 20;
  double _primaryY = 0.88;
  double _secondaryY = 0.12;
  Color _subColor = Colors.white;
  bool _subBackground = true;
  bool _subBold = false;
  double _subDelay = 0;
  // The newer tools (player_tools.dart).
  List<SubtitleCue> _cues = const []; // the lines of a subtitle file he loaded
  int? _abA, _abB; // the part that repeats, ms
  double _audioDelay = 0; // seconds, + means the sound comes later
  int _boost = 100; // mpv's own volume, past the phone's
  bool _autoLangDone = false; // the remembered language was tried for this video
  bool _pickedSubThisVideo = false;
  int? _classicDrag; // ms under his finger on the classic slider
  List<VideoPoint>? _chapters;
  VideoInfo? _info; // what the playing file is, for the labels and Video info

  void _log(String m) => DebugLog.add('player: $m');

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
        _log('  pos ${p.inMilliseconds}ms '
            '(dur ${_vp.state.duration.inSeconds}s, '
            'playing ${_vp.state.playing})');
      }
      _checkResumed(p);
      _guardAgainstReset(p);
    }));
    _subs.add(_vp.stream.duration.listen((d) {
      _watchSourceHasDuration = d > Duration.zero;
      _log('  duration ${d.inSeconds}s');
      _checkResumed(_vp.state.position);
    }));
    _subs.add(SmallWindow.changes.listen((inside) {
      if (mounted) setState(() => _inSmallWindow = inside);
    }));
    _subs.add(_vp.stream.completed.listen((done) {
      if (done && mounted && _ready) {
        _saveWatchProgress(completed: true);
        if (VideoPrefs.repeat) {
          // Round again from the start instead of moving on.
          _userSeek(Duration.zero);
          _vp.play();
          return;
        }
        _afterEnd();
      }
    }));
    _subs.add(_vp.stream.tracks.listen(_rememberedSubtitle));
    _subs.add(_vp.stream.error.listen((e) {
      _log('  player error: $e');
      if (mounted) _fail('$e');
    }));
    _saveTimer =
        Timer.periodic(const Duration(seconds: 3), (_) {
          _savePosition();
          _rememberWatchPosition(notify: false);
        });
    _profileTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_profileStarted && _ready && _vp.state.playing && !_vp.state.buffering) {
        activityProfile.record('Video', titleOf(widget.paths[_index]), seconds: 5);
      }
    });
    _readBrightness();
    _readVolume();
    // Follow the phone's volume buttons too, so a swipe carries on from the
    // level the phone is really at.
    _volTimer = Timer.periodic(
        const Duration(milliseconds: 800), (_) => _readVolume());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Future.wait([ResumeStore.load(), videoWatch.load(), VideoPrefs.load(), PlayerPrefs.load()]);
      if (!mounted) return;
      setState(() {
        _subSize = PlayerPrefs.subSize;
        _primaryY = PlayerPrefs.subY;
        _subColor = Color(PlayerPrefs.subColor);
        _subBackground = PlayerPrefs.subBackground;
        _subBold = PlayerPrefs.subBold;
      });
      _applySound();
      SmallWindow.supported().then((ok) {
        if (mounted) setState(() => _smallWindowOk = ok);
      });
      _openAt(widget.index, resumeAtMs: widget.resumeAtMs);
    });
    _scheduleHide();
  } 

  @override
  void dispose() {
    _log('close player at ${_vp.state.position.inSeconds}s '
        '(ready $_ready)');
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _saveTimer?.cancel();
    _profileTimer?.cancel();
    _volTimer?.cancel();
    _fallbackTimer?.cancel();
    _deadTimer?.cancel();
    _savePosition();
    _saveWatchProgress();
    _resetBrightness();
    SmallWindow.onHome(false);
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
    _profileStarted = false;
    _chapters = null;
    _info = null;
    _secondary = 'no';
    _cues = const [];
    _autoLangDone = false;
    _pickedSubThisVideo = false;
    if (_abA != null || _abB != null) _clearAb();
    if (_audioDelay != 0) {
      _audioDelay = 0;
      _mpv('audio-delay', '0');
    }
    final saved = resumeAtMs ?? ResumeStore.get(widget.paths[i]) ?? 0;
    _posLogs = 0;
    _lastPos = saved;
    _log('open "${baseName(widget.paths[i])}" saved=${saved ~/ 1000}s');
    _deadTimer?.cancel();
    setState(() {
      _index = i;
      _error = null;
      _failed = false;
      _ready = false;
    });
    // A file that is slow but healthy reports a length or a position; one that
    // reports nothing at all after twenty seconds is not going to play. The
    // check is on silence, not on speed, so a big clip is never called broken.
    _deadTimer = Timer(const Duration(seconds: 20), () {
      if (!mounted || gen != _openGen || _ready || _failed) return;
      final st = _vp.state;
      if (st.duration > Duration.zero || st.position > Duration.zero) return;
      _fail('nothing reported after 20s');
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
    await _applyDecoder();
    if (!mounted || gen != _openGen) return;
    try {
      await _vp.open(
        mk.Media(widget.paths[i], start: Duration(milliseconds: saved)),
        play: true,
      );
    } catch (e) {
      if (!mounted || gen != _openGen) return;
      _fail('$e');
      return;
    }
    if (!mounted || gen != _openGen) return;
    // Opening paused broke the start position on Android, so play right away
    // but keep the video covered (and muted, above) until it reaches the
    // saved spot.
    _vp.play();
    final native = _vp.platform;
    if (native is mk.NativePlayer) await native.setProperty('secondary-sid', 'no');
    if (!mounted || gen != _openGen) return;
    // Fallback in case the start position was not applied by the player.
    _fallbackTimer = Timer(const Duration(seconds: 3), () async {
      if (!mounted || gen != _openGen || _ready) return;
      _log('  fallback: pos ${_vp.state.position.inSeconds}s, '
          'dur ${_vp.state.duration.inSeconds}s -> seek');
      if (saved > 0 && _vp.state.duration > Duration.zero) {
        await _vp.seek(Duration(milliseconds: saved));
      }
      _fallbackTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && gen == _openGen) {
          _log('  fallback gave up at ${_vp.state.position.inSeconds}s');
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
      _flash(tr('Resumed at ${_fmt(Duration(milliseconds: _expectedStart))}'));
    }
  }

  void _markReady() {
    if (_ready || !mounted) return;
    _fallbackTimer?.cancel();
    _deadTimer?.cancel();
    _log('  ready at ${_vp.state.position.inSeconds}s');
    setState(() => _ready = true);
    _armSmallWindow();
    final version = _watchVersion;
    if (version != null && _watchSourceHasDuration && _error == null) {
      _openedForWatch = true;
      _profileStarted = true;
      activityProfile.record('Video', titleOf(widget.paths[_index]), opened: true);
      recentMedia.note(RecentMedia(
          'video', titleOf(widget.paths[_index]), '', widget.paths[_index]));
      videoWatch.played(version);
      videoWatch.remember(version, _vp.state.position.inMilliseconds.clamp(0,
        _vp.state.duration.inMilliseconds));
    }
    // The phone's own media volume does the work; the player's own gain stays
    // at full (it is only turned down to cover the jump to the saved spot).
    _vp.setVolume(_nativeVolume ? 100 : _volume);
    _vp.play();
    // The picture's size and codecs settle a moment after it starts.
    Future.delayed(const Duration(milliseconds: 700), _loadInfo);
  }

  /// Reads what the playing file is; the labels and Video info use it.
  Future<void> _loadInfo() async {
    final native = _vp.platform;
    if (native is! mk.NativePlayer || !mounted) return;
    final path = widget.paths[_index.clamp(0, widget.paths.length - 1)];
    var bytes = 0;
    try {
      bytes = await File(path).length();
    } catch (_) {}
    final generation = _openGen;
    final info = await readVideoInfo(native.getProperty, fileName: baseName(path), fileBytes: bytes);
    if (mounted && generation == _openGen) setState(() => _info = info);
  }

  void _pickLook() {
    String label(VideoLook l) => switch (l) {
          VideoLook.classic => 'Classic',
          VideoLook.capsules => 'Capsules',
          VideoLook.calm => 'Calm',
          VideoLook.cinema => 'Cinema panel',
          VideoLook.sides => 'Side rails',
        };
    _openSheet(
      'Player look',
      [
        for (final l in VideoLook.values)
          _Opt(l.name, label(l), () {
            setState(() => VideoPrefs.look = l);
            VideoPrefs.save();
          }),
      ],
      VideoPrefs.look.name,
    );
  }

  /// A file that will not play here: stop trying, and say so in plain words.
  void _fail(String detail) {
    _log('  failed: $detail');
    _fallbackTimer?.cancel();
    _deadTimer?.cancel();
    _saveTimer?.cancel();
    setState(() {
      _error = detail;
      _failed = true;
    });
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
        _log('  player jumped to 0 -> back to ${_lastPos ~/ 1000}s');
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

  /// The end of a video: on to the next one, stay, or offer to delete it.
  Future<void> _afterEnd() async {
    switch (VideoPrefs.end) {
      case VideoEnd.next:
        _next();
      case VideoEnd.stop:
        setState(() {
          _showControls = true;
          _hideTimer?.cancel();
        });
      case VideoEnd.askDelete:
        final path = widget.paths[_index];
        if (!File(path).existsSync()) {
          _next();
          return;
        }
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Delete this video?')),
            content: Text('${baseName(path)}\n\n${tr('It goes to the Recycle Bin, where it can be brought back.')}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Keep'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Delete'))),
            ],
          ),
        );
        if (!mounted) return;
        if (yes == true) {
          await binPaths(context, [path]);
          if (!mounted) return;
        }
        if (_index + 1 < widget.paths.length) {
          _next();
        } else if (yes == true) {
          Navigator.of(context).maybePop();
        }
    }
  }

  void _pickEnd() {
    final labels = {
      VideoEnd.next: tr('Play the next video'),
      VideoEnd.stop: tr('Stop'),
      VideoEnd.askDelete: tr('Ask to delete it'),
    };
    _openSheet(
      'When a video ends',
      [
        for (final e in VideoEnd.values)
          _Opt(e.name, labels[e]!, () {
            setState(() => VideoPrefs.end = e);
            VideoPrefs.save();
          }),
      ],
      VideoPrefs.end.name,
    );
  }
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
        _flash(tr('Fill'));
      } else if (_fit == BoxFit.cover) {
        _fit = BoxFit.fill;
        _flash(tr('Stretch'));
      } else {
        _fit = BoxFit.contain;
        _flash(tr('Fit'));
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
    showGlassSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr(title), style: Theme.of(ctx).textTheme.titleMedium),
            ),
            for (final o in opts)
              ListTile(
                title: Text(tr(o.label)),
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

  /// The sound: which track, the delay, the boost past 100% and night mode.
  Future<void> _pickAudio() async {
    _hideTimer?.cancel();
    final generation = _openGen;
    await showGlassSheet<void>(context: context, showDragHandle: true, isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
        void apply(VoidCallback change) {
          if (!mounted || generation != _openGen) return;
          setState(change);
          update(() {});
        }
        final current = _vp.state.track.audio.id;
        return SafeArea(child: ListView(shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Text(tr('Audio'), style: Theme.of(ctx).textTheme.titleLarge),
            for (final t in _vp.state.tracks.audio)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr(_label(t.id, t.title, t.language))),
                trailing: t.id == current ? const Icon(Icons.check) : null,
                onTap: () async {
                  await _vp.setAudioTrack(t);
                  Future.delayed(const Duration(milliseconds: 500), _loadInfo);
                  if (ctx.mounted) update(() {});
                },
              ),
            const SizedBox(height: 8),
            Text(tr('Audio delay (${_audioDelay.toStringAsFixed(2)} s)')),
            Text(tr('Move it right if the sound comes before the picture, left if after')),
            Slider(min: -3, max: 3, divisions: 120, value: _audioDelay, onChanged: (x) {
              apply(() => _audioDelay = x);
              _mpv('audio-delay', x.toStringAsFixed(2));
            }),
            Text(tr('Volume boost')),
            Wrap(spacing: 8, children: [
              for (final b in boostSteps)
                ChoiceChip(label: Text('$b%'), selected: _boost == b, onSelected: (_) {
                  apply(() => _boost = b);
                  _mpv('volume-max', '200');
                  _mpv('volume', '$b');
                }),
            ]),
            Text(tr('Past 100% the sound can crackle; it goes back to 100% next time')),
            SwitchListTile(contentPadding: EdgeInsets.zero,
              title: Text(tr('Night mode')),
              subtitle: Text(tr('Loud parts quieter and speech clearer, for late at night')),
              value: PlayerPrefs.nightMode, onChanged: (x) {
                apply(() => PlayerPrefs.nightMode = x);
                PlayerPrefs.save();
                _applySound();
              }),
          ],
        ));
      }),
    );
    if (mounted) _scheduleHide();
  }

  Future<void> _pickSubtitle() async {
    _hideTimer?.cancel();
    final generation = _openGen;
    await showGlassSheet<void>(context: context, showDragHandle: true,
      isScrollControlled: true, builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
        final available = _vp.state.tracks.subtitle;
        final primary = _vp.state.track.subtitle.id;
        final extra = available.where((t) => t.id != 'auto' && t.id != 'no' && t.id != primary);
        void apply(VoidCallback change) {
          if (!mounted || generation != _openGen) return;
          setState(change);
          update(() {});
        }
        return SafeArea(child: ListView(shrinkWrap: true, 
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Text(tr('Subtitles'), style: Theme.of(ctx).textTheme.titleLarge),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.file_open_outlined),
              title: Text(tr('Load a subtitle file')),
              subtitle: Text(tr('.srt, .vtt or .ass from the video\'s folder')),
              onTap: () async {
                await _loadSubtitleFile(ctx);
                if (ctx.mounted) update(() {});
              },
            ),
            DropdownButtonFormField<String>(
              initialValue: available.any((t) => t.id == primary) ? primary : null,
              decoration: InputDecoration(labelText: tr('Primary track')),
              items: [for (final t in available) DropdownMenuItem(value: t.id, child: Text(_label(t.id,t.title,t.language)))],
              onChanged: (id) async {
                if (id == null || generation != _openGen) return;
                if (id == _secondary || id == 'auto') await _setSecondary('no');
                final chosen = available.firstWhere((t) => t.id == id);
                await _vp.setSubtitleTrack(chosen);
                _pickedSubThisVideo = true;
                if (id != 'auto' && id != 'no') {
                  PlayerPrefs.langs.record(chosen.language ?? chosen.title);
                  PlayerPrefs.save();
                }
                if (ctx.mounted) update(() {});
              },
            ),
            DropdownButtonFormField<String>(key: ValueKey('secondary $_secondary'),
              initialValue: extra.any((t) => t.id == _secondary) ? _secondary : 'no',
              decoration: InputDecoration(labelText: tr('Second track')),
              items: [DropdownMenuItem(value: 'no', child: Text(tr('Off'))),
                for (final t in extra) DropdownMenuItem(value: t.id, child: Text(_label(t.id,t.title,t.language)))],
              onChanged: (id) async {
                if (id == null || generation != _openGen) return;
                await _setSecondary(id);
                if (ctx.mounted) update(() {});
              },
            ),
            const SizedBox(height: 12),
            Text(tr('Text size (${_subSize.round()})')),
            Slider(min: 12, max: 42, value: _subSize, onChanged: (x) => apply(() => _subSize = x)),
            Text(tr('Primary vertical position')),
            Slider(min: 0.08, max: 0.91, value: _primaryY, onChanged: (x) => apply(() => _primaryY = x)),
            if (_secondary != 'no') ...[
              Text(tr('Second track vertical position')),
              Slider(min: 0.08, max: 0.91, value: _secondaryY, onChanged: (x) => apply(() => _secondaryY = x)),
            ],
            Text(tr('Subtitle delay (${_subDelay.toStringAsFixed(1)} s)')),
            Slider(min: -5, max: 5, divisions: 100, value: _subDelay, onChanged: (x) {
              apply(() => _subDelay = x);
              final native = _vp.platform;
              if (native is mk.NativePlayer) {
                native.setProperty('sub-delay', x.toStringAsFixed(1));
                native.setProperty('secondary-sub-delay', x.toStringAsFixed(1));
              }
            }),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Dark background')),
              value: _subBackground, onChanged: (x) => apply(() => _subBackground = x)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Bold text')),
              value: _subBold, onChanged: (x) => apply(() => _subBold = x)),
            Wrap(spacing: 8, children: [
              for (final (label,color) in [('White',Colors.white),('Yellow',Colors.yellowAccent),('Cyan',Colors.cyanAccent)])
                ChoiceChip(label: Text(tr(label)), selected: _subColor == color, onSelected: (_) => apply(() => _subColor = color)),
            ]),
            SwitchListTile(contentPadding: EdgeInsets.zero,
              title: Text(tr('Start new videos in the language I pick most')),
              subtitle: Text(_autoLangLine()),
              value: PlayerPrefs.autoSubLang, onChanged: (x) {
                apply(() => PlayerPrefs.autoSubLang = x);
                PlayerPrefs.save();
              }),
            const SizedBox(height: 8),
            Text(tr('These style controls apply to text subtitles. Image-based tracks may not display.')),
            Text(tr('Tip: while the controls are up, drag a subtitle line to move it.')),
          ],
        ));
      }),
    );
    _saveSubtitleLook();
    if (mounted) _scheduleHide();
  }

  Future<void> _setSecondary(String id) async {
    final native = _vp.platform;
    if (native is! mk.NativePlayer) return;
    await native.setProperty('secondary-sid', id);
    if (mounted) setState(() => _secondary = id);
  }

  /// The subtitles. While the controls are up, the first line can be
  /// dragged up or down to where he wants it, and stays there.
  Widget _captions() => Positioned.fill(child: LayoutBuilder(builder: (context, box) => StreamBuilder<List<String>>(
    stream: _vp.stream.subtitle, initialData: _vp.state.subtitle,
    builder: (context, snapshot) {
      final values = snapshot.data ?? const <String>[];
      final movable = _showControls && !_locked;
      Widget text(int index) => DecoratedBox(
          decoration: BoxDecoration(color: _subBackground ? const Color(0xC8000000) : Colors.transparent,
            borderRadius: BorderRadius.circular(4)),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), child: Text(values[index].trim(),
            textAlign: TextAlign.center, style: TextStyle(fontSize: _subSize, color: _subColor,
              fontWeight: _subBold ? FontWeight.bold : FontWeight.normal,
              shadows: const [Shadow(color: Colors.black, blurRadius: 4, offset: Offset(1, 1))]),
          )),
        );
      Widget line(int index, double fraction) => Align(alignment: Alignment(0, fraction * 2 - 1),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 22), child: index == 0 && movable
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => _hideTimer?.cancel(),
              onVerticalDragUpdate: (d) {
                if (box.maxHeight <= 0) return;
                setState(() => _primaryY = (_primaryY + d.delta.dy / box.maxHeight).clamp(0.08, 0.91));
              },
              onVerticalDragEnd: (_) {
                _saveSubtitleLook();
                _scheduleHide();
              },
              child: text(index))
          : IgnorePointer(child: text(index))));
      final separation = (fractionClamp(_subSize / 200, 0.10, 0.25));
      var secondary = _secondaryY;
      if ((secondary - _primaryY).abs() < separation) {
        secondary = _primaryY >= 0.5 ? _primaryY - separation : _primaryY + separation;
      }
      return Stack(fit: StackFit.expand, children: [
        if (values.isNotEmpty && values.first.trim().isNotEmpty) line(0, _primaryY),
        if (_secondary != 'no' && values.length > 1 && values[1].trim().isNotEmpty) line(1, secondary),
      ]);
    },
  )));

  void _saveSubtitleLook() {
    PlayerPrefs.subSize = _subSize;
    PlayerPrefs.subY = _primaryY;
    PlayerPrefs.subColor = _subColor.toARGB32();
    PlayerPrefs.subBackground = _subBackground;
    PlayerPrefs.subBold = _subBold;
    PlayerPrefs.save();
  }

  // ---------------------------------------------------- the newer tools

  void _mpv(String name, String value) {
    final native = _vp.platform;
    if (native is mk.NativePlayer) native.setProperty(name, value);
  }

  /// Night mode and the boost, as he left them.
  void _applySound() {
    _mpv('volume-max', '200');
    _mpv('af', PlayerPrefs.nightMode ? nightFilter : '');
  }

  /// The language he picks most, when he asked for it and this video has it.
  void _rememberedSubtitle(mk.Tracks tracks) {
    if (!PlayerPrefs.autoSubLang || _autoLangDone || _pickedSubThisVideo) return;
    final want = PlayerPrefs.langs.preferred();
    if (want == null) return;
    final real = tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    if (real.isEmpty) return;
    _autoLangDone = true;
    final now = _vp.state.track.subtitle;
    if (langCode(now.language ?? now.title) == want) return;
    for (final t in real) {
      if (langCode(t.language ?? t.title) == want) {
        _vp.setSubtitleTrack(t);
        _flash(tr('Subtitles in the language you pick most'), icon: Icons.subtitles);
        return;
      }
    }
  }

  String _autoLangLine() {
    final want = PlayerPrefs.langs.preferred();
    return want == null
        ? tr('Pick the same language a few times and it is remembered')
        : tr('Remembered: ${want.toUpperCase()}');
  }

  /// The A-B button: the first press marks the start, the second the end
  /// and the part repeats, the third lets it go.
  void _abTap() {
    final ms = _vp.state.position.inMilliseconds;
    switch (abNext(_abA, _abB)) {
      case AbStep.setA:
        setState(() => _abA = ms);
        _flash(tr('Start marked: ${_fmt(Duration(milliseconds: ms))}'), icon: Icons.repeat_one);
      case AbStep.setB:
        if (ms <= _abA! + 500) {
          _flash(tr('The end must come after the start'));
          return;
        }
        setState(() => _abB = ms);
        _mpv('ab-loop-a', (_abA! / 1000).toStringAsFixed(3));
        _mpv('ab-loop-b', (ms / 1000).toStringAsFixed(3));
        _flash(tr('Repeating this part'), icon: Icons.repeat);
      case AbStep.clear:
        _clearAb();
        _flash(tr('Stopped repeating the part'), icon: Icons.repeat);
    }
  }

  void _clearAb() {
    _mpv('ab-loop-a', 'no');
    _mpv('ab-loop-b', 'no');
    if (mounted) setState(() { _abA = null; _abB = null; }); else { _abA = null; _abB = null; }
  }

  String get _abLabel => switch (abNext(_abA, _abB)) {
        AbStep.setA => 'Repeat a part: mark the start',
        AbStep.setB => 'Repeat a part: mark the end',
        AbStep.clear => 'Stop repeating the part',
      };

  double fractionClamp(double n, double low, double high) => n.clamp(low, high);

  Future<List<VideoPoint>> _nativeChapters() async {
    final native = _vp.platform;
    if (native is! mk.NativePlayer) return [];
    final n = (int.tryParse(await native.getProperty('chapter-list/count')) ?? 0).clamp(0, 500);
    final points = <VideoPoint>[];
    for (var i = 0; i < n; i++) {
      final time = double.tryParse(await native.getProperty('chapter-list/$i/time'));
      final title = await native.getProperty('chapter-list/$i/title');
      if (time != null && time.isFinite && time >= 0) points.add((name: title.isEmpty ? 'Chapter ${i+1}' : title, ms: (time*1000).round()));
    }
    return points;
  }

  String get _bookmarkKey => _watchVersion == null ? widget.paths[_index]
      : '${widget.paths[_index]}\u0000${_watchVersion!.modified}';

  Future<void> _showPoints() async {
    _hideTimer?.cancel();
    final generation = _openGen;
    await videoBookmarks.load();
    final key = _bookmarkKey;
    final chapters = _chapters ?? await _nativeChapters();
    if (!mounted || generation != _openGen) return;
    _chapters = chapters;
    await showGlassSheet<void>(context: context, showDragHandle: true, isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
        ListTile point(VideoPoint p, {bool user = false}) => ListTile(
          leading: Icon(user ? Icons.bookmark : Icons.list_alt), title: Text(p.name),
          subtitle: Text(_fmt(Duration(milliseconds: p.ms))),
          trailing: user ? IconButton(icon: const Icon(Icons.delete_outline), tooltip: tr('Remove bookmark'),
            onPressed: () { videoBookmarks.remove(key,p); update(() {}); }) : null,
          onTap: () { if (generation == _openGen) _userSeek(Duration(milliseconds: p.ms)); Navigator.pop(ctx); },
        );
        return SafeArea(child: ListView(shrinkWrap: true, children: [
          ListTile(title: Text(tr('Chapters & bookmarks'))),
          ListTile(leading: const Icon(Icons.bookmark_add_outlined), title: Text(tr('Bookmark current position')),
            onTap: () async {
              final ms = _vp.state.position.inMilliseconds;
              final title = await showDialog<String>(context: ctx, builder: (context) => _BookmarkNameDialog(ms: ms));
              if (!ctx.mounted || title == null || generation != _openGen) return;
              videoBookmarks.add(key, (name: title, ms: ms)); update(() {});
            }),
          ListTile(title: Text(tr('Chapters'))),
          if (chapters.isEmpty) ListTile(title: Text(tr('This video has no embedded chapters.'))),
          for (final p in chapters) point(p),
          ListTile(title: Text(tr('Saved bookmarks'))),
          if (videoBookmarks.of(key).isEmpty) ListTile(title: Text(tr('No bookmarks yet.'))),
          for (final p in videoBookmarks.of(key)) point(p, user: true),
        ]));
      }));
    if (mounted) _scheduleHide();
  }

  // ---------------------------------------------------- small window, frames

  (int, int) _shape() {
    final w = _vp.state.width ?? 16, h = _vp.state.height ?? 9;
    return w > 0 && h > 0 ? (w, h) : (16, 9);
  }

  void _armSmallWindow() {
    if (!VideoPrefs.smallWindowOnHome) return;
    final (w, h) = _shape();
    SmallWindow.onHome(true, width: w, height: h);
  }

  Future<void> _enterSmallWindow() async {
    final (w, h) = _shape();
    setState(() => _showControls = false);
    if (!await SmallWindow.enter(w, h) && mounted) {
      _flash(tr("This phone can't show a small window"));
    }
  }

  void _toggleSmallWindowOnHome() {
    VideoPrefs.smallWindowOnHome = !VideoPrefs.smallWindowOnHome;
    VideoPrefs.save();
    if (VideoPrefs.smallWindowOnHome) {
      _armSmallWindow();
      _flash(tr('Home now keeps the video in a small window'));
    } else {
      SmallWindow.onHome(false);
      _flash(tr('Small window on Home is off'));
    }
  }

  String? _defaultHwdec; // the player's own setting, read once, for Auto

  Future<void> _applyDecoder() async {
    final native = _vp.platform;
    if (native is! mk.NativePlayer) return;
    try {
      _defaultHwdec ??= await native.getProperty('hwdec');
      final want = hwdecFor(VideoPrefs.decoder) ?? _defaultHwdec;
      if (want != null && want.isNotEmpty) await native.setProperty('hwdec', want);
    } catch (e) {
      _log('  decoder not set: $e');
    }
  }

  void _pickDecoder() {
    String label(VideoDecoder d) => switch (d) {
          VideoDecoder.auto => tr('Automatic (recommended)'),
          VideoDecoder.hardware => tr('Hardware'),
          VideoDecoder.software => tr('Software (for videos that stutter or show wrong colours)'),
        };
    _openSheet(
      'Decoder',
      [
        for (final d in VideoDecoder.values)
          _Opt(d.name, label(d), () async {
            VideoPrefs.decoder = d;
            VideoPrefs.save();
            await _applyDecoder();
            if (mounted) _flash(tr('Decoder: ') + label(d));
          }),
      ],
      VideoPrefs.decoder.name,
    );
  }

  void _toggleRepeat() {
    setState(() => VideoPrefs.repeat = !VideoPrefs.repeat);
    VideoPrefs.save();
    _flash(VideoPrefs.repeat ? tr('Repeat this video: on') : tr('Repeat this video: off'),
        icon: VideoPrefs.repeat ? Icons.repeat_one_rounded : Icons.repeat_rounded);
  }

  Future<void> _saveFrame() async {
    final path = widget.paths[_index];
    final at = _vp.state.position;
    try {
      final bytes = await _vp.screenshot(format: 'image/jpeg');
      if (bytes == null || bytes.isEmpty) throw 'no picture';
      await Directory(videoFramesFolder).create(recursive: true);
      final out = '$videoFramesFolder/${frameFileName(path, at)}';
      await File(out).writeAsBytes(bytes, flush: true);
      await const MethodChannel('allinone/convert')
          .invokeMethod('mediaScan', {'paths': [out]})
          .catchError((_) => null);
      if (mounted) _flash(tr('Frame saved to Pictures'), icon: Icons.photo_camera_outlined);
    } catch (e) {
      _log('  frame not saved: $e');
      if (mounted) _flash(tr("Couldn't save this frame"));
    }
  }

  Future<void> _loadSubtitleFile(BuildContext sheet) async {
    final files = subtitleFilesNear(widget.paths[_index]);
    final generation = _openGen;
    final picked = await showGlassSheet<String>(
      context: sheet,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(tr('Subtitle files in this folder'),
                style: Theme.of(ctx).textTheme.titleMedium),
          ),
          if (files.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(tr('Put the .srt file next to the video, in the same folder.')),
            ),
          for (final f in files)
            ListTile(
              leading: const Icon(Icons.closed_caption_outlined),
              title: Text(f.substring(f.lastIndexOf('/') + 1)),
              onTap: () => Navigator.of(ctx).pop(f),
            ),
        ]),
      ),
    );
    if (picked == null || !mounted || generation != _openGen) return;
    try {
      await _vp.setSubtitleTrack(mk.SubtitleTrack.uri(picked,
          title: picked.substring(picked.lastIndexOf('/') + 1)));
      _flash(tr('Subtitles loaded'), icon: Icons.subtitles);
      try {
        final cues = parseSubtitles(await File(picked).readAsString(), picked);
        if (mounted && generation == _openGen) setState(() => _cues = cues);
      } catch (_) {/* Marks are a bonus: the subtitles play without them. */}
    } catch (e) {
      _log('  subtitle file failed: $e');
      _flash(tr("Couldn't read this subtitle file"));
    }
  }

  void _pickSpeed() {
    const speeds = videoSpeeds;
    _openSheet(
      'Speed',
      [
        for (final s in speeds)
          _Opt('$s', '${s}x', () => _vp.setRate(s)),
      ],
      '${_vp.state.rate}',
    );
  }

  // ---------------------------------------------------- pinch to zoom

  void _fingerDown(PointerDownEvent e) {
    if (_locked) return;
    _zoomState.down(e.pointer, e.localPosition.dx, e.localPosition.dy);
    if (_zoomState.fingers.length > 1) {
      // A second finger cancels whatever drag was running.
      _dragTarget = null;
      _dragVolume = false;
    }
  }

  void _fingerMove(PointerMoveEvent e, Size size) {
    if (!_zoomState.fingers.contains(e.pointer)) return;
    final zoom = _zoomState.zoom;
    final x = _zoomState.offsetX;
    final y = _zoomState.offsetY;
    _zoomState.move(e.pointer, e.localPosition.dx, e.localPosition.dy, size.width, size.height);
    if (zoom == _zoomState.zoom && x == _zoomState.offsetX && y == _zoomState.offsetY) return;
    setState(() {});
  }

  void _fingerUp(int pointer) {
    _zoomState.up(pointer);
    if (_zoomState.fingers.isNotEmpty) return;
    // No zoom readout: the picture is the feedback. Only a pinch that never
    // happened still needs putting back.
    if (_zoomState.zoom <= 1.01 &&
        (_zoomState.zoom != 1 || _zoomState.offsetX != 0 || _zoomState.offsetY != 0)) {
      setState(_zoomState.reset);
    }
  }

  void _resetZoom() {
    if (_zoomState.zoom == 1 && _zoomState.offsetX == 0 && _zoomState.offsetY == 0) return;
    setState(_zoomState.reset);
  }

  @override
  Widget build(BuildContext context) {
    if (_inSmallWindow) {
      // The small window has room for the picture only.
      return ColoredBox(
        color: Colors.black,
        child: Video(
          controller: _controller,
          controls: NoVideoControls,
          subtitleViewConfiguration: const SubtitleViewConfiguration(visible: false),
          fit: BoxFit.contain,
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          return Stack(
            children: [
              Positioned.fill(
                child: Transform(
                  alignment: Alignment.topLeft,
                  transform: Matrix4.identity()
                    ..translateByDouble(_zoomState.offsetX, _zoomState.offsetY, 0, 1)
                    ..scaleByDouble(_zoomState.zoom, _zoomState.zoom, 1, 1),
                  child: Video(
                    controller: _controller,
                    controls: NoVideoControls,
                    subtitleViewConfiguration:
                        const SubtitleViewConfiguration(visible: false),
                    fit: _fit,
                  ),
                ),
              ),
              // Cover the video while it is being moved to the saved spot.
              if (!_ready && !_failed)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
              Positioned.fill(
                child: Listener(
                  onPointerDown: _fingerDown,
                  onPointerMove: (e) => _fingerMove(e, Size(w, h)),
                  onPointerUp: (e) => _fingerUp(e.pointer),
                  onPointerCancel: (e) => _fingerUp(e.pointer),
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
                  onDoubleTap: _locked
                      ? null
                      : () {
                          if (playerDoubleTapAction(zoomed: _zoomState.zoom > 1.01) ==
                              PlayerDoubleTap.resetZoom) {
                            _resetZoom();
                            return;
                          }
                          final wasPlaying = _vp.state.playing;
                          _vp.playOrPause();
                          // Pausing is easy to miss on a still frame: bring the
                          // bar up so the pause shows.
                          if (wasPlaying) {
                            setState(() => _showControls = true);
                            _hideTimer?.cancel();
                          }
                        },
                  onHorizontalDragStart: _locked
                      ? null
                      : (_) {
                          if (!_zoomState.dragAllowed) return;
                          _dragBase = _vp.state.position;
                          _dragDx = 0;
                          _dragTarget = _dragBase;
                        },
                  onHorizontalDragUpdate: _locked
                      ? null
                      : (d) {
                          if (!_zoomState.dragAllowed) return;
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
                          if (!_zoomState.dragAllowed) {
                            _dragTarget = null;
                            return;
                          }
                          final t = _dragTarget;
                          if (t != null) _userSeek(t);
                          setState(() => _dragTarget = null);
                        },
                  onVerticalDragStart: _locked
                      ? null
                      : (d) {
                          if (!_zoomState.dragAllowed) return;
                          _vertRight = d.localPosition.dx > w / 2;
                          _dragVolume = _vertRight;
                        },
                  onVerticalDragUpdate: _locked
                      ? null
                      : (d) {
                          if (!_zoomState.dragAllowed) return;
                          if (_vertRight) {
                            _volume = (_volume - d.delta.dy / h * 120)
                                .clamp(0.0, 100.0)
                                .toDouble();
                            _setVolume(_volume);
                            _flash(tr('Volume ${_volume.round()}%'),
                                icon: Icons.volume_up_rounded);
                          } else {
                            // Left half: screen brightness, same feel as the
                            // volume swipe on the right.
                            _brightness = (_brightness - d.delta.dy / h * 1.2)
                                .clamp(0.02, 1.0)
                                .toDouble();
                            _setBrightness(_brightness);
                            _flash(tr('Brightness ${(_brightness * 100).round()}%'),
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
              // Above the finger surface, so a subtitle line can be dragged;
              // everywhere else touches pass straight through.
              _captions(),
                            if (_failed)
                Positioned.fill(
                  child: PlaybackFailure(
                    title: titleOf(widget.paths[_index]),
                    canNext: _index + 1 < widget.paths.length,
                    onRetry: () => _openAt(_index),
                    onNext: _next,
                    onClose: () => Navigator.of(context).maybePop(),
                  ),
                ),
              if (_showControls)
                _locked ? _lockOverlay() : _lookOverlay(),
              // The Report button lives above the video and outside the
              // controls that fade: it stays drawn and tappable the whole time
              // the player is open, and its tap never reaches the surface.
              Positioned(
                top: 0,
                right: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6, right: 6),
                    child: Material(
                      color: Colors.black26,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: ReportAction(color: Colors.white, size: 22),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }


  /// The ⋮ menu, the same in every look.
  Widget _moreMenu() => GlassMenuButton<String>(
      tooltip: tr('More'),
      icon: const Icon(Icons.more_vert, color: Colors.white),
      onSelected: (v) {
        switch (v) {
          case 'subs':
            _pickSubtitle();
          case 'points':
            _showPoints();
          case 'ab':
            _abTap();
          case 'audio':
            _pickAudio();
          case 'speed':
            _pickSpeed();
          case 'window':
            _enterSmallWindow();
          case 'windowHome':
            _toggleSmallWindowOnHome();
          case 'repeat':
            _toggleRepeat();
          case 'decoder':
            _pickDecoder();
          case 'end':
            _pickEnd();
          case 'frame':
            _saveFrame();
          case 'fit':
            _cycleFit();
          case 'rotate':
            _rotate();
          case 'lock':
            _lockControls();
          case 'look':
            _pickLook();
          case 'info':
            _showInfo();
          case 'badges':
            setState(() => VideoPrefs.badges = !VideoPrefs.badges);
            VideoPrefs.save();
        }
      },
      // Only what is left now: the four that moved to the bar are
      // gone from here rather than duplicated.
      itemBuilder: (_) => [
        PopupMenuItem(
            value: 'ab',
            child: ListTile(
                leading: const Icon(Icons.repeat_one_rounded),
                title: Text(tr(_abLabel)))),
        PopupMenuItem(
            value: 'info',
            child: ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: Text(tr('Video info')))),
        PopupMenuItem(
            value: 'look',
            child: ListTile(
                leading: const Icon(Icons.style_outlined),
                title: Text(tr('Player look')))),
        if (VideoPrefs.look != VideoLook.classic) ...[
          PopupMenuItem(
              value: 'badges',
              child: ListTile(
                  leading: const Icon(Icons.label_outline_rounded),
                  title: Text(tr('Quality labels')),
                  trailing: VideoPrefs.badges ? const Icon(Icons.check) : null)),
        ],
        PopupMenuItem(
            value: 'points',
            child: ListTile(
                leading: Icon(Icons.bookmarks_outlined),
                title: Text(tr('Chapters & bookmarks')))),
        PopupMenuItem(
            value: 'audio',
            child: ListTile(
                leading: Icon(Icons.audiotrack),
                title: Text(tr('Audio track')))),
        PopupMenuItem(
            value: 'speed',
            child: ListTile(
                leading: Icon(Icons.speed),
                title: Text(tr('Playback speed')))),
        PopupMenuItem(
            value: 'repeat',
            child: ListTile(
                leading: Icon(VideoPrefs.repeat
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded),
                title: Text(tr('Repeat this video')),
                trailing: VideoPrefs.repeat ? const Icon(Icons.check) : null)),
        PopupMenuItem(
            value: 'end',
            child: ListTile(
                leading: const Icon(Icons.last_page_rounded),
                title: Text(tr('When a video ends')))),
        PopupMenuItem(
            value: 'decoder',
            child: ListTile(
                leading: const Icon(Icons.memory_rounded),
                title: Text(tr('Decoder')))),
        PopupMenuItem(
            value: 'frame',
            child: ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(tr('Save this frame')))),
        if (_smallWindowOk) ...[
          PopupMenuItem(
              value: 'window',
              child: ListTile(
                  leading: const Icon(Icons.picture_in_picture_alt_rounded),
                  title: Text(tr('Small window')))),
          PopupMenuItem(
              value: 'windowHome',
              child: ListTile(
                  leading: const Icon(Icons.home_outlined),
                  title: Text(tr('Small window on Home')),
                  trailing: VideoPrefs.smallWindowOnHome
                      ? const Icon(Icons.check)
                      : null)),
        ],
      ],
    );

  /// Locking from the bar and from the menu must do the same thing.
  void _lockControls() {
    setState(() {
      _locked = true;
      _showControls = true;
      _scheduleHide();
    });
  }

  /// A bar icon sized to fit beside the title on a narrow phone.
  Widget _barIcon(IconData icon, String tooltip, VoidCallback onPressed) =>
      IconButton(
        icon: Icon(icon, color: Colors.white, size: 26),
        tooltip: tr(tooltip),
        onPressed: onPressed,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 38, height: 38),
      );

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
            // Right padding leaves the Report button its corner.
            padding: const EdgeInsets.fromLTRB(4, 8, 44, 24),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back, color: white, size: 30),
                  tooltip: tr('Back'),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                // The four icons and the menu need their room. On a narrow
                // portrait bar there is nothing left for a filename worth
                // reading, so it steps aside instead of showing two letters.
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) => box.maxWidth < 70
                        ? const SizedBox.shrink()
                        : Text(
                            titleOf(title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: white, fontSize: 16),
                          ),
                  ),
                ),
                // The four he uses most, on the bar itself, in his order from
                // the left: lock, rotate, fit, subtitles.
                _barIcon(Icons.lock_outline, 'Lock the controls', _lockControls),
                _barIcon(Icons.screen_rotation, 'Rotate', _rotate),
                _barIcon(Icons.aspect_ratio, 'Fit to screen', _cycleFit),
                _barIcon(Icons.subtitles, 'Subtitles', _pickSubtitle),
                _moreMenu(),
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
                              child: LayoutBuilder(builder: (context, box) {
                                final said = _classicDrag == null ? null : cueAt(_cues, _classicDrag!);
                                // The slider's own track starts and ends 24 in from its edges.
                                const inset = 24.0;
                                final track = (box.maxWidth - inset * 2).clamp(1.0, double.infinity);
                                return Stack(clipBehavior: Clip.none, children: [
                                  Positioned(left: inset, right: inset, top: 0, bottom: 0,
                                    child: IgnorePointer(child: CustomPaint(painter: _ClassicMarks(SeekMarks(
                                        total: dur.inMilliseconds, cues: _cues, abA: _abA, abB: _abB))))),
                                  Slider(
                                    value: value,
                                    max: maxMs,
                                    onChangeStart: (v) => setState(() => _classicDrag = v.round()),
                                    onChangeEnd: (_) => setState(() => _classicDrag = null),
                                    onChanged: dur.inMilliseconds > 0
                                        ? (v) {
                                            _scheduleHide();
                                            if (_classicDrag != null) _classicDrag = v.round();
                                            _userSeek(Duration(milliseconds: v.round()));
                                          }
                                        : null,
                                  ),
                                  if (said != null)
                                    seekBubble(said.text, inset + track * (_classicDrag! / maxMs), box.maxWidth),
                                ]);
                              }),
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

class _BookmarkNameDialog extends StatefulWidget {
  final int ms;
  const _BookmarkNameDialog({required this.ms});
  @override
  State<_BookmarkNameDialog> createState() => _BookmarkNameDialogState();
}
class _BookmarkNameDialogState extends State<_BookmarkNameDialog> {
  late final TextEditingController _name = TextEditingController(text: 'Bookmark at ${_fmt(Duration(milliseconds: widget.ms))}');
  @override
  void dispose() { _name.dispose(); super.dispose(); }
  void _save() { final name = _name.text.trim(); if (name.isNotEmpty) Navigator.pop(context,name); }
  @override
  Widget build(BuildContext context) => AlertDialog(title: Text(tr('Name bookmark')),
    content: TextField(controller: _name, autofocus: true, maxLength: 80, onSubmitted: (_) => _save()),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
      FilledButton(onPressed: _save, child: Text(tr('Save')))]);
}

/// What a double tap does. A zoomed picture resets; everywhere else the
/// double tap pauses and plays. A single tap only shows and hides the bar.
enum PlayerDoubleTap { resetZoom, togglePlayback }

PlayerDoubleTap playerDoubleTapAction({required bool zoomed}) =>
    zoomed ? PlayerDoubleTap.resetZoom : PlayerDoubleTap.togglePlayback;

/// The classic look's slider keeps its own drawing; the marks go under it.
class _ClassicMarks extends CustomPainter {
  final SeekMarks marks;
  _ClassicMarks(this.marks);

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    marks.paintBand(canvas, size.width, y, 4, Colors.white);
    marks.paintLines(canvas, size.width, y + 7);
  }

  @override
  bool shouldRepaint(_ClassicMarks old) => !old.marks.same(marks);
}
