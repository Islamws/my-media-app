import 'diagnostics.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'app_look.dart';
import 'background_play.dart';
import 'cover_picker.dart';
import 'library.dart';
import 'music_sheets.dart';
import 'nav_bar.dart' show GlassPill;
import 'now_playing_art.dart';
import 'sleep_timer.dart';
import 'glass_sheet.dart';

/// Opens Now Playing sliding up from the bottom. Swipe it down to close.
Future<void> openNowPlaying(BuildContext context) =>
    Navigator.of(context).push(swipeDownRoute(const NowPlayingPage(),
        onSwipeUp: _showFolderSongs));

/// A page that slides up from the bottom and closes by swiping it down.
PageRouteBuilder<void> swipeDownRoute(Widget page,
    {Future<void> Function(BuildContext)? onSwipeUp}) {
  return PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (context, _, __) => _SwipeToClose(onSwipeUp: onSwipeUp, child: page),
    transitionsBuilder: (context, anim, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero)
          .chain(CurveTween(curve: Curves.easeOutCubic))
          .animate(anim),
      child: child,
    ),
  );
}

/// Follows the finger when the page is dragged down; let go far enough (or
/// flick) and it closes, otherwise it springs back.
class _SwipeToClose extends StatefulWidget {
  final Widget child;
  final Future<void> Function(BuildContext)? onSwipeUp;
  const _SwipeToClose({required this.child, this.onSwipeUp});

  @override
  State<_SwipeToClose> createState() => _SwipeToCloseState();
}

class _SwipeToCloseState extends State<_SwipeToClose> with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))
    ..addListener(() => setState(() => _dy = _from * (1 - Curves.easeOut.transform(_back.value))));
  double _dy = 0;
  double _from = 0;
  bool _closing = false;
  bool _showingOverlay = false;
  double _netDrag = 0;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails d) {
    if (_closing) return;
    _netDrag += d.delta.dy;
    _back.stop();
    setState(() => _dy = (_dy + d.delta.dy).clamp(0.0, double.infinity));
  }

  void _end(DragEndDetails d) {
    if (_closing) return;
    final h = MediaQuery.sizeOf(context).height;
    final v = d.primaryVelocity ?? 0;
    if (_dy > h * 0.22 || v > 800) {
      _closing = true;
      Navigator.of(context).pop();
    } else {
      _resetDrag();
      final callback = widget.onSwipeUp;
      if (callback != null && !_showingOverlay &&
          (_netDrag < -55 || (_netDrag < -10 && v < -650))) {
        _showingOverlay = true;
        unawaited(Future<void>.sync(() => callback(context))
            .whenComplete(() => _showingOverlay = false));
      }
    }
  }

  void _resetDrag() {
    _from = _dy;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final t = (_dy / h).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (_) => _netDrag = 0,
      onVerticalDragUpdate: _update,
      onVerticalDragCancel: _resetDrag,
      onVerticalDragEnd: _end,
      child: Transform.translate(
        offset: Offset(0, _dy),
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(top: Radius.circular(t > 0 ? 28 : 0)),
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: AppBackground(child: widget.child),
          ),
        ),
      ),
    );
  }
}

Future<void> _showFolderSongs(BuildContext context) async {
  final current = player.sequenceState?.currentSource?.tag;
  if (current is! MediaItem || !current.id.startsWith('/')) return;
  String parent(String path) => path.substring(0, path.lastIndexOf('/'));
  final directory = parent(current.id);
  final songs = <String, Track>{
    for (final track in musicLibrary.tracks)
      if (track.path.contains('/') && parent(track.path) == directory)
        track.path: track,
  };
  // A file opened from another app may not be indexed in the library.
  songs.putIfAbsent(current.id, () => musicLibrary.trackFor(current.id));
  final ordered = songs.values.toList()
    ..sort(compareFolderSongs);
  await showGlassSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x35000000),
    elevation: 0,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.70,
      minChildSize: 0.25,
      maxChildSize: 0.92,
      builder: (_, controller) => GlassPill(
        radius: 0,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: SafeArea(
        top: false,
        child: CustomScrollView(
          controller: controller,
          slivers: [
            SliverToBoxAdapter(
              child: InkWell(
                onTap: () => Navigator.of(sheet).pop(),
                child: Tooltip(
                  message: 'Close folder songs',
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Center(child: Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: Theme.of(sheet).colorScheme.onSurfaceVariant,
                      ),
                    )),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(child: ListTile(
              title: Text(baseName(directory), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${ordered.length} ${ordered.length == 1 ? 'song' : 'songs'}'),
            )),
            SliverList.builder(
              itemCount: ordered.length,
              itemBuilder: (_, index) {
                final track = ordered[index];
                return ListTile(
                  selected: current.id == track.path,
                  leading: Text('${index + 1}'),
                  title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: track.artist.isEmpty ? null : Text(track.artist,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: current.id == track.path ? const Icon(Icons.equalizer) : null,
                  onTap: () async {
                    Navigator.of(sheet).pop();
                    try {
                      await playQueue(ordered, index);
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text("Couldn't play this song")));
                      }
                    }
                  },
                );
              },
            ),
          ],
        ),
      ),
      ),
    ),
  );
}

