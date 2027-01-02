import 'music_equalizer.dart';
import 'diagnostics.dart';
import 'dart:async';
import 'dart:math' as math;
import 'favourites.dart';
import 'music_extras.dart';
import 'music_wave.dart';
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
import 'music_lyrics.dart';
import 'now_playing_art.dart';
import 'player_style.dart';
import 'sleep_timer.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

part 'now_playing_pure.dart';
part 'now_playing_orbit.dart';

/// Opens Now Playing sliding up from the bottom. Swipe it down to close.
Future<void> openNowPlaying(BuildContext context) => Navigator.of(context)
    .push(swipeDownRoute(const NowPlayingPage(), onSwipeUp: _showFolderSongs));

/// A page that slides up from the bottom and closes by swiping it down.
PageRouteBuilder<void> swipeDownRoute(Widget page,
    {Future<void> Function(BuildContext)? onSwipeUp}) {
  return PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (context, _, __) =>
        _SwipeToClose(onSwipeUp: onSwipeUp, child: page),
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

class _SwipeToCloseState extends State<_SwipeToClose>
    with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 220))
    ..addListener(() => setState(
        () => _dy = _from * (1 - Curves.easeOut.transform(_back.value))));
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
      if (callback != null &&
          !_showingOverlay &&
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
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(t > 0 ? 28 : 0)),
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
  final ordered = songs.values.toList()..sort(compareFolderSongs);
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
                    message: tr('Close folder songs'),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Center(
                          child: Container(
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
              SliverToBoxAdapter(
                  child: ListTile(
                title: Text(baseName(directory),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                    '${ordered.length} ${ordered.length == 1 ? 'song' : 'songs'}'),
              )),
              SliverList.builder(
                itemCount: ordered.length,
                itemBuilder: (_, index) {
                  final track = ordered[index];
                  return ListTile(
                    selected: current.id == track.path,
                    leading: Text('${index + 1}'),
                    title: Text(track.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: track.artist.isEmpty
                        ? null
                        : Text(track.artist,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: current.id == track.path
                        ? const Icon(Icons.equalizer)
                        : null,
                    onTap: () async {
                      Navigator.of(sheet).pop();
                      try {
                        await playQueue(ordered, index);
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text(tr("Couldn't play this song"))));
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
    return ListenableBuilder(
      listenable: Listenable.merge([playerStyleStore, appLook]),
      builder: (context, _) {
        final style = playerStyleStore.style;
        final onAppBackground = style == PlayerStyle.appBackground;
        final pure = _Pure.of(style);
        final dark = pure != null ? pure.dark : style != PlayerStyle.editorial;
        final fg = pure?.fg ?? (dark ? Colors.white : const Color(0xFF2B2118));
        final scaffold = Scaffold(
          // The look runs to the top of the screen, behind the bar and the
          // clock, so there is no band between the bar and the design.
          extendBodyBehindAppBar: true,
          backgroundColor: onAppBackground
              ? Colors.transparent
              : pure?.bg ??
              switch (style) {
                PlayerStyle.halo => Colors.black,
                PlayerStyle.editorial => const Color(0xFFF3E9D7),
                PlayerStyle.aurora => const Color(0xFF004D40),
                PlayerStyle.liquidGlass => const Color(0xFF311B92),
                _ => const Color(0xFF1A1030),
              },
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            foregroundColor: fg,
            systemOverlayStyle:
                dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
            leading: IconButton(
              icon: const Icon(Icons.keyboard_arrow_down),
              onPressed: () => Navigator.of(context).pop(),
            ),
            // The calm looks keep the top quiet: their tools sit by the
            // controls instead.
            title: pure != null ? null : Text(tr('Now playing')),
            actions: [
              const ReportAction(),
              IconButton(
                icon: const Icon(Icons.style_outlined),
                tooltip: tr('Player style'),
                onPressed: () => _showStylePicker(context),
              ),
              IconButton(
                icon: const Icon(Icons.graphic_eq),
                tooltip: tr('Equalizer'),
                onPressed: () => openMusicEqualizer(context),
              ),
              if (pure == null) ...[
                IconButton(
                  icon: const Icon(Icons.queue_music),
                  tooltip: tr('Queue'),
                  onPressed: () => showQueueSheet(context),
                ),
                IconButton(
                  icon: const Icon(Icons.lyrics_outlined),
                  tooltip: tr('Lyrics'),
                  onPressed: () => showLyricsSheet(context),
                ),
                ListenableBuilder(
                  listenable: sleepTimer,
                  builder: (context, _) => IconButton(
                    icon: Icon(sleepTimer.active
                        ? Icons.bedtime
                        : Icons.bedtime_outlined),
                    tooltip: tr('Sleep timer'),
                    onPressed: () => showSleepSheet(context),
                  ),
                ),
              ],
            ],
          ),
          body: switch (style) {
            PlayerStyle.liquidGlass => const _LiquidGlassBody(),
            PlayerStyle.halo => const SafeArea(child: _HaloBody()),
            PlayerStyle.editorial => const SafeArea(child: _EditorialBody()),
            PlayerStyle.aurora => const _AuroraBody(),
            PlayerStyle.classic => const SafeArea(child: _ClassicBody()),
            PlayerStyle.pureWhite ||
            PlayerStyle.pureBlack =>
              SafeArea(child: _PlainPureBody(look: pure!)),
            PlayerStyle.quietCentre =>
              SafeArea(child: _QuietCentreBody(look: pure!)),
            PlayerStyle.paper => _PaperBody(look: pure!),
            PlayerStyle.softGrey => SafeArea(child: _SoftGreyBody(look: pure!)),
            PlayerStyle.appBackground =>
              SafeArea(child: _PlainPureBody(look: pure!)),
            PlayerStyle.dial => SafeArea(child: _DialBody(look: pure!)),
            PlayerStyle.boxy => SafeArea(child: _BoxyBody(look: pure!)),
            PlayerStyle.cassette => SafeArea(child: _CassetteBody(look: pure!)),
            PlayerStyle.ring => SafeArea(child: _RingBody(look: pure!)),
          },
        );
        final themed = pure == null
            ? scaffold
            : Theme(data: pure.theme(Theme.of(context)), child: scaffold);
        // The same picture, blur and dimming as behind the app's pages;
        // plain black when no background is set.
        return onAppBackground ? AppBackground(child: themed) : themed;
      },
    );
  }
}

/// Pick one of the five Now Playing looks; applies at once and is saved.
Future<void> _showStylePicker(BuildContext context) {
  return showGlassSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
          child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(tr('Player style'),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ),
          for (final style in PlayerStyle.values)
            ListTile(
              leading: Icon(switch (style) {
                PlayerStyle.liquidGlass => Icons.water_drop_outlined,
                PlayerStyle.halo => Icons.circle_outlined,
                PlayerStyle.editorial => Icons.newspaper_outlined,
                PlayerStyle.aurora => Icons.auto_awesome_outlined,
                PlayerStyle.classic => Icons.album_outlined,
                PlayerStyle.pureWhite => Icons.crop_square,
                PlayerStyle.pureBlack => Icons.square_rounded,
                PlayerStyle.quietCentre => Icons.radio_button_unchecked,
                PlayerStyle.paper => Icons.article_outlined,
                PlayerStyle.softGrey => Icons.filter_b_and_w_outlined,
                PlayerStyle.appBackground => Icons.wallpaper_outlined,
                PlayerStyle.dial => Icons.album_outlined,
                PlayerStyle.boxy => Icons.crop_din_rounded,
                PlayerStyle.cassette => Icons.radio_outlined,
                PlayerStyle.ring => Icons.motion_photos_on_outlined,
              }),
              title: Text(tr(style.label)),
              subtitle: style == PlayerStyle.appBackground
                  ? Text(appLook.bg == BgKind.image
                      ? tr('The picture behind the app, from Appearance')
                      : tr('Set a picture in Appearance first'))
                  : null,
              trailing: playerStyleStore.style == style
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () {
                playerStyleStore.set(style);
                Navigator.of(sheet).pop();
              },
            ),
          if (playerStyleStore.style.isPure)
            SwitchListTile(
              secondary: const Icon(Icons.filter_b_and_w_outlined),
              title: Text(tr('Black and white cover')),
              subtitle: Text(tr('For the calm looks')),
              value: playerStyleStore.greyCover,
              onChanged: (on) {
                playerStyleStore.setGreyCover(on);
                Navigator.of(sheet).pop();
              },
            ),
          ListenableBuilder(
            listenable: musicExtras,
            builder: (context, _) => Column(mainAxisSize: MainAxisSize.min, children: [
              SwitchListTile(
                secondary: const Icon(Icons.graphic_eq_rounded),
                title: Text(tr('Show the sound quality')),
                subtitle: Text(tr('Kind, kHz and kbps under the song, HD for lossless')),
                value: musicExtras.showSpecs,
                onChanged: (on) => musicExtras.set(showSpecs: on),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.waves_rounded),
                title: Text(tr('Waveform seek bar')),
                subtitle: Text(tr('The bar shows the song\'s loud and quiet parts')),
                value: musicExtras.waveSeek,
                onChanged: (on) => musicExtras.set(waveSeek: on),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.equalizer_rounded),
                title: Text(tr('Moving bars')),
                subtitle: Text(tr('Bars that move with the music, above the seek bar')),
                value: musicExtras.visualiser,
                onChanged: (on) => musicExtras.set(visualiser: on),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.vibration_rounded),
                title: Text(tr('Vibrate on the controls')),
                subtitle: Text(tr('A light tick when you press play, next and the rest')),
                value: musicExtras.haptics,
                onChanged: (on) {
                  musicExtras.set(haptics: on);
                  tapFeel();
                },
              ),
            ]),
          ),
          const SizedBox(height: 8),
        ],
      )),
    ),
  );
}

