import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';

import 'library.dart' show baseName, player, titleOf;
import 'recent_media.dart';
import 'resume_store.dart' show DebugLog, ResumeStore;
import 'video_player_page.dart';
import 'playback_failure.dart';
import 'video_watch_store.dart';
import 'app_language.dart' show tr;

/// Plays one video with nothing on top of it. It exists so a folder of videos
/// can be browsed the way short-video apps are: one video filling the screen,
/// a swipe up or down for the next or the previous one, and a tap to open the
/// full player for the video that is playing.
///
/// The player is behind an interface so the feed's own behaviour (which video
/// opens, what a swipe does, what a tap does) can be tested without a real
/// video decoder.
abstract class FeedPlayer {
  Widget view();

  /// Completes once the video surface really exists and a file can be shown
  /// on it.
  Future<void> ready();
  Future<void> open(String path, {Duration start});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Stream<void> get completed;
  bool get isPlaying;
  Duration get position;
  Duration get duration;
  void dispose();
}

/// The real thing: one mpv player, looping the file it is given.
class MediaKitFeedPlayer implements FeedPlayer {
  final mk.Player _p = mk.Player();
  late final VideoController controller;

  // The video surface has to exist before a file is opened. media_kit creates
  // the platform surface one frame after the controller is made, so the
  // controller is built here, the moment the feed is created, and the feed
  // only opens a file in a later frame. Opening first is what left the peek's
  // video and this feed with a black rectangle while the full player, which
  // does wait a frame, played fine.
  MediaKitFeedPlayer() {
    controller = VideoController(_p);
  }

  /// Built exactly the way the full player builds its own surface: that one
  /// is known to work on his phone, so nothing here is different for its own
  /// sake.
  @override
  Widget view() => Video(
        controller: controller,
        controls: NoVideoControls,
        subtitleViewConfiguration:
            const SubtitleViewConfiguration(visible: false),
        fit: BoxFit.contain,
      );

  @override
  Future<void> ready() => controller.platform.future;

  @override
  Future<void> open(String path, {Duration start = Duration.zero}) =>
      _p.open(mk.Media(path, start: start), play: true);

  @override
  Future<void> play() => _p.play();

  @override
  Future<void> pause() => _p.pause();

  @override
  Future<void> seek(Duration position) => _p.seek(position);

  @override
  Stream<void> get completed => _p.stream.completed;

  @override
  bool get isPlaying => _p.state.playing;

  @override
  Duration get position => _p.state.position;

  @override
  Duration get duration => _p.state.duration;

  @override
  void dispose() => _p.dispose();
}

class VideoFeedPage extends StatefulWidget {
  final List<String> paths;
  final int index;
  final List<VideoVersion>? watchVersions;
  final FeedPlayer Function()? playerFactory;

  /// A still for the videos either side of the one playing, so a swipe shows
  /// the next video's own picture instead of a black page.
  final Widget Function(BuildContext context, int index)? cover;

  /// Used by tests in place of pushing the full player.
  final void Function(int index)? onOpenPlayer;

  const VideoFeedPage({
    super.key,
    required this.paths,
    required this.index,
    this.watchVersions,
    this.playerFactory,
    this.cover,
    this.onOpenPlayer,
  });

  @override
  State<VideoFeedPage> createState() => _VideoFeedPageState();
}

class _VideoFeedPageState extends State<VideoFeedPage> {
  late final FeedPlayer _player =
      (widget.playerFactory ?? MediaKitFeedPlayer.new)();
  late final PageController _pages = PageController(
      initialPage: widget.index.clamp(0, widget.paths.length - 1));
  late int _index = widget.index.clamp(0, widget.paths.length - 1);
  VideoVersion? _version;
  // This video really reported something: a length or a position, or it is
  // playing. Until then the page shows that it is loading.
  bool _opened = false;
  // Pages that said they would not open here. He can swipe past them or use
  // the button; nothing changes screen under him.
  final Set<int> _failed = {};
  int _openGen = 0;
  Timer? _saveTimer;
  Timer? _watchdog;
  Timer? _playCheck;
  StreamSubscription? _done;