String _fmt(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

class NowPlayingPage extends StatelessWidget {
    const NowPlayingPage({super.key}); 

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        // One colour from top to bottom: the bar sits on the same background as
        // the rest of the screen instead of reading as a separate band.
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Now playing'),
        actions: [
const ReportAction(),
          IconButton(
            icon: const Icon(Icons.queue_music),
            tooltip: 'Queue',
            onPressed: () => showQueueSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.lyrics_outlined),
            tooltip: 'Lyrics',
            onPressed: () => showLyricsSheet(context),
          ),
          ListenableBuilder(
            listenable: sleepTimer,
            builder: (context, _) => IconButton(
              icon: Icon(sleepTimer.active
                  ? Icons.bedtime
                  : Icons.bedtime_outlined),
              tooltip: 'Sleep timer',
              onPressed: () => showSleepSheet(context),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          children: [
            const _NotificationWarning(),
            // Equal room above and below so the cover sits in the middle.
            const Spacer(),
            const _Art(),
            const SizedBox(height: 20),
            StreamBuilder<SequenceState?>(
              stream: player.sequenceStateStream,
              initialData: player.sequenceState,
              builder: (context, snap) {
                final tag = snap.data?.currentSource?.tag;
                final title = tag is MediaItem ? tag.title : '';
                final artist = tag is MediaItem ? (tag.artist ?? '') : '';
                return Column(
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                    ),
                    if (artist.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant
                                    .withValues(alpha: 0.95),
                              ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            StreamBuilder<SequenceState?>(
              stream: player.sequenceStateStream,
              initialData: player.sequenceState,
              builder: (context, seqSnap) {
                final tag = seqSnap.data?.currentSource?.tag;
                if (tag is MediaItem && isLiveItem(tag)) {
                  return const _LiveLine();
                }
                return StreamBuilder<Duration>(
              stream: player.positionStream,
              builder: (context, ps) {
                final total = player.duration ?? Duration.zero;
                final pos = ps.data ?? Duration.zero;
                final known = total.inMilliseconds > 0;
                final maxMs = known ? total.inMilliseconds.toDouble() : 1.0;
                final value =
                    pos.inMilliseconds.toDouble().clamp(0.0, maxMs).toDouble();
                return Column(
                  children: [
                    Slider(
                      value: value,
                      max: maxMs,
                      onChanged: known
                          ? (v) => player.seek(Duration(milliseconds: v.round()))
                          : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_fmt(pos),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant)),
                          Text(known ? _fmt(total) : '',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ],
                );
              },
                );
              },
            ),
            const VolumeBar(),
            // About half a centimetre more air above the transport, so the row
            // sits lower without moving anything else.
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                StreamBuilder<bool>(
                  stream: player.shuffleModeEnabledStream,
                  builder: (context, s) {
                    final on = s.data ?? false;
                    return IconButton(
                      icon: Icon(Icons.shuffle,
                          color: on ? scheme.primary : null),
                      onPressed: () async {
                        if (!on) await player.shuffle();
                        await player.setShuffleModeEnabled(!on);
                      },
                    );
                  },
                ),
                const _SkipButton(forward: false),
                StreamBuilder<PlayerState>(
                  stream: player.playerStateStream,
                  builder: (context, st) {
                    final playing = st.data?.playing ?? false;
                    return IconButton.filled(
                      iconSize: 42,
                      padding: const EdgeInsets.all(18),
                      icon: Icon(playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded),
                      onPressed: playing ? player.pause : player.play,
                    );
                  },
                ),
                const _SkipButton(forward: true),
                StreamBuilder<LoopMode>(
                  stream: player.loopModeStream,
                  builder: (context, s) {
                    final mode = s.data ?? LoopMode.off;
                    return IconButton(
                      icon: Icon(
                        mode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
                        color: mode == LoopMode.off ? null : scheme.primary,
                      ),
                      onPressed: () => player.setLoopMode(
                        mode == LoopMode.off
                            ? LoopMode.all
                            : mode == LoopMode.all
                                ? LoopMode.one
                                : LoopMode.off,
                      ),
                    );
                  },
                ),
              ],
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

/// The song's cover, big. Tap it to add or change the cover.
class _Art extends StatelessWidget {
  const _Art();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, snap) {
        final tag = snap.data?.currentSource?.tag;
        final media = tag is MediaItem ? tag : null;
        final id = media?.id;
        final stream = isStreamItem(media);
        return ListenableBuilder(
          listenable: musicLibrary,
          builder: (context, _) {
            final t = (id == null || stream) ? null : musicLibrary.trackFor(id);
            return ArtworkPanel(
              media: media,
              track: t,
              onTapCover: t == null ? null : () => changeCover(context, t),
            );
          },
        );
      },
    );
  }
}

const _audio = MethodChannel('allinone/audio');

/// A slider for the phone's media volume (same as the volume buttons).
class VolumeBar extends StatefulWidget {
  const VolumeBar({super.key});

  @override
  State<VolumeBar> createState() => _VolumeBarState();
}

class _VolumeBarState extends State<VolumeBar> {
  double _v = 0.5;
  bool _dragging = false;
  bool _native = true;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _read();
    // Follow the phone's buttons too.
    _poll = Timer.periodic(const Duration(milliseconds: 800), (_) {
      if (!_dragging) _read();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    double v;
    if (_native) {
      try {
        v = (await _audio.invokeMethod<double>('getVolume')) ?? _v;
      } on MissingPluginException {
        _native = false;
        v = player.volume;
      }
    } else {
      v = player.volume;
    }
    if (mounted && !_dragging && (v - _v).abs() > 0.001) setState(() => _v = v);
  }

  Future<void> _set(double v) async {
    setState(() => _v = v);
    if (_native) {
      try {
        await _audio.invokeMethod('setVolume', {'value': v});
        return;
      } on MissingPluginException {
        _native = false;
      }
    }
    await player.setVolume(v);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Quieter',
          icon: Icon(_v <= 0.001 ? Icons.volume_off : Icons.volume_down),
          onPressed: () => _set((_v - 0.1).clamp(0.0, 1.0)),
        ),
        Expanded(
          child: Slider(
            value: _v.clamp(0.0, 1.0),
            onChangeStart: (_) => _dragging = true,
            onChanged: _set,
            onChangeEnd: (_) => _dragging = false,
          ),
        ),
        IconButton(
          tooltip: 'Louder',
          icon: const Icon(Icons.volume_up),
          onPressed: () => _set((_v + 0.1).clamp(0.0, 1.0)),
        ),
      ],
    );
  }
}


/// A red hint when the phone isn't showing the music notification (the song
/// then can't be controlled from the lock screen and may stop in the
/// background). Tapping it opens the steps to fix it.
class _NotificationWarning extends StatefulWidget {
  const _NotificationWarning();

  @override
  State<_NotificationWarning> createState() => _NotificationWarningState();
}

class _NotificationWarningState extends State<_NotificationWarning> {
  bool _problem = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Give the music a moment to start before checking.
    _timer = Timer(const Duration(seconds: 2), _check);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    final p = await notificationProblem();
    if (mounted && p != _problem) setState(() => _problem = p);
  }

  @override
  Widget build(BuildContext context) {
    if (!_problem) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer,
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        leading: Icon(Icons.notifications_off_outlined, color: scheme.onErrorContainer),
        title: Text("The music notification isn't showing",
            style: TextStyle(color: scheme.onErrorContainer)),
        subtitle: Text('Open Settings → Keep music playing for help',
            style: TextStyle(color: scheme.onErrorContainer)),
      ),
    );
  }
}

/// A live stream has no length to slide through, so it shows a LIVE marker
/// where a song shows its seek bar.
class _LiveLine extends StatelessWidget {
  const _LiveLine();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: scheme.error, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            'LIVE',
            style: TextStyle(
              color: scheme.error,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
        ],
      ),
    );
  }
}

/// Next and previous only mean something in a queue, so they are greyed out
/// while a single live stream is playing.
class _SkipButton extends StatelessWidget {
  final bool forward;
  const _SkipButton({required this.forward});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, snap) {
        final tag = snap.data?.currentSource?.tag;
        final live = tag is MediaItem && isLiveItem(tag);
        return IconButton(
          iconSize: 34,
          icon: Icon(forward
              ? Icons.skip_next_rounded
              : Icons.skip_previous_rounded),
          onPressed: live
              ? null
              : (forward ? player.seekToNext : player.seekToPrevious),
        );
      },
    );
  }
}
