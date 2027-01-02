part of 'video_player_page.dart';

/// The glass the new looks draw their buttons on: dark and see-through,
/// without a blur, so the video under it costs nothing extra to draw.
const _glassFill = Color(0xB3161620);
const _glassEdge = Color(0x1FFFFFFF);

/// One labelled strip of the file's quality: 1080p, H.265, HDR10…
class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);

  @override
  Widget build(BuildContext context) {
    final hdr = text.startsWith('HDR') || text == 'HLG' || text.contains('Dolby');
    final big = text == '4K' || text == '8K';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: hdr
            ? const Color(0xFFF5C542)
            : big
                ? const Color(0xFFE5252A)
                : const Color(0x24FFFFFF),
        borderRadius: BorderRadius.circular(5),
        border: hdr || big ? null : Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Text(text,
          textDirection: TextDirection.ltr,
          style: TextStyle(
              color: hdr ? Colors.black : Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4)),
    );
  }
}

/// A seek line drawn by hand: thin or thick, in any colour, with a tick at
/// every chapter. Tap or drag anywhere on it.
class _SeekLine extends StatefulWidget {
  final mk.Player vp;
  final Color accent;
  final double thickness;
  final List<int> chapters; // ms
  final bool remaining; // the end shows the time left, "-29:44"
  final void Function(Duration) onSeek;
  final VoidCallback onTouch;
  final List<SubtitleCue> cues; // a mark for every line; its words while dragging
  final int? abA, abB; // the part that repeats, ms
  const _SeekLine({
    this.cues = const [],
    this.abA,
    this.abB,
    required this.vp,
    required this.accent,
    required this.onSeek,
    required this.onTouch,
    this.thickness = 5,
    this.chapters = const [],
    this.remaining = false,
  });

  @override
  State<_SeekLine> createState() => _SeekLineState();
}

class _SeekLineState extends State<_SeekLine> {
  double? _drag; // 0..1 while his finger is on it

  @override
  Widget build(BuildContext context) {
    const time = TextStyle(color: Colors.white, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]);
    return StreamBuilder<Duration>(
      stream: widget.vp.stream.duration,
      initialData: widget.vp.state.duration,
      builder: (context, ds) => StreamBuilder<Duration>(
        stream: widget.vp.stream.position,
        initialData: widget.vp.state.position,
        builder: (context, ps) {
          final dur = ds.data ?? Duration.zero;
          final pos = ps.data ?? Duration.zero;
          final total = dur.inMilliseconds;
          final p = _drag ?? (total <= 0 ? 0.0 : (pos.inMilliseconds / total).clamp(0.0, 1.0));
          final shown = total <= 0 ? pos : Duration(milliseconds: (total * p).round());
          final end = widget.remaining && total > 0 ? '-${_fmt(dur - shown)}' : _fmt(dur);
          return Directionality(
            textDirection: TextDirection.ltr,
            child: Row(children: [
              Text(_fmt(shown), style: time),
              const SizedBox(width: 12),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  final w = box.maxWidth;
                  double at(Offset o) => (o.dx / w).clamp(0.0, 1.0);
                  void done() {
                    final to = _drag;
                    setState(() => _drag = null);
                    if (to != null && total > 0) widget.onSeek(Duration(milliseconds: (total * to).round()));
                  }

                  final said = _drag == null || total <= 0 ? null : cueAt(widget.cues, (total * _drag!).round());
                  return Stack(clipBehavior: Clip.none, children: [
                    GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) {
                      widget.onTouch();
                      setState(() => _drag = at(d.localPosition));
                    },
                    onTapUp: (_) => done(),
                    onHorizontalDragStart: (d) {
                      widget.onTouch();
                      setState(() => _drag = at(d.localPosition));
                    },
                    onHorizontalDragUpdate: (d) => setState(() => _drag = at(d.localPosition)),
                    onHorizontalDragEnd: (_) => done(),
                    child: SizedBox(
                      height: 32,
                      child: CustomPaint(
                        painter: _SeekPainter(
                          progress: p.toDouble(),
                          accent: widget.accent,
                          thickness: _drag == null ? widget.thickness : widget.thickness + 2,
                          ticks: [
                            if (total > 0)
                              for (final c in widget.chapters)
                                if (c > 0 && c < total) c / total
                          ],
                          marks: SeekMarks(total: total, cues: widget.cues, abA: widget.abA, abB: widget.abB),
                        ),
                      ),
                    ),
                  ),
                    if (said != null) seekBubble(said.text, (_drag ?? 0) * w, w),
                  ]);
                }),
              ),
              const SizedBox(width: 12),
              Text(end, style: time),
            ]),
          );
        },
      ),
    );
  }
}