/// Title and artist of what is playing, in [color], optionally huge.
class _TitleBlock extends StatelessWidget {
  final Color color;
  final double titleSize;
  final TextAlign align;
  const _TitleBlock(
      {required this.color,
      this.titleSize = 24,
      this.align = TextAlign.center});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, snap) {
        final tag = snap.data?.currentSource?.tag;
        final title = tag is MediaItem ? tag.title : '';
        final artist = tag is MediaItem ? (tag.artist ?? '') : '';
        return Column(
          crossAxisAlignment: align == TextAlign.center
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 2,
              textAlign: align,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: titleSize,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                height: 1.15,
              ),
            ),
            if (artist.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: align,
                  style: TextStyle(
                      color: color.withValues(alpha: 0.72), fontSize: 14),
                ),
              ),
            _SpecBadge(color: color),
          ],
        );
      },
    );
  }
}

/// Seek slider with times, or the LIVE marker for a stream.
class _SeekBar extends StatelessWidget {
  final Color color;

  /// The times under the bar; [color], a little faded, when left out.
  final Color? timeColor;
  const _SeekBar({required this.color, this.timeColor});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, seqSnap) {
        final tag = seqSnap.data?.currentSource?.tag;
        if (tag is MediaItem && isLiveItem(tag)) return const _LiveLine();
        final path = tag is MediaItem ? tag.id : '';
        return ListenableBuilder(
          listenable: musicExtras,
          builder: (context, _) => (musicExtras.waveSeek || musicExtras.visualiser) && path.startsWith('/')
              ? _WaveLoader(key: ValueKey(path), path: path, builder: (wave) => _bar(context, wave))
              : _bar(context, null),
        );
      },
    );
  }

  Widget _bar(BuildContext context, SongWave? wave) => StreamBuilder<Duration>(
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
                if (wave != null && musicExtras.visualiser)
                  MusicVisualiser(
                    wave: wave,
                    position: () => player.position,
                    playing: () => player.playing,
                    color: color,
                  ),
                if (wave != null && musicExtras.waveSeek && known)
                  WaveSeek(
                    wave: wave,
                    progress: value / maxMs,
                    color: color,
                    onSeek: (p) => player.seek(Duration(milliseconds: (p * maxMs).round())),
                  )
                else
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: color,
                    thumbColor: color,
                    inactiveTrackColor: color.withValues(alpha: 0.25),
                  ),
                  child: Slider(
                    value: value,
                    max: maxMs,
                    onChanged: known
                        ? (v) => player.seek(Duration(milliseconds: v.round()))
                        : null,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_fmt(pos),
                          style: TextStyle(
                              color: timeColor ?? color.withValues(alpha: 0.7),
                              fontSize: 12)),
                      Text(known ? _fmt(total) : '',
                          style: TextStyle(
                              color: timeColor ?? color.withValues(alpha: 0.7),
                              fontSize: 12)),
                    ],
                  ),
                ),
              ],
            );
          },
        );
}

