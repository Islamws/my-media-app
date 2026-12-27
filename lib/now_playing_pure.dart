part of 'now_playing_page.dart';

/// The calm Now Playing looks: black, white and grey only, thin lines, a lot
/// of room, and the volume bar always on screen.
class _Pure {
  final Color bg;
  final Color fg;
  final Color mute;
  final Color track;
  final Color tile;
  final bool dark;

  const _Pure({
    required this.bg,
    required this.fg,
    required this.mute,
    required this.track,
    required this.tile,
    this.dark = false,
  });

  static const white = _Pure(
      bg: Color(0xFFFFFFFF),
      fg: Color(0xFF111111),
      mute: Color(0xFF8A8A8A),
      track: Color(0xFFE6E6E6),
      tile: Color(0xFFE3E3E3));
  static const black = _Pure(
      bg: Color(0xFF000000),
      fg: Color(0xFFF2F2F2),
      mute: Color(0xFF7A7A7A),
      track: Color(0xFF2A2A2A),
      tile: Color(0xFF1E1E1E),
      dark: true);
  static const centre = _Pure(
      bg: Color(0xFFF6F5F3),
      fg: Color(0xFF1A1A1A),
      mute: Color(0xFF9A9A9A),
      track: Color(0xFFE2E0DC),
      tile: Color(0xFFDDDCD8));
  static const paperLook = _Pure(
      bg: Color(0xFFFAFAFA),
      fg: Color(0xFF141414),
      mute: Color(0xFF9B9B9B),
      track: Color(0xFFE4E4E4),
      tile: Color(0xFFDADADA));
  static const grey = _Pure(
      bg: Color(0xFFE9E9E9),
      fg: Color(0xFF1C1C1C),
      mute: Color(0xFF8D8D8D),
      track: Color(0xFFD4D4D4),
      tile: Color(0xFFD6D6D6));

  /// White on the app's own background picture: brighter greys than the
  /// black look, so the words stay readable over a photo.
  static const onBackdrop = _Pure(
      bg: Color(0xFF000000),
      fg: Color(0xFFF5F5F5),
      mute: Color(0xFFCFCFCF),
      track: Color(0x66FFFFFF),
      tile: Color(0x33FFFFFF),
      dark: true);

  /// The four turntable looks: pure black, white words, red for what moves.
  static const orbit = _Pure(
      bg: Color(0xFF000000),
      fg: Color(0xFFF2F2F2),
      mute: Color(0xFF8A8A8A),
      track: Color(0xFF2A2A2A),
      tile: Color(0xFF151515),
      dark: true);

  static _Pure? of(PlayerStyle style) => switch (style) {
        PlayerStyle.pureWhite => white,
        PlayerStyle.pureBlack => black,
        PlayerStyle.quietCentre => centre,
        PlayerStyle.paper => paperLook,
        PlayerStyle.softGrey => grey,
        PlayerStyle.appBackground => onBackdrop,
        PlayerStyle.dial ||
        PlayerStyle.boxy ||
        PlayerStyle.cassette ||
        PlayerStyle.ring => orbit,
        _ => null,
      };

  /// The app's theme with every colour taken out, so the shared pieces
  /// (sliders, buttons, the empty cover) come out in black and grey too.
  ThemeData theme(ThemeData base) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF808080),
      brightness: dark ? Brightness.dark : Brightness.light,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    ).copyWith(
      primary: fg,
      onPrimary: bg,
      secondary: fg,
      onSecondary: bg,
      surface: bg,
      onSurface: fg,
      onSurfaceVariant: mute,
      surfaceContainerHigh: tile,
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 2.5,
        activeTrackColor: fg,
        inactiveTrackColor: track,
        thumbColor: fg,
        overlayColor: fg.withValues(alpha: 0.08),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
    );
  }

  bool get greyCover => playerStyleStore.greyCover;
}

/// Title and artist in a light, quiet type.
class _PureTitle extends StatelessWidget {
  final _Pure look;
  final double size;
  final FontWeight weight;
  final bool centre;
  const _PureTitle(
      {required this.look,
      this.size = 24,
      this.weight = FontWeight.w600,
      this.centre = false});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, snap) {
        final tag = snap.data?.currentSource?.tag;
        final title = tag is MediaItem ? tag.title : '';
        final artist = tag is MediaItem ? (tag.artist ?? '') : '';
        final align = centre ? TextAlign.center : TextAlign.start;
        return SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment:
                centre ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              Text(tr(title),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: align,
                  style: TextStyle(
                      color: look.fg,
                      fontSize: size,
                      fontWeight: weight,
                      height: 1.2)),
              if (artist.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: align,
                      style: TextStyle(
                          color: look.mute, fontSize: 14, letterSpacing: 0.3)),
                ),
              _SpecBadge(color: look.fg),
            ],
          ),
        );
      },
    );
  }
}