  @override
  void initState() {
    super.initState();
    // Touch the player here so its video surface is created in this frame,
    // before the file is opened in the frame callback below.
    _player;
    try {
      player.pause(); // the music player does not play under a video
    } catch (_) {
      // Nothing is playing, or no player exists yet.
    }
    _saveTimer = Timer.periodic(const Duration(seconds: 3), (_) => _save());
    _done = _player.completed.listen((_) {
      if (!mounted) return;
      if (_index + 1 < widget.paths.length) {
        _pages.nextPage(
            duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      } else {
        _player.seek(Duration.zero);
        _player.play();
      }
    });
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // The first video plays at once; where he stopped watching is picked up a
    // moment later. Nothing on disk is allowed to hold up a tap.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _start(_index);
      _pickUpWhereHeLeftOff();
    });
  }

  @override
  void dispose() {
    _log('close at ${_player.position.inMilliseconds}ms');
    _save();
    _saveTimer?.cancel();
    _watchdog?.cancel();
    _playCheck?.cancel();
    _done?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _player.dispose();
    _pages.dispose();
    super.dispose();
  }

  /// A play asked for while a file is still loading is often dropped, which
  /// leaves the first frame drawn and nothing moving. This keeps asking, on a
  /// short leash, until the player says it is running.
  void _keepPlaying(int gen) {
    _playCheck?.cancel();
    var tries = 0;
    _playCheck = Timer.periodic(const Duration(milliseconds: 400), (t) async {
      if (!mounted || gen != _openGen) {
        t.cancel();
        return;
      }
      if (_player.isPlaying) {
        if (!_opened && mounted) setState(() => _opened = true);
        t.cancel();
        return;
      }
      if (_player.duration > Duration.zero && !_opened && mounted) {
        setState(() => _opened = true);
      }
      if (_player.duration > Duration.zero) await _player.play();
      if (++tries >= 10) t.cancel();
    });
  }

  /// Reads the saved positions and watch marks, then jumps to the spot he
  /// stopped at if this video was already part-watched.
  Future<void> _pickUpWhereHeLeftOff() async {
    final gen = _openGen;
    try {
      await Future.wait([ResumeStore.load(), videoWatch.load()]);
    } catch (_) {
      // Either store being unreadable must not stop a video playing.
      return;
    }
    if (!mounted || gen != _openGen) return;
    final saved = ResumeStore.get(widget.paths[_index]) ?? 0;
    if (saved < 2000) return;
    if (_player.position > const Duration(seconds: 2)) return; // already going
    await _player.seek(Duration(milliseconds: saved));
  }

  void _log(String m) => DebugLog.add('feed: $m');

  VideoVersion? _versionAt(int i) {
    final list = widget.watchVersions;
    if (list == null || i < 0 || i >= list.length) return null;
    return list[i];
  }

  Future<void> _start(int i) async {
    if (i < 0 || i >= widget.paths.length) return;
    _save();
    final gen = ++_openGen;
    final path = widget.paths[i];
    final saved = ResumeStore.get(path) ?? 0;
    setState(() {
      _index = i;
      _opened = false;
      _version = _versionAt(i);
    });
    _log('open ${baseName(path)} saved=${saved}ms');
    _failed.remove(i);
    // Nothing is opened until the surface is there to show it.
    try {
      await _player.ready();
    } catch (_) {
      // The surface never came up; the watchdog below hands it to the player.
    }
    if (!mounted || gen != _openGen) return;
    try {
      await _player.open(path, start: Duration(milliseconds: saved));
    } catch (e) {
      if (!mounted || gen != _openGen) return;
      _failPage(gen, i, '$e');
      return;
    }
    if (!mounted || gen != _openGen) return;
    try {
      await _player.play();
    } catch (e) {
      if (!mounted || gen != _openGen) return;
      _failPage(gen, i, '$e');
      return;
    }
    if (!mounted || gen != _openGen) return;
    _keepPlaying(gen);
    // A file that is slow but healthy reports a length or a position; one
    // that reports nothing at all after twelve seconds will not open here. The
    // check is on silence, not on speed, so a big clip is never called broken,
    // and nothing is opened over the top of a swipe he is in the middle of.
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 12), () {
      if (!mounted || gen != _openGen) return;
      if (_player.duration > Duration.zero ||
          _player.position > Duration.zero ||
          _player.isPlaying) {
        // Slow, but it is there: stop calling it loading and let it play.
        if (!_opened && mounted) setState(() => _opened = true);
        return;
      }
      _failPage(gen, i, 'nothing reported after 12s');
    });
    if (!mounted || gen != _openGen) return;
    if (_player.duration > Duration.zero || _player.isPlaying) {
      setState(() => _opened = true);
    }
    _log('opened playing=${_player.isPlaying} dur=${_player.duration.inMilliseconds}ms');
    final version = _version;
    if (version != null) {
      try {
        videoWatch.played(version);
        recentMedia
            .note(RecentMedia('video', titleOf(baseName(path)), '', path));
      } catch (_) {
        // Bookkeeping only.
      }
    }
  }

  /// Marks this page as one that would not open, in the feed, without taking
  /// him to another screen.
  void _failPage(int gen, int i, String detail) {
    if (!mounted || gen != _openGen) return;
    _log('failed ${baseName(widget.paths[i])}: $detail');
    _watchdog?.cancel();
    _playCheck?.cancel();
    setState(() => _failed.add(i));
  }

  /// Moves past a file that would not open.
  void _skip() {
    if (_index + 1 < widget.paths.length) {
      _pages.nextPage(
          duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  /// Keeps the grid's watched ring and "carry on watching" banner honest for
  /// videos watched here rather than in the player.
  void _save() {
    final version = _version;
    final duration = _player.duration.inMilliseconds;
    if (!_opened || version == null || duration <= 0) return;
    final position = _player.position.inMilliseconds.clamp(0, duration);
    try {
      videoWatch.remember(version, position, completed: position >= duration);
      videoWatch.played(version, percent: (100 * position / duration).round());
    } catch (_) {
      // Bookkeeping only.
    }
  }

  Future<void> _openPlayer() async {
    final index = _index;
    _watchdog?.cancel();
    if (widget.onOpenPlayer != null) {
      widget.onOpenPlayer!(index);
      return;
    }
    await _player.pause();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => VideoPlayerPage(
        paths: widget.paths,
        index: index,
        watchVersions: widget.watchVersions,
      ),
    ));
    if (!mounted) return;
    // Back from the player: carry on from wherever it left off.
    _start(index);
  }

  Widget _still(BuildContext context, int i) {
    final custom = widget.cover?.call(context, i);
    if (custom != null) return custom;
    return ColoredBox(
      color: Colors.transparent,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.movie_outlined, color: Colors.white24, size: 56),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                titleOf(baseName(widget.paths[i])),
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 15),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.paths.length;
    // The video sits at its own shape on the app's own background, the way the
    // long-press card did. Black bands above and below a landscape clip read as
    // a broken page, not as a player.
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            scrollDirection: Axis.vertical,
            itemCount: total,
            onPageChanged: _start,
            itemBuilder: (context, i) {
              final active = i == _index;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: active ? _openPlayer : null,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (active) _player.view() else _still(context, i),
                    if (!active) const ColoredBox(color: Colors.black45),
                    if (active && _failed.contains(i))
                      FeedPlaybackFailure(
                        title: titleOf(widget.paths[i]),
                        onSkip: _skip,
                      )
                    else if (active && !_opened)
                      const ColoredBox(
                        color: Colors.black45,
                        child: Center(
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black54, Colors.transparent],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      tooltip: tr('Back'),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: Text(
                        titleOf(baseName(widget.paths[_index])),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 15),
                      ),
                    ),
                    if (total > 1)
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: Text(
                          '${_index + 1} / $total',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Colors.black54, Colors.transparent],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
                  child: Text(
                    total > 1
                        ? 'Tap to open the player · swipe for the next one'
                        : 'Tap to open the player',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
