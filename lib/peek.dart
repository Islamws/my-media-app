import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';

import 'diagnostics.dart';
import 'resume_store.dart' show DebugLog;
import 'editor/editor_native.dart' show mediaInfo;
import 'nav_bar.dart';

import 'editor/editor_native.dart' show videoPoster;
import 'file_ops.dart' show renameTo;
import 'library.dart' as lib show baseName, player;
import 'photo_display.dart';
import 'song_actions.dart' show askName;

/// One row in the peek's action menu.
class PeekAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  const PeekAction(this.icon, this.label, this.onTap, {this.danger = false});
}

/// A quick look at a photo or video: the picture large, the actions under it,
/// without opening the viewer. Tapping outside or pressing back closes it.
///
/// The picture comes from the same small copy the grid already made, so the
/// peek is instant instead of decoding the full photo again.
Future<void> showMediaPeek(
  BuildContext context, {
  required String path,
  required String title,
  String? subtitle,
  bool video = false,
  required List<PeekAction> actions,
  List<PeekAction> more = const [],
  Future<void> Function()? onMore,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => PeekSheet(
      path: path,
      title: title,
      subtitle: subtitle,
      video: video,
      actions: actions,
      more: more,
      onMore: onMore,
    ),
  );
}

/// The peek itself: the picture, its name, and the actions under it.
class PeekSheet extends StatefulWidget {
  final String path;
  final String title;
  final String? subtitle;
  final bool video;
  final List<PeekAction> actions;
  final List<PeekAction> more;
  final Future<void> Function()? onMore;

  const PeekSheet({
    super.key,
    required this.path,
    required this.title,
    this.subtitle,
    this.video = false,
    required this.actions,
    this.more = const [],
    this.onMore,
  });

  @override
  State<PeekSheet> createState() => _PeekSheetState();
}

class _PeekSheetState extends State<PeekSheet> {
  double? _ratio; // width / height of the picture, once it is known

  @override
  void initState() {
    super.initState();
    _measure();
  }