class _SeekPainter extends CustomPainter {
  final double progress, thickness;
  final Color accent;
  final List<double> ticks;
  final SeekMarks marks;
  _SeekPainter({required this.progress, required this.accent, required this.thickness, required this.ticks,
      this.marks = const SeekMarks()});

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final r = Radius.circular(thickness / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, y - thickness / 2, size.width, thickness), r),
        Paint()..color = const Color(0x40FFFFFF));
    marks.paintBand(canvas, size.width, y, thickness, accent);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, y - thickness / 2, size.width * progress, thickness), r),
        Paint()..color = accent);
    marks.paintLines(canvas, size.width, y + thickness / 2 + 3);
    for (final t in ticks) {
      canvas.drawRect(
          Rect.fromLTWH(size.width * t - 1.5, y - thickness / 2 - 1, 3, thickness + 2), Paint()..color = Colors.black);
    }
    canvas.drawCircle(Offset(size.width * progress, y), thickness + 4, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_SeekPainter old) =>
      old.progress != progress || old.thickness != thickness || old.ticks.length != ticks.length ||
      !old.marks.same(marks);
}

/// What the seek line shows besides the progress: a short tick under it for
/// every subtitle line, and the part that repeats as a lighter band.
class SeekMarks {
  final int total;
  final List<SubtitleCue> cues;
  final int? abA, abB;
  const SeekMarks({this.total = 0, this.cues = const [], this.abA, this.abB});

  bool same(SeekMarks o) => o.total == total && identical(o.cues, cues) && o.abA == abA && o.abB == abB;

  void paintBand(Canvas canvas, double width, double y, double thickness, Color accent) {
    if (total <= 0 || abA == null) return;
    final a = (abA! / total).clamp(0.0, 1.0) * width;
    final b = abB == null ? a : (abB! / total).clamp(0.0, 1.0) * width;
    canvas.drawRect(Rect.fromLTRB(a, y - thickness / 2 - 3, b < a + 3 ? a + 3 : b, y + thickness / 2 + 3),
        Paint()..color = accent.withValues(alpha: 0.35));
    final edge = Paint()..color = Colors.white;
    canvas.drawRect(Rect.fromLTWH(a - 1, y - thickness / 2 - 5, 2, thickness + 10), edge);
    if (abB != null) canvas.drawRect(Rect.fromLTWH(b - 1, y - thickness / 2 - 5, 2, thickness + 10), edge);
  }

  void paintLines(Canvas canvas, double width, double top) {
    if (total <= 0 || cues.isEmpty) return;
    final paint = Paint()..color = const Color(0x73FFFFFF);
    var last = -10.0;
    for (final c in cues) {
      final x = (c.startMs / total).clamp(0.0, 1.0) * width;
      if (x - last < 2) continue; // lines closer than a pixel or two share a mark
      canvas.drawRect(Rect.fromLTWH(x, top, 1, 4), paint);
      last = x;
    }
  }
}

/// The words said at the point his finger is on, just above the seek line.
Widget seekBubble(String text, double x, double width) {
  const half = 130.0;
  final left = width <= half * 2 ? width / 2 : x.clamp(half, width - half);
  return Positioned(
    left: left - half,
    width: half * 2,
    bottom: 36,
    child: IgnorePointer(
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: const Color(0xE6161620), borderRadius: BorderRadius.circular(8)),
          child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 13)),
        ),
      ),
    ),
  );
}

