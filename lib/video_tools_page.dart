import 'diagnostics.dart';
import 'media_texture.dart';
import 'resume_store.dart' show DebugLog;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'editor/editor_home.dart' show editVideoNow, pickEditorMedia, isPhotoPath;
import 'editor/editor_model.dart' show EText, paintText, fmtMs, editorDir;
import 'editor/editor_native.dart';
import 'crop_box.dart';
import 'crop_overlay.dart';
import 'library.dart' show baseName, musicLibrary;
import 'storage_roots.dart';
import 'video_compress.dart';
import 'video_page.dart' show videoLibrary;

/// One-tap video tools: cut, compress, crop, MP3, watermark, rotate.
enum VTool { cut, compress, crop, mp3, watermark, unwatermark, rotate }

extension VToolText on VTool {
  String get title => switch (this) {
        VTool.cut => 'Cut video',
        VTool.compress => 'Compress',
        VTool.crop => 'Crop',
        VTool.mp3 => 'Extract MP3',
        VTool.watermark => 'Add watermark',
        VTool.unwatermark => 'Remove watermark',
        VTool.rotate => 'Rotate',
      };
  IconData get icon => switch (this) {
        VTool.cut => Icons.content_cut,
        VTool.compress => Icons.compress,
        VTool.crop => Icons.crop,
        VTool.mp3 => Icons.music_note_outlined,
        VTool.watermark => Icons.branding_watermark_outlined,
        VTool.unwatermark => Icons.auto_fix_off_outlined,
        VTool.rotate => Icons.rotate_90_degrees_cw_outlined,
      };
  String get suffix => switch (this) {
        VTool.cut => 'cut',
        VTool.compress => 'small',
        VTool.crop => 'crop',
        VTool.mp3 => 'audio',
        VTool.watermark => 'mark',
        VTool.unwatermark => 'clean',
        VTool.rotate => 'turned',
      };
}

/// Lets the user choose a tool, then opens it.
Future<void> showVideoTools(BuildContext context, String path) async {
  // The editor is one of the tools now: it opens the same clip and belongs
  // beside the rest of them rather than in the card's own menu.
  final pick = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      // Scrollable, so the tiles never overflow a short screen now that the
      // editor is one of them.
      child: SingleChildScrollView(
        child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Video tools', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            crossAxisCount: 4,
            childAspectRatio: 0.9,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final t in VTool.values)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.pop(ctx, t.name),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: Theme.of(ctx).colorScheme.primaryContainer,
                      child: Icon(t.icon, color: Theme.of(ctx).colorScheme.onPrimaryContainer),
                    ),
                    const SizedBox(height: 6),
                    Text(t.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: const TextStyle(fontSize: 12)),
                  ]),
                ),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.pop(ctx, 'editor'),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Theme.of(ctx).colorScheme.primaryContainer,
                    child: Icon(Icons.movie_edit,
                        color: Theme.of(ctx).colorScheme.onPrimaryContainer),
                  ),
                  const SizedBox(height: 6),
                  const Text('Edit in video editor',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: TextStyle(fontSize: 12)),
                ]),
              ),
            ],
          ),
        ]),
      ),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  if (pick == 'editor') {
    await editVideoNow(context, path);
    return;
  }
  await openVideoTool(context, path, VTool.values.byName(pick));
}

Future<void> openVideoTool(BuildContext context, String path, VTool tool) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => VideoToolPage(path: path, tool: tool)));

class _Box {
  double l, t, r, b; // 0..1 of the picture
  _Box(this.l, this.t, this.r, this.b);
}

class VideoToolPage extends StatefulWidget {
  final String path;
  final VTool tool;
  const VideoToolPage({super.key, required this.path, required this.tool});

  @override
  State<VideoToolPage> createState() => _VideoToolPageState();
}

class _VideoToolPageState extends State<VideoToolPage> {
  static const accent = Color(0xFF00E5CC);
  late final mk.Player _player = mk.Player();
  late final VideoController _video = VideoController(_player);
  MediaInfo? _info;
  int _fileSize = 0;
  Duration _pos = Duration.zero;
  bool _playing = false;
  final _subs = <StreamSubscription>[];

  // cut / mp3
  RangeValues _range = const RangeValues(0, 1);
  bool _removePart = false;
  int _kbps = 192;
  // compress
  int _res = 0; // short side, 0 = same
  int _quality = 1; // 0 high, 1 medium, 2 low
  // crop
  double? _ratio = 9 / 16;
  // Free crop: the kept rect once the user drags it, null while a preset rules.
  CropBox? _cropRect;
  int _cropHandle = -1; // 0 tl, 1 tr, 2 bl, 3 br, 4 inside
  CropBox? _cropGestureBox;
  Offset _cropGestureFocal = Offset.zero;
  // rotate
  int _turn = 0; // 0, 90, 180, 270 clockwise
  bool _flipH = false, _flipV = false;
  // watermark
  bool _markImage = false;
  final _markText = TextEditingController(text: '@');
  int _markColor = 0xFFFFFFFF;
  double _markSize = 0.06;
  double _markOpacity = 0.8;
  Offset _markPos = const Offset(0.85, 0.92);
  String? _logo;
  ui.Image? _logoImg;
  // remove watermark
  final List<_Box> _boxes = [];
  int _selBox = 0;