  /// The card is shaped by the picture, so its size has to be known before it
  /// is laid out. A cheap half-size decode is enough for the shape.
  Future<void> _measure() async {
    double? ratio;
    if (widget.video) {
      try {
        final i = await mediaInfo(widget.path);
        if (i.width > 0 && i.height > 0) ratio = i.width / i.height;
      } catch (_) {}
    } else {
      try {
        final bytes = await File(widget.path).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
        final frame = await codec.getNextFrame();
        if (frame.image.height > 0) {
          ratio = frame.image.width / frame.image.height;
        }
        frame.image.dispose();
        codec.dispose();
      } catch (_) {}
    }
    if (!mounted || ratio == null || ratio <= 0) return;
    setState(() => _ratio = ratio);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final scheme = Theme.of(context).colorScheme;
    final path = widget.path;
    final title = widget.title;
    final subtitle = widget.subtitle;
    final actions = widget.actions;
    final more = widget.more;
    final onMore = widget.onMore;
    final video = widget.video;

    // The actions are the app's own floating bar: same frosted pill, same
    // radius, same icon-over-label items at equal spacing.
    final items = <NavItem>[
      for (final a in actions) NavItem(a.icon, a.icon, a.label),
      if (more.isNotEmpty || onMore != null)
        const NavItem(Icons.more_horiz, Icons.more_horiz, 'More'),
    ];

    Future<void> pick(int i) async {
      final navigator = Navigator.of(context);
      if (i < actions.length) {
        navigator.pop();
        actions[i].onTap();
        return;
      }
      if (onMore != null) {
        navigator.pop();
        await onMore();
        return;
      }
      final picked = await _pickMore(context, more);
      if (picked == null) return;
      navigator.pop();
      picked.onTap();
    }

    return LayoutBuilder(builder: (context, box) {
      final available = box.maxHeight.isFinite ? box.maxHeight : size.height;
      const nameHeight = 54.0;
      final pillHeight = FloatingNavBar.height + 18;
      // The card and its bar must fit in the room above the app's bottom bar,
      // whatever shape the picture is: a portrait clip gives up preview height
      // instead of pushing the bar down onto the nav.
      final navClearance =
          FloatingNavBar.height + 16 + MediaQuery.paddingOf(context).bottom;
      // The picture keeps its own shape and takes what is left after the name
      // and the bar, so the card is never taller than the screen and never
      // stretched to fill it.
      final maxWidth = size.width - 32;
      final maxHeight =
          (available - navClearance - nameHeight - pillHeight - 12)
              .clamp(96.0, size.height);
      final ratio = _ratio ?? 4 / 3;
      var w = maxWidth;
      var h = w / ratio;
      if (h > maxHeight) {
        h = maxHeight;
        w = h * ratio;
      }
      // Centred in the screen, with the empty space above still closing the
      // peek when it is tapped, the way the dark area outside a sheet does.
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).maybePop(),
        child: Center(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, navClearance),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: w,
                  child: Material(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(24),
                    // No clip here on purpose: a rounded clip over a Texture is
                    // composited through an offscreen layer, and on some phones
                    // that turns the video black while the player keeps
                    // running. The corners are masked below instead, which
                    // paints the same shape without touching the texture.
                    clipBehavior: Clip.none,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: h,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Container(
                                color: scheme.surfaceContainerHighest,
                                child: video
                                    ? _VideoPeek(path: path, width: w)
                                    : SmartPhoto(
                                        path,
                                        fit: BoxFit.cover,
                                        cacheWidth: (w * dpr).round(),
                                        onError: _PeekBroken(
                                            title: title,
                                            subtitle: subtitle,
                                            scheme: scheme),
                                      ),
                              ),
                              // The rounded corners, painted on top rather
                              // than clipped, so the video keeps its texture.
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: CustomPaint(
                                    painter: _CornerMask(
                                        radius: 24,
                                        color: scheme.surfaceContainerHigh),
                                  ),
                                ),
                              ),
                              // Anything he has to tap inside a peek has to be
                              // above the scrim, so the Report button travels
                              // with the card rather than sitting in the bar
                              // behind it.
                              Positioned(
                                top: 6,
                                right: 6,
                                child: ValueListenableBuilder<bool>(
                                  valueListenable: reportButtonVisible,
                                  builder: (context, on, _) => on
                                      ? Material(
                                          color: Colors.black45,
                                          shape: const CircleBorder(),
                                          clipBehavior: Clip.antiAlias,
                                          child: const ReportAction(
                                              color: Colors.white, size: 20),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.95),
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600)),
                              if (subtitle != null && subtitle.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.65),
                                          fontSize: 12)),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: w,
                  child: FloatingActionPill(items: items, onTap: pick),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  /// The rest of the actions, in their own sheet.
  Future<PeekAction?> _pickMore(
      BuildContext context, List<PeekAction> actions) {
    final scheme = Theme.of(context).colorScheme;
    return showModalBottomSheet<PeekAction>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // A report must never depend on a setting he cannot find: the
              // card that is broken is exactly where he needs to send one.
              ListTile(
                leading: Icon(Icons.bug_report_outlined, color: scheme.onSurfaceVariant),
                title: const Text('Report a problem'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await showDiagnostics(context);
                },
              ),
              const Divider(height: 1),
              for (final action in actions)
                ListTile(
                  leading: Icon(action.icon,
                      color: action.danger ? scheme.error : null),
                  title: Text(action.label,
                      style: action.danger
                          ? TextStyle(color: scheme.error)
                          : null),
                  onTap: () => Navigator.pop(ctx, action),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The video itself, playing quietly inside the peek: it starts by itself,
/// loops while the peek is open, and its player is thrown away when the peek
/// closes so no sound is left running.
class _VideoPeek extends StatefulWidget {
  final String path;
  final double width;
  const _VideoPeek({required this.path, required this.width});

  @override
  State<_VideoPeek> createState() => _VideoPeekState();
}

class _VideoPeekState extends State<_VideoPeek> {
  mk.Player? _player;
  VideoController? _controller;
  bool _muted = true;
  String _poster = '';
  bool _failed = false;
  bool _playing = false;
  /// The position the player has reached. A player can say it is playing while
  /// the picture has not moved yet, so the poster stays until this advances.
  int _posMs = 0;
  bool _restarted = false;
  /// The second attempt draws without the hardware path. A player that never
  /// moves off position zero has usually got no usable output, and this is the
  /// other output to try.
  bool _software = false;
  int _gen = 0;
  Timer? _playCheck;
  final List<StreamSubscription> _subs = [];

  void _log(String m) => DebugLog.add('peek-video: $m');

  @override
  void initState() {
    super.initState();
    _log('start ${widget.path} cardWidth=${widget.width.round()}');
    videoPoster(widget.path).then((p) {
      if (mounted && p.image.isNotEmpty) setState(() => _poster = p.image);
    });
    // The surface is made now; the file is opened one frame later, because
    // media_kit creates its platform surface on the next frame and a file
    // opened before that plays with no picture at all.
    try {
      final player = mk.Player();
      _player = player;
      _controller = _controllerFor(player);
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    } catch (_) {
      _failed = true;
    }
  }

  Future<void> _start() async {
    final player = _player;
    final controller = _controller;
    if (player == null || !mounted) return;
    // A rebuild throws the old player away; anything still in flight for it
    // must not touch the new one.
    final gen = ++_gen;
    try {
      // The surface first, exactly as the feed does it: a file opened before
      // the surface exists plays with no picture.
      // The file is opened whether or not the surface has reported itself: a
      // surface that never arrives must not hold playback hostage, and it
      // attaches on its own when it is ready. The wait is bounded for the same
      // reason.
      // The texture only exists once there is a video track, so the file has
      // to be opened first and the surface waited for afterwards. Waiting for
      // the id before the open is a deadlock, and it cost a build.
      _log('opening with id=${controller?.id.value} '
          'rect=${controller?.rect.value}');
      _log('poster ${_poster.isEmpty ? 'none' : 'shown'}, opening now');
      _subs.add(player.stream.error.listen((e) {
        ErrorLog.add('peek video error: $e');
      }));
      _subs.add(player.stream.position.listen((p) {
        if (!mounted) return;
        _posMs = p.inMilliseconds;
        // The first real picture: the poster steps aside here, not when the
        // player merely says it is playing.
        if (_playing && _posMs > 400) setState(() {});
      }));
      _subs.add(player.stream.playing.listen((v) {
        if (!mounted) return;
        if (v != _playing) {
          _log('playing=$v');
          setState(() => _playing = v);
        }
      }));
      // The same sequence the full player uses, in the same order, because
      // that is the one that is known to run on his phone: quiet first, open
      // with play, then ask once more, then leave it alone. The peek used to
      // add a playlist loop and keep re-asking every 400ms, and a player that
      // is nagged while it loads can sit on its first frame forever.
      await player.setVolume(0); // a peek is quiet by default
      if (!mounted || gen != _gen) return;
      await player.open(mk.Media(widget.path), play: true);
      if (!mounted || gen != _gen) return;
      _log('opened, playing=${player.state.playing}');
      await player.play();
      final native = player.platform;
      if (native is mk.NativePlayer) {
        try {
          await native.setProperty('secondary-sid', 'no');
        } catch (_) {}
      }
      // Loop the clip by hand, since the playlist loop is gone.
      _subs.add(player.stream.completed.listen((done) {
        if (done && mounted) player.seek(Duration.zero);
      }));
      _keepPlaying();
      // A seek is the cheapest way to make a stuck player re-evaluate its
      // output; it also moves a file that opened on a frame it cannot show.
      Future<void>.delayed(const Duration(milliseconds: 1500), () {
        if (!mounted || gen != _gen) return;
        if (player.state.position.inMilliseconds == 0 && player.state.playing) {
          _log('still at zero after 1.5s, nudging with a seek');
          player.seek(const Duration(milliseconds: 1));
        }
      });
      // Four seconds with the picture still at zero is not a slow file: it is
      // a player with no working output. Rebuild it on the other one.
      Future<void>.delayed(const Duration(seconds: 4), () {
        if (!mounted || gen != _gen) return;
        if (_software) return;
        if (player.state.position.inMilliseconds == 0 && player.state.playing) {
          _log('still at zero after 4s, retrying without hardware rendering');
          _restart(software: true);
        }
      });
      for (final ms in [800, 2000, 4000]) {
        Future<void>.delayed(Duration(milliseconds: ms), () {
          if (!mounted) return;
          _log('at ${ms}ms playing=${player.state.playing} '
              'pos=${player.state.position.inMilliseconds} '
              'dur=${player.state.duration.inMilliseconds} '
              'size=${player.state.width}x${player.state.height} '
              'buffering=${player.state.buffering} '
              'id=${_controller?.id.value} rect=${_controller?.rect.value}');
        });
      }
    } catch (e, st) {
      if (!mounted || gen != _gen) return;
      ErrorLog.add('peek video failed to open: $e', st);
      setState(() => _failed = true);
    }
  }

  void _keepPlaying() {
    _playCheck?.cancel();
    var tries = 0;
    // A 1.4 GB clip can take far longer than five seconds to deliver its first
    // frame, and giving up early is what leaves a card that never starts.
    var limit = 12;
    try {
      if (File(widget.path).lengthSync() > 300 * 1024 * 1024) limit = 60;
    } catch (_) {}
    // Two seconds apart, twice: enough for a slow file, not enough to fight
    // a player that is still loading.
    _playCheck = Timer.periodic(const Duration(seconds: 2), (t) async {
      final player = _player;
      if (!mounted || player == null) {
        t.cancel();
        return;
      }
      if (player.state.playing) {
        t.cancel();
        return;
      }
      // No length gate: a big file can sit loading for a while, and a play
      // asked for then is simply applied when it is ready.
      await player.play();
      // If asking is not enough, the surface itself is suspect: make a fresh
      // player and surface once, now that the sheet has finished sliding in,
      // and try the file again.
      if (tries == 2 && !_restarted) {
        t.cancel();
        _restart();
        return;
      }
      if (++tries >= limit) t.cancel();
    });
  }

  VideoController _controllerFor(mk.Player player) => VideoController(
        player,
        configuration:
            VideoControllerConfiguration(enableHardwareAcceleration: !_software),
      );

  Future<void> _restart({bool software = false}) async {
    if (_restarted) return;
    _restarted = true;
    if (software) _software = true;
    _log('restart: still not playing, building a new surface '
        '(software=$_software)');
    _playCheck?.cancel();
    final old = _player;
    _player = null;
    _controller = null;
    try {
      old?.dispose();
    } catch (_) {}
    if (!mounted) return;
    final player = mk.Player();
    setState(() {
      _player = player;
      _controller = _controllerFor(player);
    });
    await _start();
  }

  Future<void> _toggleSound() async {
    final player = _player;
    if (player == null) return;
    final muted = !_muted;
    setState(() => _muted = muted);
    try {
      if (!muted) {
        // One sound at a time: the music player steps aside.
        await lib.player.pause();
      }
      await player.setVolume(muted ? 0 : 100);
    } catch (_) {}
  }

  @override
  void dispose() {
    _playCheck?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    _player = null;
    _controller = null;
    super.dispose();
  }

  /// True once the picture is actually moving, not merely once the player
  /// says it is playing.
  bool get _live => _playing && _posMs > 400;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final controller = _controller;
    final video = controller == null || _failed
        ? null
        : _PeekTexture(controller: controller);
    return Stack(
      fit: StackFit.expand,
      children: [
        // The poster is only a stand-in until the video really runs. Leaving it
        // underneath a dead texture is what made a frozen card look like a
        // video's first frame.
        if (_poster.isNotEmpty && !_live)
          SmartPhoto(_poster, fit: BoxFit.cover)
        else if (video == null)
          Center(
            child: Icon(Icons.movie_outlined,
                size: 48, color: scheme.onSurfaceVariant),
          ),
        if (video != null) RepaintBoundary(child: video),
        // Nothing to look at yet: say so instead of showing a black card that
        // looks broken. A big clip can take a while to put its first frame up.
        if (!_live && _poster.isEmpty)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.play_circle_outline,
                    size: 26, color: Colors.white.withValues(alpha: 0.7)),
                const SizedBox(height: 8),
                Text('Starting...',
                    style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.8))),
              ],
            ),
          ),
        Positioned(
          right: 8,
          bottom: 8,
          child: Material(
            color: Colors.black.withValues(alpha: 0.45),
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: _muted ? 'Sound on' : 'Sound off',
              icon: Icon(_muted ? Icons.volume_off : Icons.volume_up,
                  color: Colors.white, size: 20),
              onPressed: _toggleSound,
            ),
          ),
        ),
      ],
    );
  }
}