/// Loads the song's waveform once and draws the bar with it when it comes;
/// until then, and when the file can not be read, the plain bar.
class _WaveLoader extends StatefulWidget {
  final String path;
  final Widget Function(SongWave?) builder;
  const _WaveLoader({super.key, required this.path, required this.builder});

  @override
  State<_WaveLoader> createState() => _WaveLoaderState();
}

class _WaveLoaderState extends State<_WaveLoader> {
  SongWave? _wave;

  @override
  void initState() {
    super.initState();
    _wave = waveNow(widget.path);
    if (_wave == null) {
      waveOf(widget.path).then((w) {
        if (mounted && w != null) setState(() => _wave = w);
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(_wave);
}

/// Shuffle / previous / play-pause / next / repeat, shared by every look.
enum _Play { filled, ring, bare }

class _Transport extends StatelessWidget {
  final Color color;

  /// How the play button is drawn: filled, a thin ring, or the icon alone.
  final _Play play;

  /// Shuffle and repeat at the ends; the quietest look leaves them out.
  final bool sides;
  final double playSize;
  const _Transport(
      {required this.color,
      this.play = _Play.filled,
      this.sides = true,
      this.playSize = 42});

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisAlignment:
          sides ? MainAxisAlignment.spaceEvenly : MainAxisAlignment.center,
      children: [
        if (sides)
          StreamBuilder<bool>(
            stream: player.shuffleModeEnabledStream,
            builder: (context, s) {
              final on = s.data ?? false;
              return IconButton(
                icon: Icon(Icons.shuffle, color: on ? accent : color),
                onPressed: () async {
                  tapFeel();
                  if (!on) await player.shuffle();
                  await player.setShuffleModeEnabled(!on);
                },
              );
            },
          ),
        _SkipButton(forward: false, color: color),
        if (!sides) const SizedBox(width: 28),
        StreamBuilder<PlayerState>(
          stream: player.playerStateStream,
          builder: (context, st) {
            final playing = st.data?.playing ?? false;
            final icon =
                Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded);
            void onPressed() {
              tapFeel();
              playing ? player.pause() : player.play();
            }
            return switch (play) {
              _Play.filled => IconButton.filled(
                  iconSize: playSize,
                  padding: const EdgeInsets.all(18),
                  style: IconButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  ),
                  icon: icon,
                  onPressed: onPressed,
                ),
              _Play.ring => IconButton.outlined(
                  iconSize: playSize,
                  padding: const EdgeInsets.all(18),
                  style: IconButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                      side: BorderSide(
                          color: Theme.of(context).colorScheme.onSurface,
                          width: 1.4)),
                  icon: icon,
                  onPressed: onPressed,
                ),
              _Play.bare => IconButton(
                  iconSize: playSize,
                  color: Theme.of(context).colorScheme.onSurface,
                  icon: icon,
                  onPressed: onPressed,
                ),
            };
          },
        ),
        if (!sides) const SizedBox(width: 28),
        _SkipButton(forward: true, color: color),
        if (sides)
          StreamBuilder<LoopMode>(
            stream: player.loopModeStream,
            builder: (context, s) {
              final mode = s.data ?? LoopMode.off;
              return IconButton(
                icon: Icon(
                  mode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
                  color: mode == LoopMode.off ? color : accent,
                ),
                onPressed: () {
                  tapFeel();
                  player.setLoopMode(
                    mode == LoopMode.off
                        ? LoopMode.all
                        : mode == LoopMode.all
                            ? LoopMode.one
                            : LoopMode.off,
                  );
                },
              );
            },
          ),
      ],
    );
  }
}

