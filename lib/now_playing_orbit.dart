part of 'now_playing_page.dart';

/// The red the four turntable looks use for what moves.
const _orbitRed = Color(0xFFE5252A);

/// The song's quality in a small pill, "MP3 · 44.1 kHz · 320 kbps", with a
/// red HD for lossless or finer-than-CD files. Hidden for radio and
/// podcasts, and when he turns it off.
class _SpecBadge extends StatelessWidget {
  final Color color;
  const _SpecBadge({required this.color});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: musicExtras,
      builder: (context, _) {
        if (!musicExtras.showSpecs) return const SizedBox.shrink();
        return StreamBuilder<SequenceState?>(
          stream: player.sequenceStateStream,
          initialData: player.sequenceState,
          builder: (context, snap) {
            final tag = snap.data?.currentSource?.tag;
            final media = tag is MediaItem ? tag : null;
            if (media == null || isStreamItem(media)) return const SizedBox.shrink();
            final t = musicLibrary.trackFor(media.id);
            return FutureBuilder<AudioSpecs>(
              key: ValueKey(t.path),
              future: readSpecs(t.path, size: t.size, durationMs: t.durationMs),
              builder: (context, s) {
                final specs = s.data;
                if (specs == null) return const SizedBox(height: 22);
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: color.withValues(alpha: 0.28)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(specs.line,
                          style: TextStyle(
                              color: color.withValues(alpha: 0.8),
                              fontSize: 11,
                              letterSpacing: 0.4)),
                      if (specs.hd) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                              color: _orbitRed, borderRadius: BorderRadius.circular(4)),
                          child: const Text('HD',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ]),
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

/// Where the song is, 0..1, as it plays.
class _Progress extends StatelessWidget {
  final Widget Function(BuildContext context, double progress, bool playing) builder;
  const _Progress({required this.builder});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: player.playingStream,
      initialData: player.playing,
      builder: (context, ps) => StreamBuilder<Duration>(
        stream: player.positionStream,
        builder: (context, pos) {
          final total = player.duration?.inMilliseconds ?? 0;
          final p = total <= 0
              ? 0.0
              : ((pos.data?.inMilliseconds ?? 0) / total).clamp(0.0, 1.0).toDouble();
          return builder(context, p, ps.data ?? false);
        },
      ),
    );
  }
}

/// The controls in one dark rounded bar: repeat, back, play, next, shuffle.
class _OrbitBar extends StatelessWidget {
  final _Pure look;
  const _OrbitBar({required this.look});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: look.tile,
        borderRadius: BorderRadius.circular(36),
        border: Border.all(color: look.track),
      ),
      child: _Transport(color: look.fg, playSize: 34),
    );
  }
}

/// The bottom of every turntable look: the volume, then the tools.
class _OrbitFoot extends StatelessWidget {
  final _Pure look;
  const _OrbitFoot({required this.look});

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        VolumeBar(iconColor: look.mute),
        _PureTools(look: look),
      ]);
}

// ---------------------------------------------------------------- 1. Dial

/// The round cover inside a ring he turns with a finger to move through the
/// song, like a jog wheel. The red dot is where the song is.
class _DialBody extends StatelessWidget {
  final _Pure look;
  const _DialBody({required this.look});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Column(children: [
        const _NotificationWarning(),
        const Spacer(),
        Flexible(flex: 8, child: Center(child: _JogDial(look: look))),
        const SizedBox(height: 22),
        _PureTitle(look: look, size: 22, weight: FontWeight.w700),
        const SizedBox(height: 10),
        _Progress(
          builder: (context, _, __) {
            final total = player.duration ?? Duration.zero;
            return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(_fmt(player.position), style: TextStyle(color: look.mute, fontSize: 12)),
              Text(_fmt(total), style: TextStyle(color: look.mute, fontSize: 12)),
            ]);
          },
        ),
        const SizedBox(height: 10),
        _OrbitBar(look: look),
        const SizedBox(height: 6),
        _OrbitFoot(look: look),
        const Spacer(),
      ]),
    );
  }
}

class _JogDial extends StatefulWidget {
  final _Pure look;
  const _JogDial({required this.look});

  @override
  State<_JogDial> createState() => _JogDialState();
}

class _JogDialState extends State<_JogDial> {
  double? _drag; // 0..1 while his finger is on the ring