/// Lyrics, queue and sleep timer as thin icons, or as small words.
class _PureTools extends StatelessWidget {
  final _Pure look;
  final bool words;
  const _PureTools({required this.look, this.words = false});

  @override
  Widget build(BuildContext context) {
    Widget tool(IconData icon, String label, VoidCallback onTap) => words
        ? TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(foregroundColor: look.mute),
            child: Text(label.toUpperCase(),
                style: const TextStyle(fontSize: 12, letterSpacing: 2)),
          )
        : IconButton(
            tooltip: label,
            icon: Icon(icon, color: look.mute, size: 22),
            onPressed: onTap,
          );
    return ListenableBuilder(
      listenable: sleepTimer,
      builder: (context, _) => Row(
        mainAxisAlignment:
            words ? MainAxisAlignment.center : MainAxisAlignment.spaceEvenly,
        children: [
          tool(Icons.lyrics_outlined, 'Lyrics', () => showLyricsSheet(context)),
          tool(Icons.queue_music, 'Queue', () => showQueueSheet(context)),
          tool(sleepTimer.active ? Icons.bedtime : Icons.bedtime_outlined,
              'Sleep timer', () => showSleepSheet(context)),
        ],
      ),
    );
  }
}

/// 1 and 2, Pure white and Pure black: the cover, the song, the controls
/// with a thin ring for play, the volume and the tools.
class _PlainPureBody extends StatelessWidget {
  final _Pure look;
  const _PlainPureBody({required this.look});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        children: [
          const _NotificationWarning(),
          const Spacer(),
          _Art(radius: 6, elevation: 0, grey: look.greyCover),
          const SizedBox(height: 28),
          _PureTitle(look: look),
          const SizedBox(height: 10),
          _SeekBar(color: look.fg),
          const SizedBox(height: 6),
          _Transport(
              color: look.mute,
              play: look.dark ? _Play.filled : _Play.ring,
              playSize: 34),
          const SizedBox(height: 14),
          VolumeBar(iconColor: look.mute),
          const SizedBox(height: 4),
          _PureTools(look: look),
          const Spacer(),
        ],
      ),
    );
  }
}

/// 3, Quiet centre: a small round cover, everything centred, three buttons
/// without circles, and the tools as small words.
class _QuietCentreBody extends StatelessWidget {
  final _Pure look;
  const _QuietCentreBody({required this.look});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: Column(
        children: [
          const _NotificationWarning(),
          const Spacer(flex: 2),
          Flexible(
              flex: 5,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 230),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: look.track),
                    ),
                    child: Column(children: [
                      _Art(circle: true, elevation: 0, grey: look.greyCover),
                    ]),
                  ),
                ),
              )),
          const SizedBox(height: 40),
          _PureTitle(
              look: look, centre: true, weight: FontWeight.w500, size: 26),
          const Spacer(),
          _SeekBar(color: look.fg),
          const SizedBox(height: 10),
          _Transport(
              color: look.fg, play: _Play.bare, sides: false, playSize: 44),
          const SizedBox(height: 26),
          VolumeBar(iconColor: look.mute),
          const SizedBox(height: 14),
          _PureTools(look: look, words: true),
          const Spacer(flex: 2),
        ],
      ),
    );
  }
}

/// 4, Paper: the cover the width of the screen, then the song in large,
/// light type like a magazine page.
class _PaperBody extends StatelessWidget {
  final _Pure look;
  const _PaperBody({required this.look});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Column(
      children: [
        SizedBox(height: top),
        const _NotificationWarning(),
        _Art(radius: 0, elevation: 0, flex: 7, grey: look.greyCover),
        Expanded(
          flex: 6,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 0),
              child: Column(
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(tr('NOW PLAYING'),
                        style: TextStyle(
                            color: look.mute, fontSize: 11, letterSpacing: 3)),
                  ),
                  const SizedBox(height: 6),
                  _PureTitle(look: look, size: 32, weight: FontWeight.w300),
                  const Spacer(),
                  _SeekBar(color: look.fg),
                  _Transport(color: look.mute, playSize: 30),
                  const Spacer(),
                  Divider(color: look.track, height: 1),
                  const SizedBox(height: 6),
                  VolumeBar(iconColor: look.mute),
                  _PureTools(look: look),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 5, Soft grey: the cover on light grey, and every control together in one
/// soft white card.
class _SoftGreyBody extends StatelessWidget {
  final _Pure look;
  const _SoftGreyBody({required this.look});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        children: [
          const _NotificationWarning(),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  _Art(radius: 22, elevation: 2, grey: look.greyCover),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              children: [
                _PureTitle(look: look, size: 22),
                const SizedBox(height: 6),
                _SeekBar(color: look.fg),
                _Transport(color: look.mute, playSize: 30),
                const SizedBox(height: 4),
                VolumeBar(iconColor: look.mute),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _PureTools(look: look),
          const Spacer(),
        ],
      ),
    );
  }
}