/// 01 Liquid Glass: violet gradient, huge rounded artwork, frosted
/// control bar, glowing progress, quick chips.
class _LiquidGlassBody extends StatelessWidget {
  const _LiquidGlassBody();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF311B92), Color(0xFF1A1030), Color(0xFF0D1B2A)],
        ),
      ),
      child: SafeArea(
          child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          children: [
            const _NotificationWarning(),
            const Spacer(),
            const _Art(),
            const SizedBox(height: 20),
            const _TitleBlock(color: Colors.white, titleSize: 26),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                _chip(context, Icons.lyrics_outlined, 'Lyrics',
                    () => showLyricsSheet(context)),
                _chip(context, Icons.queue_music, 'Queue',
                    () => showQueueSheet(context)),
                _chip(context, Icons.bedtime_outlined, 'Sleep',
                    () => showSleepSheet(context)),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
              ),
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
              child: const Column(
                children: [
                  _SeekBar(color: Colors.white),
                  _Transport(color: Colors.white),
                ],
              ),
            ),
            const Spacer(),
          ],
        ),
      )),
    );
  }

  Widget _chip(
      BuildContext context, IconData icon, String label, VoidCallback onTap) {
    return Material(
      color: Colors.white.withValues(alpha: 0.12),
      shape: StadiumBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: 0.16))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15, color: Colors.white),
            const SizedBox(width: 6),
            Text(tr(label),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

/// 02 Halo: pure black, circular artwork in a glowing ring with animated
/// waveform bars around it, minimal type. The bars animate from playback
/// state and position — a visual pulse, not a fake spectrum.
class _HaloBody extends StatefulWidget {
  const _HaloBody();

  @override
  State<_HaloBody> createState() => _HaloBodyState();
}

class _HaloBodyState extends State<_HaloBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2400))
    ..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const _NotificationWarning(),
          const Spacer(),
          // The ring and cover get a square of their own; inside a plain
          // column the cover had no height to fill and was not drawn.
          Flexible(
            flex: 6,
            child: AspectRatio(
              aspectRatio: 1,
              child: StreamBuilder<PlayerState>(
                stream: player.playerStateStream,
                builder: (context, st) {
                  final playing = st.data?.playing ?? false;
                  if (playing && !_pulse.isAnimating) _pulse.repeat();
                  if (!playing && _pulse.isAnimating) _pulse.stop();
                  return AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, child) => CustomPaint(
                      painter: _HaloPainter(_pulse.value, playing),
                      child: child,
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(34),
                      child: ClipOval(child: Column(children: [_Art()])),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 24),
          const _TitleBlock(color: Colors.white, titleSize: 22),
          const SizedBox(height: 12),
          const _SeekBar(color: Colors.white),
          const _Transport(color: Colors.white),
          const Spacer(),
        ],
      ),
    );
  }
}