  double _at(Offset local, double size) {
    final c = Offset(size / 2, size / 2);
    final v = local - c;
    // 0 at the top, going round clockwise.
    var a = math.atan2(v.dx, -v.dy);
    if (a < 0) a += 2 * math.pi;
    return a / (2 * math.pi);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final size = math.min(box.maxWidth, box.maxHeight).clamp(120.0, 420.0);
      return SizedBox(
        width: size,
        height: size,
        child: _Progress(builder: (context, p, _) {
          final shown = _drag ?? p;
          return GestureDetector(
            onPanStart: (d) {
              tapFeel();
              setState(() => _drag = _at(d.localPosition, size));
            },
            onPanUpdate: (d) {
              final next = _at(d.localPosition, size);
              // No jump from the end round to the start.
              if (_drag != null && (next - _drag!).abs() > 0.5) return;
              if (((next * 60).floor()) != ((_drag ?? 0) * 60).floor()) tapFeel();
              setState(() => _drag = next);
            },
            onPanEnd: (_) {
              final total = player.duration;
              final to = _drag;
              setState(() => _drag = null);
              if (total != null && to != null) {
                player.seek(Duration(milliseconds: (total.inMilliseconds * to).round()));
              }
            },
            child: CustomPaint(
              painter: _DialPainter(progress: shown, look: widget.look),
              child: Padding(
                padding: EdgeInsets.all(size * 0.13),
                child: Column(children: [
                  _Art(circle: true, elevation: 0, grey: widget.look.greyCover),
                ]),
              ),
            ),
          );
        }),
      );
    });
  }
}

class _DialPainter extends CustomPainter {
  final double progress;
  final _Pure look;
  _DialPainter({required this.progress, required this.look});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 8;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = look.track;
    canvas.drawCircle(c, r, ring);
    canvas.drawCircle(c, r - size.width * 0.06, ring);
    // Ticks round the ring, like a dial.
    final tick = Paint()
      ..strokeWidth = 1
      ..color = look.mute.withValues(alpha: 0.5);
    for (var i = 0; i < 60; i++) {
      final a = i / 60 * 2 * math.pi;
      final long = i % 5 == 0;
      final o = Offset(math.sin(a), -math.cos(a));
      canvas.drawLine(c + o * (r - 3), c + o * (r - (long ? 12 : 7)), tick);
    }
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = _orbitRed;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2,
        progress * 2 * math.pi, false, arc);
    final a = progress * 2 * math.pi;
    final dot = c + Offset(math.sin(a), -math.cos(a)) * r;
    canvas.drawCircle(dot, 8, Paint()..color = _orbitRed);
    canvas.drawCircle(dot, 3, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.progress != progress || old.look != look;
}

// ---------------------------------------------------------------- 2. Boxy

/// A square cover, then wide rounded buttons, the way a minimal phone draws
/// its music player.
class _BoxyBody extends StatelessWidget {
  final _Pure look;
  const _BoxyBody({required this.look});

  @override
  Widget build(BuildContext context) {
    Widget pill({required Widget child, required VoidCallback? onTap, Color? fill, int flex = 1}) =>
        Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Material(
              color: fill ?? look.tile,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onTap == null
                    ? null
                    : () {
                        tapFeel();
                        onTap();
                      },
                child: SizedBox(height: 60, child: Center(child: child)),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(children: [
        const _NotificationWarning(),
        const Spacer(),
        Flexible(
          flex: 8,
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: look.track),
                ),
                child: Column(children: [
                  _Art(radius: 12, elevation: 0, grey: look.greyCover),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        _PureTitle(look: look, size: 22, weight: FontWeight.w700),
        const SizedBox(height: 6),
        _SeekBar(color: _orbitRed, timeColor: look.mute),
        StreamBuilder<bool>(
          stream: player.playingStream,
          initialData: player.playing,
          builder: (context, s) {
            final playing = s.data ?? false;
            return Row(children: [
              pill(
                  onTap: () => player.hasPrevious ? player.seekToPrevious() : player.seek(Duration.zero),
                  child: Icon(Icons.skip_previous_rounded, color: look.fg)),
              pill(
                  flex: 2,
                  fill: look.fg,
                  onTap: playing ? player.pause : player.play,
                  child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: look.bg, size: 34)),
              pill(
                  onTap: player.hasNext ? player.seekToNext : null,
                  child: Icon(Icons.skip_next_rounded, color: look.fg)),
            ]);
          },
        ),
        const SizedBox(height: 10),
        Container(
          height: 52,
          decoration: BoxDecoration(color: look.tile, borderRadius: BorderRadius.circular(26)),
          child: Row(children: [
            Expanded(
              child: StreamBuilder<bool>(
                stream: player.shuffleModeEnabledStream,
                builder: (context, s) {
                  final on = s.data ?? false;
                  return IconButton(
                    icon: Icon(Icons.shuffle_rounded, color: on ? _orbitRed : look.mute),
                    onPressed: () async {
                      tapFeel();
                      if (!on) await player.shuffle();
                      await player.setShuffleModeEnabled(!on);
                    },
                  );
                },
              ),
            ),
            Expanded(
              child: StreamBuilder<LoopMode>(
                stream: player.loopModeStream,
                builder: (context, s) {
                  final mode = s.data ?? LoopMode.off;
                  return IconButton(
                    icon: Icon(mode == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                        color: mode == LoopMode.off ? look.mute : _orbitRed),
                    onPressed: () {
                      tapFeel();
                      player.setLoopMode(mode == LoopMode.off
                          ? LoopMode.all
                          : mode == LoopMode.all
                              ? LoopMode.one
                              : LoopMode.off);
                    },
                  );
                },
              ),
            ),
            const Expanded(child: _FavouriteButton()),
          ]),
        ),
        const SizedBox(height: 6),
        _OrbitFoot(look: look),
        const Spacer(),
      ]),
    );
  }
}