  VTool get tool => widget.tool;
  int get _dur => _info?.durationMs ?? 0;
  int get _startMs => (_range.start * _dur).round();
  int get _endMs => (_range.end * _dur).round();

  @override
  void initState() {
    super.initState();
    try {
      _fileSize = File(widget.path).lengthSync();
    } catch (_) {}
    _subs.add(_player.stream.position.listen((p) {
      if (!mounted) return;
      setState(() => _pos = p);
      // Play only inside the chosen part.
      if ((tool == VTool.cut && !_removePart || tool == VTool.mp3) &&
          _dur > 0 &&
          p.inMilliseconds >= _endMs &&
          _playing) {
        _player.pause();
        _player.seek(Duration(milliseconds: _startMs));
      }
    }));
    _subs.add(_player.stream.playing.listen((v) {
      if (mounted) setState(() => _playing = v);
    }));
    // Same order as the player page: the picture surface is made now, the
    // file is opened a frame later. Opening first leaves this preview black.
    _video.platform.future.then((_) {
      if (mounted) _player.open(mk.Media(widget.path), play: false);
    }).catchError((_) {});
    // The same evidence the peek writes: what the preview's texture and
    // position are doing, so a report says whether the picture is moving.
    for (final ms in [1000, 3000]) {
      Future<void>.delayed(Duration(milliseconds: ms), () {
        if (!mounted) return;
        DebugLog.add('trim: at ${ms}ms playing=${_player.state.playing} '
            'pos=${_player.state.position.inMilliseconds} '
            'dur=${_player.state.duration.inMilliseconds} '
            'size=${_player.state.width}x${_player.state.height} '
            'id=${_video.id.value} rect=${_video.rect.value}');
      });
    }
    mediaInfo(widget.path).then((i) {
      if (!mounted) return;
      setState(() {
        _info = i;
        if (tool == VTool.unwatermark) _boxes.add(_Box(0.7, 0.04, 0.96, 0.14));
        if (tool == VTool.crop && i.width > 0 && i.height > 0) {
          // Default to a ratio different from the video's own shape.
          _ratio = i.width > i.height ? 9 / 16 : 1;
        }
      });
    });
    _markText.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _markText.dispose();
    _logoImg?.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ helpers

  double get _srcAspect {
    final i = _info;
    if (i == null || i.width <= 0 || i.height <= 0) return 16 / 9;
    return i.width / i.height;
  }

  /// The kept part of the picture for Crop, as (l, t, r, b) 0..1.
  CropBox get _cropBox => _cropRect ?? presetCrop(_srcAspect, _ratio ?? _srcAspect);

  int _even(num v) => math.max(2, (v / 2).round() * 2);

  /// Roughly the bitrate of the original, so results look the same.
  int get _sourceBitrate =>
      sourceVideoBitrate(fileSize: _fileSize, durationMs: _dur);

  (int, int) get _compressSize {
    final i = _info!;
    final short = math.min(i.width, i.height);
    if (_res == 0 || _res >= short) return (_even(i.width), _even(i.height));
    final s = _res / short;
    return (_even(i.width * s), _even(i.height * s));
  }

  /// The target video bitrate: high quality first, and always below the
  /// source so the result can only get smaller.
  int get _compressBitrate {
    final (w, h) = _compressSize;
    return compressBitrate(
      width: w,
      height: h,
      sourceBitrate: _sourceBitrate,
      quality: _quality,
    );
  }

  String _mb(num bytes) => bytes >= 1024 * 1024 * 1024
      ? '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB'
      : bytes >= 1024 * 1024
          ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
          : '${(bytes / 1024).toStringAsFixed(0)} KB';

  String _outPath(String ext) {
    final name = baseName(widget.path);
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    String dir;
    if (tool == VTool.mp3) {
      dir = '$internalRoot/Music/All in One';
    } else {
      final src = widget.path.substring(0, widget.path.lastIndexOf('/'));
      // Memory cards are often read-only for apps: save on the phone then.
      dir = sdRootOf(src) == null ? src : '$internalRoot/Movies/All in One';
    }
    var out = '$dir/${stem}_${tool.suffix}.$ext';
    var n = 2;
    while (File(out).existsSync()) {
      out = '$dir/${stem}_${tool.suffix} ($n).$ext';
      n++;
    }
    return out;
  }

  // ------------------------------------------------------------ save

  Future<void> _save() => _saveGuarded();

  Future<void> _saveGuarded() async {
    try {
      await _saveInner();
    } catch (e, st) {
      ErrorLog.add('${tool.name} threw: $e', st);
      if (mounted) _errorDialog('$e');
    }
  }

  Future<void> _saveInner() async {
    final i = _info;
    // Every step of this is written to the log, so a report after a failed
    // save says what happened instead of ending with an empty error list. A
    // failure that is handled and shown never becomes an uncaught error.
    DebugLog.add('${tool.name}: start file=${widget.path} size=$_fileSize '
        'info=${i == null ? 'none' : '${i.width}x${i.height} ${i.durationMs}ms'} '
        'range=$_startMs-$_endMs remove=$_removePart');
    if (i == null || _dur <= 0) {
      // Silence here looked like a dead button: the file's length was never
      // read, so say so and stop.
      ErrorLog.add('${tool.name} stopped: the video length was never read '
          '(info=${i == null ? 'null' : '${i.durationMs}ms'}, size=$_fileSize)');
      _toast("Couldn't read this video's length. Try again in a moment.");
      return;
    }
    _player.pause();
    if (tool == VTool.cut && _endMs - _startMs < 300 && !_removePart) {
      ErrorLog.add('cut stopped: the chosen part is '
          '${_endMs - _startMs}ms, under the 300ms minimum');
      _toast('Choose a longer part');
      return;
    }
    // The whole video selected is not a cut: it would re-encode the entire
    // file and hand back the same thing, which looks like the button doing
    // nothing. Say so instead, and say what to do.
    if (tool == VTool.cut && !_removePart && coversWholeVideo(_startMs, _endMs, _dur)) {
      DebugLog.add('cut stopped: the range $_startMs-$_endMs covers the whole '
          'video ($_dur ms)');
      _toast('The whole video is selected. Drag a handle to choose the part '
          'to keep, or switch to Remove this part.');
      return;
    }
    if (tool == VTool.watermark && !_markImage && _markText.text.trim().isEmpty) {
      _toast('Write the watermark text first');
      return;
    }
    if (tool == VTool.watermark && _markImage && _logoImg == null) {
      _toast('Pick a logo picture first');
      return;
    }
    if (tool == VTool.unwatermark && _boxes.isEmpty) {
      _toast('Add a box over the watermark first');
      return;
    }

    final out = _outPath(tool == VTool.mp3 ? 'mp3' : 'mp4');
    String? failure;
    if (tool == VTool.compress) {
      // Encode, then check the result really is smaller. If it is not, go
      // lower once or twice; if even that will not help, keep the original
      // rather than hand back a bigger file.
      var scale = 1.0;
      var smaller = false;
      for (var attempt = 0; attempt < 3 && !smaller; attempt++) {
        final spec = await _spec(i, out, scale: scale);
        if (spec == null) return;
        if (!mounted) return;
        final err = await showDialog<String?>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _ProgressDialog(job: exportVideo(jsonEncode(spec)), title: 'Compressing...'),
        );
        if (!mounted) return;
        if (err != null) {
          failure = err == 'cancelled' ? null : err;
          break;
        }
        var size = 0;
        try {
          size = File(out).lengthSync();
        } catch (_) {}
        if (size > 0 && (_fileSize <= 0 || size < _fileSize * 0.95)) {
          smaller = true;
          break;
        }
        try {
          File(out).deleteSync();
        } catch (_) {}
        scale *= 0.6;
      }
      if (failure != null) {
        _errorDialog(failure);
        return;
      }
      if (!smaller) {
        if (mounted) {
          await showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              icon: const Icon(Icons.info_outline, size: 36),
              title: const Text('Kept the original'),
              content: Text(
                  'This video is already about as small as it can be without '
                  'losing detail, so nothing was saved. Your original file is '
                  'untouched.'),
              actions: [
                FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('OK')),
              ],
            ),
          );
        }
        return;
      }
    } else {
      Future<String?> job;
      if (tool == VTool.mp3) {
        job = extractMp3(widget.path, out,
            startMs: _startMs,
            endMs: _endMs >= _dur ? 0 : _endMs,
            kbps: _kbps);
      } else {
        final spec = await _spec(i, out);
        if (spec == null) return;
        job = exportVideo(jsonEncode(spec));
      }
      if (!mounted) return;
      DebugLog.add('${tool.name}: job started for $out');
      final err = await showDialog<String?>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ProgressDialog(job: job, title: tool == VTool.mp3 ? 'Saving MP3...' : 'Saving video...'),
      );
      if (!mounted) return;
      if (err != null) {
        ErrorLog.add('${tool.name} failed: $err\n'
            'file=$_fileSize bytes, ${i.width}x${i.height}, ${i.durationMs}ms, '
            'range=$_startMs-$_endMs');
        _errorDialog(err);
        return;
      }
      DebugLog.add('${tool.name}: saved $out');
    }
    await mediaScan(out);
    if (tool == VTool.mp3) {
      musicLibrary.refreshFiles([(out, null)]);
    } else {
      videoLibrary.addFiles([out]);
    }
    int size = 0;
    try {
      size = File(out).lengthSync();
    } catch (_) {}
    if (!mounted) return;
    final shown = out.replaceFirst('$internalRoot/', '');
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: accent, size: 40),
        title: const Text('Saved'),
        content: Text(tool == VTool.compress
            ? '$shown\n\n${_mb(_fileSize)}  →  ${_mb(size)}'
                '${_fileSize > 0 ? '  (${(100 - size * 100 / _fileSize).round()}% smaller)' : ''}'
            : '$shown\n${_mb(size)}'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              SharePlus.instance.share(ShareParams(files: [XFile(out)]));
            },
            child: const Text('Share'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              OpenFilex.open(out);
            },
            child: const Text('Play'),
          ),
        ],
      ),
    );
  }

  void _errorDialog(String err) {
    if (!mounted || err == 'cancelled') return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Couldn't save"),
        content: Text(err),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<Map<String, dynamic>?> _spec(MediaInfo i, String out,
      {double scale = 1}) async {
    if (i.width <= 0 || i.height <= 0) {
      ErrorLog.add('${tool.name} stopped: the video reported '
          '${i.width}x${i.height}, so there is no size to encode to');
      _toast("Couldn't read this video's size");
      return null;
    }
    var w = _even(i.width);
    var h = _even(i.height);
    var bitrate = _sourceBitrate;
    // A saved position or a rounded end can land past the real end, which the
    // encoder refuses; keep every clip inside the file.
    Map<String, dynamic> clip(int s, int e) {
      final start = s.clamp(0, _dur);
      final end = e.clamp(start + 1, _dur);
      return {
        'path': widget.path,
        'startMs': start,
        'endMs': end,
        'outMs': end - start,
      };
    }
    final clips = <Map<String, dynamic>>[];
    final overlays = <Map<String, dynamic>>[];
    switch (tool) {
      case VTool.cut:
        if (_removePart) {
          if (_startMs > 200) clips.add(clip(0, _startMs));
          if (_dur - _endMs > 200) clips.add(clip(_endMs, _dur));
          if (clips.isEmpty) {
            _toast('That would remove the whole video');
            return null;
          }
        } else {
          clips.add(clip(_startMs, _endMs));
        }
      case VTool.compress:
        (w, h) = _compressSize;
        bitrate = (_compressBitrate * scale).round().clamp(400000, 25000000);
        clips.add(clip(0, _dur));
      case VTool.crop:
        final b = _cropBox;
        w = _even(i.width * (b.r - b.l));
        h = _even(i.height * (b.b - b.t));
        bitrate = (bitrate * (b.r - b.l) * (b.b - b.t)).round().clamp(1500000, 25000000);
        clips.add(clip(0, _dur)..['crop'] = [b.l, b.t, b.r, b.b]);
      case VTool.rotate:
        if (_turn == 90 || _turn == 270) (w, h) = (h, w);
        clips.add(clip(0, _dur)
          ..['rotate'] = _turn
          ..['flipH'] = _flipH
          ..['flipV'] = _flipV);
      case VTool.unwatermark:
        clips.add(clip(0, _dur)..['delogo'] = [for (final b in _boxes) [b.l, b.t, b.r, b.b]]);
      case VTool.watermark:
        clips.add(clip(0, _dur));
        final png = '${(await editorDir()).path}/export/mark_${DateTime.now().millisecondsSinceEpoch}.png';
        await Directory(png.substring(0, png.lastIndexOf('/'))).create(recursive: true);
        await _renderMark(w, h, png);
        overlays.add({'png': png, 'startMs': 0, 'endMs': _dur + 1000});
      case VTool.mp3:
        return null;
    }
    return {
      'width': w,
      'height': h,
      'fill': false,
      'clips': clips,
      'overlays': overlays,
      'out': out,
      'bitrate': bitrate,
    };
  }

  // ------------------------------------------------------------ watermark

  EText get _markEText => EText(
        text: _markText.text,
        color: (_markColor & 0x00FFFFFF) | ((_markOpacity * 255).round() << 24),
        style: 0,
        size: _markSize,
        x: _markPos.dx,
        y: _markPos.dy,
        startMs: 0,
        endMs: 1,
      );

  void _paintMark(Canvas c, Size s) {
    if (_markImage) {
      final img = _logoImg;
      if (img == null) return;
      final short = math.min(s.width, s.height);
      final lw = short * _markSize * 4;
      final lh = lw * img.height / img.width;
      final dst = Rect.fromCenter(center: Offset(_markPos.dx * s.width, _markPos.dy * s.height), width: lw, height: lh);
      c.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst,
          Paint()
            ..filterQuality = FilterQuality.high
            ..color = Color.fromRGBO(255, 255, 255, _markOpacity));
    } else {
      paintText(c, s, _markEText);
    }
  }

  Future<void> _renderMark(int w, int h, String out) async {
    final rec = ui.PictureRecorder();
    _paintMark(Canvas(rec), Size(w.toDouble(), h.toDouble()));
    final img = await rec.endRecording().toImage(w, h);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    await File(out).writeAsBytes(data!.buffer.asUint8List());
  }

  Future<void> _pickLogo() async {
    final picked = await pickEditorMedia(context);
    final p = picked?.where(isPhotoPath).firstOrNull;
    if (p == null) return;
    try {
      final codec = await ui.instantiateImageCodec(await File(p).readAsBytes(), targetWidth: 800);
      final f = await codec.getNextFrame();
      if (!mounted) return;
      setState(() {
        _logoImg?.dispose();
        _logoImg = f.image;
        _logo = p;
      });
    } catch (_) {
      _toast("Couldn't open that picture");
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(m)));

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: const ColorScheme.dark(primary: accent, secondary: accent),
        sliderTheme: const SliderThemeData(showValueIndicator: ShowValueIndicator.onDrag),
      ),
      child: Builder(builder: (context) {
        return Scaffold(
          backgroundColor: const Color(0xFF0E0E12),
          appBar: AppBar(
            backgroundColor: const Color(0xFF0E0E12),
            title: Text(tool.title),
            actions: [
const ReportAction(),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black),
                  onPressed: _info == null ? null : _save,
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Save'),
                ),
              ),
            ],
          ),
          body: _info == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Expanded(child: Padding(padding: const EdgeInsets.all(12), child: Center(child: _preview()))),
                  _transport(),
                  Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: Color(0xFF17171D),
                      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                    ),
                    padding: EdgeInsets.fromLTRB(16, 14, 16, 14 + MediaQuery.paddingOf(context).bottom),
                    child: _panel(),
                  ),
                ]),
        );
      }),
    );
  }

  /// Starts the preview and makes sure the engine really runs. Media Kit can
  /// accept play() while the clip is still loading and then sit paused with
  /// the app believing it is playing, which looked like a dead play button.
  /// When that happens the clip is loaded again with playback enabled.
  Future<void> _startPlayback() async {
    final insidePart = (tool == VTool.cut && !_removePart) || tool == VTool.mp3;
    final start = insidePart &&
            (_pos.inMilliseconds < _startMs || _pos.inMilliseconds >= _endMs - 100)
        ? Duration(milliseconds: _startMs)
        : _pos;
    try {
      if (insidePart) await _player.seek(start);
      await _player.play();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    if (_player.state.playing) return;
    // Still paused: load the clip again, this time asking it to play.
    try {
      await _player.open(
          mk.Media(widget.path, start: insidePart ? start : Duration.zero),
          play: true);
      await _player.play();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    if (!_player.state.playing) {
      _toast("This video won't play on this phone");
    }
  }

  Widget _transport() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          IconButton(
            icon: Icon(_playing ? Icons.pause_circle : Icons.play_circle, size: 36),
            onPressed: () {
              if (_playing) {
                _player.pause();
              } else {
                unawaited(_startPlayback());
              }
            },
          ),
          Text('${fmtMs(_pos.inMilliseconds)} / ${fmtMs(_dur)}', style: const TextStyle(fontSize: 13)),
          const Spacer(),
          Text(_mb(_fileSize), style: const TextStyle(fontSize: 13, color: Colors.white60)),
        ]),
      );

  Widget _preview() {
    // Drawn directly, like the peek card: media_kit's Video widget hides the
    // texture until it decides the player is ready, and while it is hidden
    // nothing consumes the frames, so the player stalls at position zero.
    final video = MediaTexture(controller: _video, tag: 'trim');
    Widget frame = AspectRatio(
      aspectRatio: _srcAspect,
      child: LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        return Stack(fit: StackFit.expand, children: [
          video,
          if (tool == VTool.crop) _cropOverlay(size),
          if (tool == VTool.watermark) _markOverlay(size),
          if (tool == VTool.unwatermark) ..._boxOverlays(size),
        ]);
      }),
    );
    if (tool == VTool.rotate) {
      frame = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(_flipH ? -1 : 1, _flipV ? -1 : 1, 1),
        child: RotatedBox(quarterTurns: _turn ~/ 90, child: frame),
      );
    }
    return frame;
  }

  Offset _cropFocal(Offset p, Size size) =>
      Offset((p.dx / size.width).clamp(0.0, 1.0), (p.dy / size.height).clamp(0.0, 1.0));

  void _freeCrop(CropBox box) {
    _cropRect = box;
    _ratio = null;
  }

  int _cropHandleAt(Offset p, Rect r) {
    const reach = 36.0;
    bool near(Offset c) => (p - c).distance <= reach;
    if (near(r.topLeft)) return 0;
    if (near(r.topRight)) return 1;
    if (near(r.bottomLeft)) return 2;
    if (near(r.bottomRight)) return 3;
    if (r.contains(p)) return 4;
    return -1;
  }

  Widget _cropOverlay(Size size) {
    final b = _cropBox;
    final rect = Rect.fromLTRB(b.l * size.width, b.t * size.height, b.r * size.width, b.b * size.height);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: (d) {
        _cropGestureBox = _cropBox;
        _cropGestureFocal = _cropFocal(d.localFocalPoint, size);
        _cropHandle = d.pointerCount >= 2 ? 4 : _cropHandleAt(d.localFocalPoint, rect);
      },
      onScaleUpdate: (d) {
        final start = _cropGestureBox;
        if (start == null) return;
        final f1 = _cropFocal(d.localFocalPoint, size);
        if (d.pointerCount >= 2) {
          // Pinch: zoom the kept area around the fingers and carry it along.
          setState(() => _freeCrop(zoomCrop(start,
              fromX: _cropGestureFocal.dx,
              fromY: _cropGestureFocal.dy,
              toX: f1.dx,
              toY: f1.dy,
              scale: d.scale)));
          return;
        }
        if (_cropHandle == 4) {
          setState(() => _freeCrop(moveCrop(
              start, f1.dx - _cropGestureFocal.dx, f1.dy - _cropGestureFocal.dy)));
          return;
        }
        if (_cropHandle >= 0) {
          setState(() => _freeCrop(resizeCorner(start, _cropHandle, f1.dx, f1.dy)));
        }
      },
      onScaleEnd: (_) {
        _cropGestureBox = null;
        _cropHandle = -1;
      },
      child: CustomPaint(painter: CropPainter(rect), size: size),
    );
  }

  Widget _markOverlay(Size size) => GestureDetector(
        onPanUpdate: (d) => setState(() => _markPos = Offset(
              (_markPos.dx + d.delta.dx / size.width).clamp(0.02, 0.98),
              (_markPos.dy + d.delta.dy / size.height).clamp(0.02, 0.98),
            )),
        child: CustomPaint(painter: _FnPainter(_paintMark, [_markText.text, _markColor, _markSize, _markOpacity, _markPos, _logo, _markImage]), size: size),
      );

  List<Widget> _boxOverlays(Size size) => [
        for (var k = 0; k < _boxes.length; k++) _boxWidget(k, size),
      ];

  Widget _boxWidget(int k, Size size) {
    final b = _boxes[k];
    final rect = Rect.fromLTRB(b.l * size.width, b.t * size.height, b.r * size.width, b.b * size.height);
    final sel = k == _selBox;
    const handle = 26.0;
    return Positioned.fromRect(
      rect: rect.inflate(handle / 2),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          left: handle / 2,
          top: handle / 2,
          right: handle / 2,
          bottom: handle / 2,
          child: GestureDetector(
            onTapDown: (_) => setState(() => _selBox = k),
            onPanStart: (_) => setState(() => _selBox = k),
            onPanUpdate: (d) => setState(() {
              final dx = d.delta.dx / size.width, dy = d.delta.dy / size.height;
              final w = b.r - b.l, h = b.b - b.t;
              b.l = (b.l + dx).clamp(0.0, 1 - w);
              b.t = (b.t + dy).clamp(0.0, 1 - h);
              b.r = b.l + w;
              b.b = b.t + h;
            }),
            child: ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: sel ? accent : Colors.white70, width: sel ? 2 : 1),
                    color: Colors.white.withValues(alpha: 0.05),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Resize from the bottom-right corner.
        Positioned(
          right: 0,
          bottom: 0,
          width: handle,
          height: handle,
          child: GestureDetector(
            onPanStart: (_) => setState(() => _selBox = k),
            onPanUpdate: (d) => setState(() {
              b.r = (b.r + d.delta.dx / size.width).clamp(b.l + 0.03, 1.0);
              b.b = (b.b + d.delta.dy / size.height).clamp(b.t + 0.03, 1.0);
            }),
            child: Container(
              decoration: BoxDecoration(
                color: sel ? accent : Colors.white,
                shape: BoxShape.circle,
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
              ),
              child: const Icon(Icons.open_in_full, size: 14, color: Colors.black),
            ),
          ),
        ),
      ]),
    );
  }

  // ------------------------------------------------------------ panels

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(s, style: const TextStyle(fontSize: 13, color: Colors.white70)),
      );

  Widget _panel() => switch (tool) {
        VTool.cut => _rangePanel(cut: true),
        VTool.mp3 => _rangePanel(cut: false),
        VTool.compress => _compressPanel(),
        VTool.crop => _cropPanel(),
        VTool.rotate => _rotatePanel(),
        VTool.watermark => _watermarkPanel(),
        VTool.unwatermark => _unwatermarkPanel(),
      };

  Widget _rangePanel({required bool cut}) {
    final len = _removePart ? _dur - (_endMs - _startMs) : _endMs - _startMs;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (cut) ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Keep this part'), icon: Icon(Icons.crop_free)),
            ButtonSegment(value: true, label: Text('Remove this part'), icon: Icon(Icons.content_cut)),
          ],
          selected: {_removePart},
          onSelectionChanged: (s) => setState(() => _removePart = s.first),
        ),
        const SizedBox(height: 12),
      ],
      _FrameRange(
        path: widget.path,
        durationMs: _dur,
        range: _range,
        removing: cut && _removePart,
        onChanged: (r) {
          final moved = r.start != _range.start ? r.start : r.end;
          setState(() => _range = r);
          _player.seek(Duration(milliseconds: (moved * _dur).round()));
        },
      ),
      const SizedBox(height: 8),
      Row(children: [
        Text('From ${fmtMs(_startMs, tenths: true)}'),
        const Spacer(),
        Text(cut ? 'New length ${fmtMs(len)}' : 'Length ${fmtMs(len)}',
            style: const TextStyle(color: accent, fontWeight: FontWeight.w600)),
        const Spacer(),
        Text('To ${fmtMs(_endMs, tenths: true)}'),
      ]),
      if (!cut) ...[
        const SizedBox(height: 14),
        _label('Quality'),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 128, label: Text('128 kbps')),
            ButtonSegment(value: 192, label: Text('192 kbps')),
            ButtonSegment(value: 320, label: Text('320 kbps')),
          ],
          selected: {_kbps},
          onSelectionChanged: (s) => setState(() => _kbps = s.first),
        ),
        const SizedBox(height: 6),
        Text('About ${_mb(_kbps * 1000 / 8 * (len / 1000))} · saved in Music/All in One',
            style: const TextStyle(fontSize: 12, color: Colors.white60)),
      ],
    ]);
  }

  Widget _compressPanel() {
    final i = _info!;
    final short = math.min(i.width, i.height);
    final options = <(int, String)>[
      (0, 'Same (${short}p)'),
      for (final r in [1080, 720, 480, 360])
        if (r < short) (r, '${r}p'),
    ];
    final est = (_compressBitrate + 128000) / 8 * (_dur / 1000);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Size of the picture'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (v, l) in options)
          ChoiceChip(label: Text(l), selected: _res == v, onSelected: (_) => setState(() => _res = v)),
      ]),
      const SizedBox(height: 14),
      _label('Quality'),
      SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 0, label: Text('High')),
          ButtonSegment(value: 1, label: Text('Medium')),
          ButtonSegment(value: 2, label: Text('Small file')),
        ],
        selected: {_quality},
        onSelectionChanged: (s) => setState(() => _quality = s.first),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          const Icon(Icons.sd_storage_outlined, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text('${_mb(_fileSize)}  →  about ${_mb(est)}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
          if (_fileSize > 0 && est < _fileSize)
            Text('-${(100 - est * 100 / _fileSize).round()}%', style: const TextStyle(color: accent)),
        ]),
      ),
    ]);
  }

  Widget _cropPanel() {
    final opts = <(double?, String)>[
      (9 / 16, '9:16'),
      (16 / 9, '16:9'),
      (1, '1:1'),
      (4 / 5, '4:5'),
      (3 / 4, '3:4'),
      (4 / 3, '4:3'),
      (21 / 9, '21:9'),
    ];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Shape'),
      SizedBox(
        height: 64,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: GestureDetector(
              onTap: () => setState(() {
                _cropRect = CropBox.full;
                _ratio = null;
              }),
              child: Column(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    border: Border.all(color: _ratio == null ? accent : Colors.white54, width: 2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Icon(Icons.crop_free,
                      size: 20, color: _ratio == null ? accent : Colors.white54),
                ),
                const Spacer(),
                Text('Free', style: TextStyle(fontSize: 12, color: _ratio == null ? accent : Colors.white70)),
              ]),
            ),
          ),
          for (final (r, l) in opts)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: GestureDetector(
                onTap: () => setState(() {
                  _ratio = r;
                  _cropRect = null;
                }),
                child: Column(children: [
                  Container(
                    width: 40 * math.sqrt(r!),
                    height: 40 / math.sqrt(r),
                    constraints: const BoxConstraints(maxWidth: 52, maxHeight: 44),
                    decoration: BoxDecoration(
                      border: Border.all(color: _ratio == r ? accent : Colors.white54, width: 2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const Spacer(),
                  Text(l, style: TextStyle(fontSize: 12, color: _ratio == r ? accent : Colors.white70)),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      const Text('Pull the corners for any shape, drag inside to move it, pinch to zoom.',
          style: TextStyle(fontSize: 12, color: Colors.white60)),
    ]);
  }

  Widget _rotatePanel() {
    Widget b(IconData icon, String label, VoidCallback onTap, {bool on = false}) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: [
                Icon(icon, color: on ? accent : null, size: 28),
                const SizedBox(height: 4),
                Text(label, style: TextStyle(fontSize: 12, color: on ? accent : null)),
              ]),
            ),
          ),
        );
    return Row(children: [
      b(Icons.rotate_left, 'Left', () => setState(() => _turn = (_turn + 270) % 360)),
      b(Icons.rotate_right, 'Right', () => setState(() => _turn = (_turn + 90) % 360)),
      b(Icons.flip, 'Mirror', () => setState(() => _flipH = !_flipH), on: _flipH),
      b(Icons.flip, 'Upside', () => setState(() => _flipV = !_flipV), on: _flipV),
    ]);
  }

  Widget _watermarkPanel() {
    const colors = [0xFFFFFFFF, 0xFF000000, 0xFFFFD600, 0xFFFF5252, 0xFF00E5CC, 0xFF448AFF];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Text'), icon: Icon(Icons.text_fields)),
          ButtonSegment(value: true, label: Text('Logo picture'), icon: Icon(Icons.image_outlined)),
        ],
        selected: {_markImage},
        onSelectionChanged: (s) => setState(() => _markImage = s.first),
      ),
      const SizedBox(height: 10),
      if (!_markImage) ...[
        TextField(
          controller: _markText,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Your name or @account',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          for (final c in colors)
            GestureDetector(
              onTap: () => setState(() => _markColor = c),
              child: Container(
                margin: const EdgeInsets.only(right: 10),
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(color: _markColor == c ? accent : Colors.white38, width: _markColor == c ? 3 : 1),
                ),
              ),
            ),
        ]),
      ] else
        OutlinedButton.icon(
          onPressed: _pickLogo,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(_logo == null ? 'Pick a picture' : baseName(_logo!), overflow: TextOverflow.ellipsis),
        ),
      Row(children: [
        const SizedBox(width: 64, child: Text('Size')),
        Expanded(
          child: Slider(
            value: _markSize,
            min: 0.02,
            max: 0.2,
            onChanged: (v) => setState(() => _markSize = v),
          ),
        ),
      ]),
      Row(children: [
        const SizedBox(width: 64, child: Text('Opacity')),
        Expanded(
          child: Slider(
            value: _markOpacity,
            min: 0.15,
            max: 1,
            onChanged: (v) => setState(() => _markOpacity = v),
          ),
        ),
      ]),
      const Text('Drag the watermark on the video to move it.',
          style: TextStyle(fontSize: 12, color: Colors.white60)),
    ]);
  }

  Widget _unwatermarkPanel() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text(
          'Put a box over the logo or watermark. Drag the box to move it, and the round corner to resize it. '
          'The saved video fills the box using the picture around it.',
          style: TextStyle(fontSize: 13, color: Colors.white70),
        ),
        const SizedBox(height: 10),
        Row(children: [
          OutlinedButton.icon(
            onPressed: _boxes.length >= 4
                ? null
                : () => setState(() {
                      _boxes.add(_Box(0.4, 0.4, 0.6, 0.5));
                      _selBox = _boxes.length - 1;
                    }),
            icon: const Icon(Icons.add_box_outlined),
            label: const Text('Add box'),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: _boxes.isEmpty
                ? null
                : () => setState(() {
                      _boxes.removeAt(_selBox.clamp(0, _boxes.length - 1));
                      _selBox = 0;
                    }),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete box'),
          ),
        ]),
      ]);
}