extension _Looks on _VideoPlayerPageState {
  Widget _lookOverlay() => switch (VideoPrefs.look) {
        VideoLook.classic => _controlsOverlay(),
        VideoLook.capsules => _capsules(),
        VideoLook.calm => _calm(),
        VideoLook.cinema => _cinema(),
        VideoLook.sides => _sides(),
      };

  String get _videoTitle => titleOf(baseName(widget.paths[_index.clamp(0, widget.paths.length - 1)]));

  /// Every tap on the controls keeps them up a while longer.
  VoidCallback _keep(VoidCallback f) => () {
        _scheduleHide();
        f();
      };

  Widget _badges({bool short = false, bool centre = false}) {
    final info = _info;
    if (!VideoPrefs.badges || info == null) return const SizedBox.shrink();
    final list = info.badges(short: short);
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        alignment: centre ? WrapAlignment.center : WrapAlignment.start,
        spacing: 5,
        runSpacing: 4,
        children: [for (final b in list) _Badge(b)],
      ),
    );
  }

  Widget _glass({required Widget child, double radius = 23, EdgeInsets? padding}) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: _glassFill,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: _glassEdge),
        ),
        child: child,
      );

  /// A round glass button with an icon, or a capsule with a few words.
  Widget _pill({IconData? icon, String? text, required String tip, required VoidCallback onTap}) => Tooltip(
        message: tr(tip),
        child: Material(
          color: _glassFill,
          shape: const StadiumBorder(side: BorderSide(color: _glassEdge)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: _keep(onTap),
            child: SizedBox(
              height: 44,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: text == null ? 11 : 15),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) Icon(icon, color: Colors.white, size: 21),
                  if (icon != null && text != null) const SizedBox(width: 7),
                  if (text != null)
                    Text(text, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _round(IconData icon, double size, String tip, VoidCallback onTap, {bool glass = true}) => Tooltip(
        message: tr(tip),
        child: Material(
          color: glass ? _glassFill : Colors.transparent,
          shape: CircleBorder(side: glass ? const BorderSide(color: _glassEdge) : BorderSide.none),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _keep(onTap),
            child: SizedBox(width: size, height: size, child: Icon(icon, color: Colors.white, size: size * 0.5)),
          ),
        ),
      );

  /// Play or pause, drawn three ways.
  Widget _playButton(double size, {String style = 'glass'}) => StreamBuilder<bool>(
        stream: _vp.stream.playing,
        initialData: _vp.state.playing,
        builder: (context, s) {
          final playing = s.data ?? false;
          final icon = playing ? Icons.pause_rounded : Icons.play_arrow_rounded;
          final white = style == 'white';
          return Material(
            color: white ? Colors.white : (style == 'ring' ? const Color(0x22FFFFFF) : _glassFill),
            shape: CircleBorder(
                side: style == 'ring'
                    ? const BorderSide(color: Color(0xB3FFFFFF), width: 2)
                    : (white ? BorderSide.none : const BorderSide(color: _glassEdge))),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _keep(_vp.playOrPause),
              child: SizedBox(
                  width: size,
                  height: size,
                  child: Icon(icon, size: size * 0.56, color: white ? Colors.black : Colors.white)),
            ),
          );
        },
      );

  Widget _seek(Color accent, {double thickness = 5, bool remaining = false, bool chapters = true}) => _SeekLine(
        vp: _vp,
        accent: accent,
        thickness: thickness,
        remaining: remaining,
        chapters: chapters ? [for (final c in _chapters ?? const <VideoPoint>[]) c.ms] : const [],
        cues: _cues,
        abA: _abA,
        abB: _abB,
        onTouch: () => _hideTimer?.cancel(),
        onSeek: (t) {
          _scheduleHide();
          _userSeek(t);
        },
      );

  Widget _speedPill() => StreamBuilder<double>(
        stream: _vp.stream.rate,
        initialData: _vp.state.rate,
        builder: (context, s) =>
            _pill(icon: Icons.speed_rounded, text: '${s.data ?? 1.0}×', tip: 'Playback speed', onTap: _pickSpeed),
      );

  Widget _clockPill() => StreamBuilder<int>(
        stream: Stream.periodic(const Duration(seconds: 20), (i) => i),
        builder: (context, _) {
          final now = TimeOfDay.now();
          final text = '${now.hourOfPeriod == 0 ? 12 : now.hourOfPeriod}:${now.minute.toString().padLeft(2, '0')}';
          return IgnorePointer(child: _pill(icon: Icons.schedule_rounded, text: text, tip: 'Time', onTap: () {}));
        },
      );

  Future<void> _jumpChapter(int dir) async {
    _chapters ??= await _nativeChapters();
    final list = [for (final c in _chapters!) c.ms]..sort();
    final now = _vp.state.position.inMilliseconds;
    int? to;
    if (dir > 0) {
      for (final c in list) {
        if (c > now + 1000) {
          to = c;
          break;
        }
      }
    } else {
      for (final c in list.reversed) {
        if (c < now - 3000) {
          to = c;
          break;
        }
      }
      to ??= 0;
    }
    if (to != null) _userSeek(Duration(milliseconds: to));
  }

  Widget _shade({required bool top, double height = 150}) => Positioned(
        top: top ? 0 : null,
        bottom: top ? null : 0,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: Container(
            height: height,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                end: top ? Alignment.bottomCenter : Alignment.topCenter,
                colors: const [Color(0xB3000000), Colors.transparent],
              ),
            ),
          ),
        ),
      );

  Widget _titleText(double size) => Text(_videoTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: Colors.white, fontSize: size, fontWeight: FontWeight.w700));

  // ------------------------------------------------------------ 1. Capsules

  Widget _capsules() {
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth > 640;
      return SafeArea(
        child: Stack(children: [
          _shade(top: true),
          _shade(top: false, height: 200),
          // Right padding leaves the Report button its corner.
          Positioned(
            top: 10,
            left: 14,
            right: 50,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _round(Icons.arrow_back_rounded, 44, 'Back', () => Navigator.of(context).pop()),
              const SizedBox(width: 8),
              Flexible(
                child: _glass(
                  radius: 18,
                  padding: const EdgeInsets.fromLTRB(14, 7, 14, 8),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [_titleText(15), _badges(short: !wide)]),
                ),
              ),
              const SizedBox(width: 8),
              if (wide) ...[
                _pill(text: _info?.hardware == false ? 'SW' : 'HW', tip: 'Decoder', onTap: _pickDecoder),
                const SizedBox(width: 6),
                _pill(icon: Icons.music_note_rounded, tip: 'Audio track', onTap: _pickAudio),
                const SizedBox(width: 6),
              ],
              _pill(icon: Icons.subtitles_rounded, tip: 'Subtitles', onTap: _pickSubtitle),
              const SizedBox(width: 6),
              _pill(icon: Icons.info_outline_rounded, tip: 'Video info', onTap: _showInfo),
              const SizedBox(width: 2),
              _moreMenu(),
            ]),
          ),
          Center(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _round(Icons.skip_previous_rounded, 58, 'Previous', _prev),
              const SizedBox(width: 24),
              _playButton(80),
              const SizedBox(width: 24),
              _round(Icons.skip_next_rounded, 58, 'Next', _next),
            ]),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 8,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _pill(icon: Icons.lock_rounded, tip: 'Lock the controls', onTap: _lockControls),
                  const SizedBox(width: 6),
                  _pill(icon: Icons.screen_rotation_rounded, tip: 'Rotate', onTap: _rotate),
                  const SizedBox(width: 6),
                  _speedPill(),
                  const SizedBox(width: 6),
                  _clockPill(),
                  SizedBox(width: wide ? box.maxWidth * 0.12 : 16),
                  _pill(text: tr('Previous chapter'), tip: 'Previous chapter', onTap: () => _jumpChapter(-1)),
                  const SizedBox(width: 6),
                  _pill(text: tr('Next chapter'), tip: 'Next chapter', onTap: () => _jumpChapter(1)),
                  const SizedBox(width: 6),
                  _pill(icon: Icons.photo_camera_rounded, tip: 'Save this frame', onTap: _saveFrame),
                  const SizedBox(width: 6),
                  _pill(icon: Icons.aspect_ratio_rounded, tip: 'Fit to screen', onTap: _cycleFit),
                  if (_smallWindowOk) ...[
                    const SizedBox(width: 6),
                    _pill(icon: Icons.picture_in_picture_alt_rounded, tip: 'Small window', onTap: _enterSmallWindow),
                  ],
                ]),
              ),
              const SizedBox(height: 4),
              _seek(const Color(0xFFD9A6FF), remaining: true),
            ]),
          ),
        ]),
      );
    });
  }

  // ------------------------------------------------------------ 2. Calm

  Widget _calm() {
    return SafeArea(
      child: Stack(children: [
        _shade(top: true, height: 130),
        _shade(top: false, height: 110),
        Positioned(
          top: 8,
          left: 8,
          right: 50,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 26),
              tooltip: tr('Back'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [_titleText(17), Opacity(opacity: 0.85, child: _badges(short: true))]),
              ),
            ),
            IconButton(
                icon: const Icon(Icons.subtitles_outlined, color: Colors.white),
                tooltip: tr('Subtitles'),
                onPressed: _keep(_pickSubtitle)),
            IconButton(
                icon: const Icon(Icons.aspect_ratio_rounded, color: Colors.white),
                tooltip: tr('Fit to screen'),
                onPressed: _keep(_cycleFit)),
            IconButton(
                icon: const Icon(Icons.music_note_outlined, color: Colors.white),
                tooltip: tr('Audio track'),
                onPressed: _keep(_pickAudio)),
            _moreMenu(),
          ]),
        ),
        Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _round(Icons.replay_10_rounded, 64, 'Back 10 seconds', () => _seekBy(-10), glass: false),
            const SizedBox(width: 44),
            _playButton(84, style: 'ring'),
            const SizedBox(width: 44),
            _round(Icons.forward_10_rounded, 64, 'Forward 10 seconds', () => _seekBy(10), glass: false),
          ]),
        ),
        Positioned(left: 22, right: 22, bottom: 6, child: _seek(Colors.white, thickness: 3, chapters: false)),
      ]),
    );
  }

  // ------------------------------------------------------------ 3. Cinema panel

  Widget _cinema() {
    return LayoutBuilder(builder: (context, box) {
      final safe = MediaQuery.paddingOf(context);
      Widget tool(IconData i, String tip, VoidCallback f) => IconButton(
          icon: Icon(i, color: Colors.white, size: 22),
          tooltip: tr(tip),
          visualDensity: VisualDensity.compact,
          onPressed: _keep(f));
      return Stack(children: [
        SafeArea(
          child: Stack(children: [
            Positioned(
              top: 10,
              left: 14,
              child: _round(Icons.arrow_back_rounded, 44, 'Back', () => Navigator.of(context).pop()),
            ),
            Positioned(
              top: 10,
              right: 50,
              child: Row(children: [
                if (_smallWindowOk) ...[
                  _round(Icons.picture_in_picture_alt_rounded, 44, 'Small window', _enterSmallWindow),
                  const SizedBox(width: 6),
                ],
                _glass(radius: 22, child: _moreMenu()),
              ]),
            ),
          ]),
        ),
        // The panel runs from one edge of the screen to the other; only what
        // is inside it keeps clear of the notch.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            decoration: const BoxDecoration(
              color: _glassFill,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: _glassEdge)),
            ),
            padding: EdgeInsets.fromLTRB(16 + safe.left, 2, 10 + safe.right, 4 + safe.bottom),
            // One low strip: the seek line, then the title on the left, play
            // in the middle and the tools on the right, all on one row.
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _seek(const Color(0xFF4FC3F7)),
              Row(children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _titleText(15),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FittedBox(fit: BoxFit.scaleDown, child: _badges(short: box.maxWidth < 800)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _round(Icons.skip_previous_rounded, 42, 'Previous', _prev, glass: false),
                _round(Icons.replay_10_rounded, 42, 'Back 10 seconds', () => _seekBy(-10), glass: false),
                const SizedBox(width: 6),
                _playButton(50, style: 'white'),
                const SizedBox(width: 6),
                _round(Icons.forward_10_rounded, 42, 'Forward 10 seconds', () => _seekBy(10), glass: false),
                _round(Icons.skip_next_rounded, 42, 'Next', _next, glass: false),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        tool(Icons.subtitles_rounded, 'Subtitles', _pickSubtitle),
                        tool(Icons.music_note_rounded, 'Audio track', _pickAudio),
                        if (box.maxWidth > 640) ...[
                          tool(Icons.speed_rounded, 'Playback speed', _pickSpeed),
                          tool(Icons.photo_camera_rounded, 'Save this frame', _saveFrame),
                          tool(Icons.info_outline_rounded, 'Video info', _showInfo),
                        ],
                        tool(Icons.aspect_ratio_rounded, 'Fit to screen', _cycleFit),
                        tool(Icons.lock_rounded, 'Lock the controls', _lockControls),
                      ]),
                    ),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      ]);
    });
  }

  // ------------------------------------------------------------ 4. Side rails

  Widget _sides() {
    Widget rail(List<Widget> items) => _glass(
          radius: 30,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
          child: Column(mainAxisSize: MainAxisSize.min, children: items),
        );
    Widget item(IconData i, String tip, VoidCallback f) => _round(i, 50, tip, f, glass: false);
    return SafeArea(
      child: Stack(children: [
        _shade(top: false, height: 120),
        Positioned(
          top: 10,
          left: 14,
          child: _round(Icons.arrow_back_rounded, 44, 'Back', () => Navigator.of(context).pop()),
        ),
        Positioned(
          top: 10,
          left: 70,
          right: 100,
          child: Center(
            child: _glass(
              radius: 18,
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _titleText(15),
                _badges(short: true, centre: true),
              ]),
            ),
          ),
        ),
        Positioned(top: 10, right: 50, child: _glass(radius: 22, child: _moreMenu())),
        Positioned(
          left: 14,
          top: 0,
          bottom: 0,
          child: Center(
            child: rail([
              item(Icons.lock_rounded, 'Lock the controls', _lockControls),
              item(Icons.screen_rotation_rounded, 'Rotate', _rotate),
              item(Icons.aspect_ratio_rounded, 'Fit to screen', _cycleFit),
              item(Icons.speed_rounded, 'Playback speed', _pickSpeed),
              item(VideoPrefs.repeat ? Icons.repeat_one_rounded : Icons.repeat_rounded, 'Repeat this video',
                  _toggleRepeat),
            ]),
          ),
        ),
        Positioned(
          right: 14,
          top: 0,
          bottom: 0,
          child: Center(
            child: rail([
              item(Icons.subtitles_rounded, 'Subtitles', _pickSubtitle),
              item(Icons.music_note_rounded, 'Audio track', _pickAudio),
              item(Icons.photo_camera_rounded, 'Save this frame', _saveFrame),
              item(Icons.info_outline_rounded, 'Video info', _showInfo),
            ]),
          ),
        ),
        Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _round(Icons.skip_previous_rounded, 56, 'Previous', _prev),
            const SizedBox(width: 30),
            _playButton(78),
            const SizedBox(width: 30),
            _round(Icons.skip_next_rounded, 56, 'Next', _next),
          ]),
        ),
        Positioned(left: 90, right: 90, bottom: 6, child: _seek(const Color(0xFFFF8A65))),
      ]),
    );
  }

  // ------------------------------------------------------------ 5. Video info

  /// A panel at the side with what the file is; the video keeps playing.
  Future<void> _showInfo() async {
    _hideTimer?.cancel();
    await _loadInfo();
    if (!mounted) return;
    final info = _info;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Close'),
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, _, __) => SafeArea(
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Material(
              color: const Color(0xF216161D),
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: _VideoInfoPanel(info: info),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, a, _, child) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0.08, 0), end: Offset.zero).animate(a),
          child: child,
        ),
      ),
    );
    _scheduleHide();
  }
}