/// A heart for the song that is playing.
class _FavouriteButton extends StatelessWidget {
  const _FavouriteButton();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, snap) {
        final tag = snap.data?.currentSource?.tag;
        final media = tag is MediaItem ? tag : null;
        final t = media == null || isStreamItem(media) ? null : musicLibrary.trackFor(media.id);
        return ListenableBuilder(
          listenable: favourites,
          builder: (context, _) {
            final on = t != null && favourites.has(t.path);
            return IconButton(
              tooltip: tr('Favourite'),
              icon: Icon(on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  color: on ? _orbitRed : Theme.of(context).colorScheme.onSurfaceVariant),
              onPressed: t == null
                  ? null
                  : () {
                      tapFeel();
                      favourites.toggle(t.path);
                    },
            );
          },
        );
      },
    );
  }
}

// ------------------------------------------------------------- 3. Cassette

/// A tape in pure black: the reels turn while it plays, and the tape moves
/// from the left reel to the right one as the song goes on.
class _CassetteBody extends StatelessWidget {
  final _Pure look;
  const _CassetteBody({required this.look});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Column(children: [
        const _NotificationWarning(),
        const Spacer(),
        Flexible(flex: 6, child: Center(child: _Tape(look: look))),
        const SizedBox(height: 26),
        _PureTitle(look: look, size: 22, weight: FontWeight.w700),
        const SizedBox(height: 6),
        _SeekBar(color: _orbitRed, timeColor: look.mute),
        _OrbitBar(look: look),
        const SizedBox(height: 6),
        _OrbitFoot(look: look),
        const Spacer(),
      ]),
    );
  }
}

/// Turns while the song plays, and stands still when it is paused.
class _Turning extends StatefulWidget {
  final Duration round;
  final Widget Function(BuildContext context, double turn, double progress) builder;
  const _Turning({required this.round, required this.builder});

  @override
  State<_Turning> createState() => _TurningState();
}

class _TurningState extends State<_Turning> with SingleTickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: widget.round);
  StreamSubscription<bool>? _playing;

  @override
  void initState() {
    super.initState();
    _apply(player.playing);
    _playing = player.playingStream.listen(_apply);
  }

  void _apply(bool on) {
    if (!mounted) return;
    if (on) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _playing?.cancel();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Progress(
        builder: (context, p, _) => AnimatedBuilder(
          animation: _spin,
          builder: (context, _) => widget.builder(context, _spin.value, p),
        ),
      );
}

class _Tape extends StatelessWidget {
  final _Pure look;
  const _Tape({required this.look});

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1.58,
      child: StreamBuilder<SequenceState?>(
        stream: player.sequenceStateStream,
        initialData: player.sequenceState,
        builder: (context, snap) {
          final tag = snap.data?.currentSource?.tag;
          final title = tag is MediaItem ? tag.title : '';
          return _Turning(
            round: const Duration(seconds: 3),
            builder: (context, turn, p) => CustomPaint(
              painter: _TapePainter(turn: turn, progress: p, title: title, look: look),
            ),
          );
        },
      ),
    );
  }
}