/// Darkens everything outside the crop box and outlines it.
class _FnPainter extends CustomPainter {
  final void Function(Canvas, Size) fn;
  final List<Object?> keys;
  _FnPainter(this.fn, this.keys);

  @override
  void paint(Canvas canvas, Size size) => fn(canvas, size);

  @override
  bool shouldRepaint(_FnPainter old) => true;
}

/// A strip of frames with a start/end range on top.
class _FrameRange extends StatelessWidget {
  final String path;
  final int durationMs;
  final RangeValues range;
  final bool removing;
  final ValueChanged<RangeValues> onChanged;
  const _FrameRange({
    required this.path,
    required this.durationMs,
    required this.range,
    required this.removing,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const accent = _VideoToolPageState.accent;
    return SizedBox(
      height: 56,
      child: Stack(children: [
        Positioned.fill(
          left: 12,
          right: 12,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: FutureBuilder<FrameStrip>(
              future: frameStrip(path, durationMs, count: 12),
              builder: (context, snap) {
                final s = snap.data;
                return Row(children: [
                  for (var k = 0; k < 12; k++)
                    Expanded(
                      child: s != null && k < s.paths.length && s.paths[k].isNotEmpty
                          ? Image.file(File(s.paths[k]), fit: BoxFit.cover, height: 56)
                          : Container(color: Colors.white10),
                    ),
                ]);
              },
            ),
          ),
        ),
        // Shade the parts that won't be kept.
        Positioned.fill(
          left: 12,
          right: 12,
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            final shade = Colors.black.withValues(alpha: 0.65);
            return Stack(children: removing
                ? [
                    Positioned(left: range.start * w, width: (range.end - range.start) * w, top: 0, bottom: 0,
                        child: Container(color: Colors.red.withValues(alpha: 0.45))),
                  ]
                : [
                    Positioned(left: 0, width: range.start * w, top: 0, bottom: 0, child: Container(color: shade)),
                    Positioned(left: range.end * w, right: 0, top: 0, bottom: 0, child: Container(color: shade)),
                    Positioned(
                      left: range.start * w,
                      width: (range.end - range.start) * w,
                      top: 0,
                      bottom: 0,
                      child: Container(decoration: BoxDecoration(border: Border.all(color: accent, width: 2))),
                    ),
                  ]);
          }),
        ),
        Positioned.fill(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 0,
              activeTrackColor: Colors.transparent,
              inactiveTrackColor: Colors.transparent,
              rangeThumbShape: const _BarThumb(),
              overlayShape: SliderComponentShape.noOverlay,
              showValueIndicator: ShowValueIndicator.never,
            ),
            child: RangeSlider(
              values: range,
              onChanged: (r) {
                if (r.end - r.start < 0.005) return;
                onChanged(r);
              },
            ),
          ),
        ),
      ]),
    );
  }
}