class _PeekBroken extends StatelessWidget {
  final String title;
  final String? subtitle;
  final ColorScheme scheme;
  const _PeekBroken({required this.title, this.subtitle, required this.scheme});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.image_outlined,
                size: 40, color: scheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

String _size(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String _date(DateTime d) =>
    '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// The details of one file: where it is, how big, when it changed, and for a
/// picture its size in pixels.
Future<void> showFileDetails(BuildContext context, String path) async {
  String size = '';
  String when = '';
  int bytes = 0;
  try {
    final stat = await File(path).stat();
    bytes = stat.size;
    size = _size(stat.size);
    when = _date(stat.modified);
  } catch (_) {}
  final folder =
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : path;
  String pixels = '';
  if (!path.toLowerCase().endsWith('.heic') &&
      bytes > 0 &&
      bytes < 24 * 1024 * 1024) {
    try {
      final probe = await displayCopyOf(path, max: 64);
      if (probe != null) {
        final bytesList = await File(probe).readAsBytes();
        final image = await decodeImageFromList(bytesList);
        pixels = '${image.width} x ${image.height}';
        image.dispose();
      }
    } catch (_) {}
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Details'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _DetailRow('Name', lib.baseName(path)),
            if (pixels.isNotEmpty) _DetailRow('Size in pixels', pixels),
            if (size.isNotEmpty) _DetailRow('File size', size),
            if (when.isNotEmpty) _DetailRow('Changed', when),
            _DetailRow('Folder', folder),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          SelectableText(value, style: const TextStyle(fontSize: 14)),
        ],
      ),
    );
  }
}