class _TapePainter extends CustomPainter {
  final double turn, progress;
  final String title;
  final _Pure look;
  _TapePainter({required this.turn, required this.progress, required this.title, required this.look});

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final body = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(w * 0.04));
    canvas.drawRRect(body, Paint()..color = const Color(0xFF151515));
    canvas.drawRRect(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = look.track);
    // The label with the song's name.
    final label = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.07, h * 0.08, w * 0.86, h * 0.26), Radius.circular(w * 0.02));
    canvas.drawRRect(label, Paint()..color = const Color(0xFFEDEDED));
    canvas.drawRect(Rect.fromLTWH(w * 0.07, h * 0.28, w * 0.86, h * 0.025), Paint()..color = _orbitRed);
    final tp = TextPainter(
      text: TextSpan(
          text: title.toUpperCase(),
          style: TextStyle(
              color: const Color(0xFF111111),
              fontSize: h * 0.075,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5)),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: w * 0.78);
    tp.paint(canvas, Offset(w * 0.11, h * 0.12));
    // The window with the two reels.
    final win = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.2, h * 0.42, w * 0.6, h * 0.3), Radius.circular(h * 0.15));
    canvas.drawRRect(win, Paint()..color = Colors.black);
    final left = Offset(w * 0.33, h * 0.57), right = Offset(w * 0.67, h * 0.57);
    final hub = h * 0.07, full = h * 0.135;
    final tape = Paint()..color = const Color(0xFF3A2A22);
    canvas.drawCircle(left, hub + (full - hub) * (1 - progress), tape);
    canvas.drawCircle(right, hub + (full - hub) * progress, tape);
    for (final c in [left, right]) {
      canvas.drawCircle(c, hub, Paint()..color = const Color(0xFFE8E8E8));
      final spoke = Paint()
        ..color = const Color(0xFF151515)
        ..strokeWidth = hub * 0.22
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 6; i++) {
        final a = turn * 2 * math.pi + i * math.pi / 3;
        canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * hub * 0.35,
            c + Offset(math.cos(a), math.sin(a)) * hub * 0.8, spoke);
      }
      canvas.drawCircle(c, hub * 0.22, Paint()..color = const Color(0xFF151515));
    }
    // Screws in the corners.
    for (final o in [
      Offset(w * 0.04, h * 0.05),
      Offset(w * 0.96, h * 0.05),
      Offset(w * 0.04, h * 0.95),
      Offset(w * 0.96, h * 0.95)
    ]) {
      canvas.drawCircle(o, h * 0.018, Paint()..color = look.track);
    }
    // The bottom bevel.
    final bevel = Path()
      ..moveTo(w * 0.18, h)
      ..lineTo(w * 0.24, h * 0.8)
      ..lineTo(w * 0.76, h * 0.8)
      ..lineTo(w * 0.82, h);
    canvas.drawPath(
        bevel,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = look.track);
  }

  @override
  bool shouldRepaint(_TapePainter old) =>
      old.turn != turn || old.progress != progress || old.title != title;
}

// ------------------------------------------------------------- 4. Spinning ring

/// The cover as a record that turns while it plays, with a thin red ring
/// round it for how far the song has gone.
class _RingBody extends StatelessWidget {
  final _Pure look;
  const _RingBody({required this.look});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(children: [
        const _NotificationWarning(),
        const Spacer(),
        Flexible(
          flex: 8,
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: _Turning(
                round: const Duration(seconds: 12),
                builder: (context, turn, p) => CustomPaint(
                  painter: _RingPainter(progress: p, look: look),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Transform.rotate(
                      angle: turn * 2 * math.pi,
                      child: Stack(alignment: Alignment.center, children: [
                        Column(children: [
                          _Art(circle: true, elevation: 0, grey: look.greyCover),
                        ]),
                        // The hole in the middle of a record.
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: look.bg,
                            shape: BoxShape.circle,
                            border: Border.all(color: look.track, width: 2),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        _PureTitle(look: look, size: 22, weight: FontWeight.w700, centre: true),
        const SizedBox(height: 6),
        _SeekBar(color: _orbitRed, timeColor: look.mute),
        _OrbitBar(look: look),
        const SizedBox(height: 6),
        _OrbitFoot(look: look),
        const Spacer(),
      ]),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final _Pure look;
  _RingPainter({required this.progress, required this.look});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 4;
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = look.track);
    canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2,
        progress * 2 * math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = _orbitRed);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}