class _HaloPainter extends CustomPainter {
  final double t;
  final bool playing;
  const _HaloPainter(this.t, this.playing);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 6;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = const Color(0xFFBA68C8)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawCircle(center, radius - 16, ring);
    const bars = 56;
    final bar = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF7E57C2);
    for (var i = 0; i < bars; i++) {
      final angle = i / bars * 6.283185307;
      final wave = playing
          ? (0.5 + 0.5 * (1 + _sin(t * 6.283185307 + i * 0.55)) / 2)
          : 0.18;
      final len = 5 + 15 * wave;
      final inner = radius - 12;
      canvas.drawLine(
        center + Offset(_cos(angle), _sin(angle)) * inner,
        center + Offset(_cos(angle), _sin(angle)) * (inner + len),
        bar,
      );
    }
  }

  double _sin(double x) => _trig(x, true);
  double _cos(double x) => _trig(x, false);

  // Small Taylor-free trig via dart:math would need an import cycle check;
  // use the framework's own through Offset direction instead.
  double _trig(double x, bool sine) {
    final o = Offset.fromDirection(x, 1);
    return sine ? o.dy : o.dx;
  }

  @override
  bool shouldRepaint(_HaloPainter old) => old.t != t || old.playing != playing;
}

/// 03 Editorial: warm paper, the Arabic title as hero typography, small
/// artwork, magazine layout, dark controls.
class _EditorialBody extends StatelessWidget {
  const _EditorialBody();

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF2B2118);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _NotificationWarning(),
          const SizedBox(height: 8),
          Text(tr('MEDIORA • NOW PLAYING'),
              style: TextStyle(
                  color: ink.withValues(alpha: 0.55),
                  fontSize: 11,
                  letterSpacing: 2.4,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          const _TitleBlock(color: ink, titleSize: 40, align: TextAlign.start),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 132,
                height: 132,
                child: Column(children: const [_Art()]),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: 2, color: ink),
                    const SizedBox(height: 10),
                    Text(tr('Tap the cover to change it. Swipe down to close, '
                      'swipe up for the folder songs.'),
                      style: TextStyle(
                          color: ink.withValues(alpha: 0.7),
                          fontSize: 13,
                          height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          const _SeekBar(color: ink),
          const VolumeBar(),
          const SizedBox(height: 12),
          const _Transport(color: ink),
          const Spacer(),
        ],
      ),
    );
  }
}