/// Asks for a new name and renames the file. Returns the new path, or null.
Future<String?> renameMedia(BuildContext context, String path) async {
  final name = await askName(context, 'Rename', lib.baseName(path), 'Rename');
  if (name == null || name.trim().isEmpty) return null;
  final wanted = name.trim();
  if (wanted == lib.baseName(path)) return null;
  try {
    final to = await renameTo(path, wanted);
    return to;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text("Couldn't rename: $e")));
    }
    return null;
  }
}

/// Paints the four corner wedges of a rounded rectangle in the card's own
/// colour, so a card can have rounded corners without clipping the video
/// texture underneath.
class _CornerMask extends CustomPainter {
  final double radius;
  final Color color;
  const _CornerMask({required this.radius, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rounded = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final square = Path()..addRect(rect);
    canvas.drawPath(
      Path.combine(PathOperation.difference, square, rounded),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_CornerMask old) =>
      old.radius != radius || old.color != color;
}

/// The card's own picture: the player's texture drawn directly, with nothing
/// between it and the card. media_kit's Video widget decides for itself when
/// to show the texture (it hides it until the player reports a width and a
/// height), and when that decision goes wrong the card is simply black with no
/// way to tell why. Here the id and the rect are read from the controller on
/// every change, and what was used is written to the report.
class _PeekTexture extends StatefulWidget {
  final VideoController controller;
  const _PeekTexture({required this.controller});

  @override
  State<_PeekTexture> createState() => _PeekTextureState();
}

class _PeekTextureState extends State<_PeekTexture> {
  int? _lastId;
  Rect? _lastRect;

  void _note(int? id, Rect? rect) {
    if (id == _lastId && rect == _lastRect) return;
    _lastId = id;
    _lastRect = rect;
    DebugLog.add('peek-video: texture id=$id rect=$rect');
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int?>(
      valueListenable: widget.controller.id,
      builder: (context, id, _) => ValueListenableBuilder<Rect?>(
        valueListenable: widget.controller.rect,
        builder: (context, rect, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _note(id, rect);
          });
          if (id == null || rect == null || rect.width < 1 || rect.height < 1) {
            return const SizedBox.expand();
          }
          return FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: rect.width,
              height: rect.height,
              child: Texture(
                textureId: id,
                filterQuality: FilterQuality.medium,
              ),
            ),
          );
        },
      ),
    );
  }
}