class _BarThumb extends RangeSliderThumbShape {
  const _BarThumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(14, 56);

  @override
  void paint(PaintingContext context, Offset center,
      {required Animation<double> activationAnimation,
      required Animation<double> enableAnimation,
      bool isDiscrete = false,
      bool isEnabled = false,
      bool? isOnTop,
      required SliderThemeData sliderTheme,
      TextDirection? textDirection,
      Thumb? thumb,
      bool? isPressed}) {
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: center, width: 12, height: 56), const Radius.circular(4));
    context.canvas.drawRRect(r, Paint()..color = _VideoToolPageState.accent);
    final p = Paint()
      ..color = Colors.black87
      ..strokeWidth = 2;
    context.canvas.drawLine(center.translate(0, -8), center.translate(0, 8), p);
  }
}

/// Shows progress while saving; closes with null (done) or the error.
class _ProgressDialog extends StatefulWidget {
  final Future<String?> job;
  final String title;
  const _ProgressDialog({required this.job, required this.title});

  @override
  State<_ProgressDialog> createState() => _ProgressDialogState();
}

class _ProgressDialogState extends State<_ProgressDialog> {
  int _p = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 400), (_) async {
      final p = await exportProgress();
      if (mounted && p >= 0) setState(() => _p = p);
    });
    widget.job.then((r) {
      if (mounted) Navigator.of(context).pop(r);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(widget.title),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: _p > 0 ? _p / 100 : null, minHeight: 6),
            const SizedBox(height: 10),
            Text('$_p%'),
            const SizedBox(height: 4),
            const Text('Keep the app open until it finishes.', style: TextStyle(fontSize: 12)),
          ]),
          actions: [
            TextButton(onPressed: () => cancelExport(), child: const Text('Cancel')),
          ],
        ),
      );
}

/// True when the chosen range is the whole file, give or take a moment at each
/// end, so "keep this part" would copy the video rather than cut it.
bool coversWholeVideo(int startMs, int endMs, int durMs) {
  if (durMs <= 0) return true;
  return startMs <= 300 && durMs - endMs <= 300;
}