/// 04 Aurora Immersive: aurora gradient backdrop, the live lyric line
/// highlighted, floating glass control sheet.
class _AuroraBody extends StatelessWidget {
  const _AuroraBody();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF004D40),
            Color(0xFF311B92),
            Color(0xFF880E4F),
            Color(0xFF120B24),
          ],
        ),
      ),
      child: SafeArea(
          child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          children: [
            const _NotificationWarning(),
            const Spacer(),
            const _Art(),
            const SizedBox(height: 18),
            const _TitleBlock(color: Colors.white, titleSize: 25),
            const SizedBox(height: 12),
            const _LiveLyricLine(),
            const Spacer(),
            Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.32),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
              child: const Column(
                children: [
                  _SeekBar(color: Colors.white),
                  _Transport(color: Colors.white),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
        ),
      )),
    );
  }
}

/// The synced lyric line for this second, when lrclib has one.
class _LiveLyricLine extends StatelessWidget {
  const _LiveLyricLine();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, snap) {
        final tag = snap.data?.currentSource?.tag;
        if (tag is! MediaItem) return const SizedBox(height: 28);
        return FutureBuilder<Lyrics?>(
          future: LyricsApi.find(tag.title, tag.artist ?? '',
              durationMs: player.duration?.inMilliseconds ?? 0),
          builder: (context, ly) {
            final lines = ly.data?.synced ?? const <LyricLine>[];
            if (lines.length < 2) return const SizedBox(height: 28);
            return StreamBuilder<Duration>(
              stream: player.positionStream,
              builder: (context, ps) {
                final i = lyricIndexAt(lines, ps.data?.inMilliseconds ?? 0);
                final text = i >= 0 && i < lines.length ? lines[i].text : '';
                return SizedBox(
                  height: 28,
                  child: Center(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

/// The original look, unchanged.
class _ClassicBody extends StatelessWidget {
  const _ClassicBody();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const _NotificationWarning(),
          const Spacer(),
          const _Art(),
          const SizedBox(height: 20),
          _TitleBlock(color: scheme.onSurface, titleSize: 24),
          const SizedBox(height: 16),
          _SeekBar(color: scheme.primary),
          const VolumeBar(),
          const SizedBox(height: 20),
          _Transport(color: scheme.onSurface),
          const Spacer(),
        ],
      ),
    );
  }
}

/// The song's cover, big. Tap it to add or change the cover.
class _Art extends StatelessWidget {
  final double radius;
  final bool circle;
  final double elevation;
  final int flex;
  final bool grey;
  const _Art(
      {this.radius = 24,
      this.circle = false,
      this.elevation = 6,
      this.flex = 6,
      this.grey = false});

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
              radius: radius,
              circle: circle,
              elevation: elevation,
              flex: flex,
              grey: grey,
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
  /// The colour of the two speaker buttons; the theme's when left out.
  final Color? iconColor;
  const VolumeBar({super.key, this.iconColor});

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
          tooltip: tr('Quieter'),
          color: widget.iconColor,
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
          tooltip: tr('Louder'),
          color: widget.iconColor,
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
        leading: Icon(Icons.notifications_off_outlined,
            color: scheme.onErrorContainer),
        title: Text(tr("The music notification isn't showing"),
            style: TextStyle(color: scheme.onErrorContainer)),
        subtitle: Text(tr('Open Settings → Keep music playing for help'),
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
            decoration:
                BoxDecoration(color: scheme.error, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(tr('LIVE'),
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
  final Color? color;
  const _SkipButton({required this.forward, this.color});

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
          icon: Icon(
              forward ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
              color: color),
          onPressed: live
              ? null
              : () {
                  tapFeel();
                  forward ? player.seekToNext() : player.seekToPrevious();
                },
        );
      },
    );
  }
}