class _VideoInfoPanel extends StatelessWidget {
  final VideoInfo? info;
  const _VideoInfoPanel({required this.info});

  @override
  Widget build(BuildContext context) {
    final v = info;
    const head = TextStyle(color: Color(0xFF9ECBFF), fontWeight: FontWeight.w700, fontSize: 13.5);
    Widget section(String t) =>
        Padding(padding: const EdgeInsets.only(top: 12, bottom: 2), child: Text(tr(t), style: head));
    Widget row(String k, String value) => value.isEmpty
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0x14FFFFFF)))),
            child: Row(children: [
              Expanded(child: Text(tr(k), style: const TextStyle(color: Color(0xFFCCCCCC), fontSize: 13.5))),
              const SizedBox(width: 12),
              Flexible(
                child: Text(value,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.end,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
              ),
            ]),
          );
    String size(int b) => b <= 0
        ? ''
        : b >= 1 << 30
            ? '${(b / (1 << 30)).toStringAsFixed(2)} GB'
            : '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Text(tr('Video info'),
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800))),
          if (v != null)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: videoInfoText(v)));
                if (context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr('Copied'))));
                }
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(tr('Copy')),
            ),
          IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            tooltip: tr('Close'),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ]),
        if (v == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(tr('The details are not ready yet.'), style: const TextStyle(color: Colors.white70)),
          )
        else ...[
          Text(
              [v.fileName, size(v.fileBytes), if (v.duration > Duration.zero) _fmt(v.duration)]
                  .where((s) => s.isNotEmpty)
                  .join(' · '),
              style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 12.5)),
          if (VideoPrefs.badges) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 5, runSpacing: 4, children: [for (final b in v.badges()) _Badge(b)]),
          ],
          section('Picture'),
          row('Size', v.width > 0 ? '${v.width} × ${v.height}' : ''),
          row('Frame rate', v.fps > 0 ? '${v.fps.toStringAsFixed(v.fps == v.fps.roundToDouble() ? 0 : 3)} fps' : ''),
          row('Codec', v.videoCodec.isEmpty ? '' : shortCodec(v.videoCodec)),
          row(
              'Depth and colour',
              [if (v.bitDepth > 0) '${v.bitDepth}-bit', if (v.hdr.isNotEmpty) v.hdr else if (v.bitDepth > 0) 'SDR']
                  .join(' · ')),
          row(
              'Data rate',
              v.videoKbps > 0
                  ? (v.videoKbps >= 1000 ? '${(v.videoKbps / 1000).toStringAsFixed(1)} Mbps' : '${v.videoKbps} kbps')
                  : ''),
          row('Container', v.format),
          section('Sound'),
          row('Codec', v.audioCodec.isEmpty ? '' : shortCodec(v.audioCodec)),
          row(
              'Channels',
              [
                v.channelsLabel,
                if (v.sampleRate > 0) '${(v.sampleRate / 1000).toStringAsFixed(v.sampleRate % 1000 == 0 ? 0 : 1)} kHz'
              ].where((s) => s.isNotEmpty).join(' · ')),
          row('Data rate', v.audioKbps > 0 ? '${v.audioKbps} kbps' : ''),
          row('Language', v.audioLang),
          if (v.subtitles.isNotEmpty) ...[
            section('Subtitles'),
            row('Tracks', v.subtitles),
          ],
          section('Playback'),
          row('Decoder', v.hardware ? 'Hardware (${v.hwdec})' : 'Software'),
          row('Dropped frames', '${v.dropped}'),
        ],
      ]),
    );
  }
}
