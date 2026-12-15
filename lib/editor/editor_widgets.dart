import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../library.dart' show musicLibrary;
import '../diagnostics.dart' show ReportAction;
import 'editor_model.dart';
import 'editor_native.dart';

/// The editor's accent, used by the tool buttons and the colour row.
const editorAccent = Color(0xFF00E5CC);

/// The pieces of the editor that only draw: the tool button, the colour row,
/// the text painter, the frame scrubber, the clip strip and the two dialogs.
/// Kept out of the page so the page is the session and these are the parts.

class EditorTool {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const EditorTool(this.icon, this.label, this.onTap);
}

class EditorSwatches extends StatelessWidget {
  final List<int> colors;
  final int value;
  final ValueChanged<int> onPick;
  const EditorSwatches(
      {required this.colors, required this.value, required this.onPick});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 34,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final c in colors)
            GestureDetector(
              onTap: () => onPick(c),
              child: Container(
                width: 30,
                height: 30,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: value == c ? editorAccent : Colors.white24,
                      width: value == c ? 3 : 1),
                ),
              ),
            ),
        ]),
      );
}

class EditorTextsPainter extends CustomPainter {
  final List<EText> texts;
  final EText? selected;
  final ValueNotifier<int> time;
  EditorTextsPainter(this.texts, this.selected, this.time) : super(repaint: time);

  @override
  void paint(Canvas canvas, Size size) {
    for (final t in texts) {
      if (time.value < t.startMs || time.value >= t.endMs) continue;
      paintText(canvas, size, t);
      if (identical(t, selected)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              textRect(t, size).inflate(4), const Radius.circular(6)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Colors.white,
        );
      }
    }
  }

  @override
  bool shouldRepaint(EditorTextsPainter old) => true;
}

/// Low-resolution cached frames during a drag. Release returns to the exact seek.
class EditorScrubFrames extends StatelessWidget {
  final EClip clip;
  final int clipStart;
  final ValueNotifier<int> time;
  final Widget fallback;
  const EditorScrubFrames(
      {required this.clip,
      required this.clipStart,
      required this.time,
      required this.fallback});

  @override
  Widget build(BuildContext context) => FutureBuilder<FrameStrip>(
        future: frameStrip(clip.path, clip.srcDurMs),
        builder: (_, snapshot) => ValueListenableBuilder<int>(
          valueListenable: time,
          builder: (_, t, __) {
            final frame = snapshot.data?.at(clip.sourceAt(t - clipStart)) ?? '';
            return frame.isEmpty
                ? fallback
                : Image.file(File(frame),
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.low,
                    errorBuilder: (_, __, ___) => fallback);
          },
        ),
      );
}

/// A clip on the timeline: a row of frames from the part that is used.
class EditorClipStrip extends StatelessWidget {
  final EClip clip;
  final double width;
  final double visibleFrom;
  final double visibleTo;
  const EditorClipStrip(
      {required this.clip,
      required this.width,
      required this.visibleFrom,
      required this.visibleTo});

  static const _tileW = 40.0;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ColoredBox(
        color: const Color(0xFF2A2A30),
        child: clip.image
            ? _tiles((_) => Image.file(File(clip.path),
                fit: BoxFit.cover, cacheWidth: 100, gaplessPlayback: true))
            : FutureBuilder<FrameStrip>(
                future: frameStrip(clip.path, clip.srcDurMs),
                builder: (context, s) {
                  final strip = s.data;
                  if (strip == null || strip.paths.isEmpty) {
                    return const Center(
                        child: Icon(Icons.movie_outlined,
                            size: 18, color: Colors.white38));
                  }
                  return _tiles((x) {
                    final src = clip.startMs +
                        ((x + _tileW / 2) / width * (clip.endMs - clip.startMs))
                            .round();
                    final f = strip.at(src);
                    return f.isEmpty
                        ? const SizedBox()
                        : Image.file(File(f),
                            fit: BoxFit.cover, gaplessPlayback: true);
                  });
                },
              ),
      ),
    );
  }

  Widget _tiles(Widget Function(double x) tile) {
    final first = math.max(0, (visibleFrom / _tileW).floor());
    final last = (visibleTo / _tileW).ceil();
    return Stack(children: [
      for (var i = first; i <= last && i * _tileW < width; i++)
        Positioned(
            left: i * _tileW,
            top: 0,
            bottom: 0,
            width: _tileW,
            child: tile(i * _tileW)),
      Positioned(
        right: 0,
        bottom: 2,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          color: Colors.black45,
          child: Text('${(clip.outMs / 1000).toStringAsFixed(1)}s',
              style: const TextStyle(fontSize: 10, color: Colors.white)),
        ),
      ),
    ]);
  }
}

class EditorExportDialog extends StatefulWidget {
  final String spec;
  const EditorExportDialog({required this.spec});

  @override
  State<EditorExportDialog> createState() => EditorExportDialogState();
}

class EditorExportDialogState extends State<EditorExportDialog> {
  int _pct = 0;
  Timer? _poll;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(milliseconds: 400), (_) async {
      final p = await exportProgress();
      if (mounted && p >= 0) setState(() => _pct = p);
    });
    exportVideo(widget.spec).then((err) {
      _poll?.cancel();
      if (mounted) Navigator.of(context).pop(_cancelled ? 'cancelled' : err);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Exporting…'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('$_pct%',
              style:
                  const TextStyle(fontSize: 32, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _pct / 100),
          const SizedBox(height: 12),
          const Text('Keep the app open until it finishes.',
              textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              _cancelled = true;
              cancelExport();
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}

/// Pick a song from the music library for the background.
class EditorSongPicker extends StatefulWidget {
  const EditorSongPicker();

  @override
  State<EditorSongPicker> createState() => EditorSongPickerState();
}

class EditorSongPickerState extends State<EditorSongPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = [
      for (final t in musicLibrary.tracks)
        if (q.isEmpty ||
            t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q))
          t,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],
        title: TextField(
          autofocus: false,
          decoration: const InputDecoration(
              hintText: 'Search songs', border: InputBorder.none),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: list.isEmpty
          ? const Center(
              child:
                  Text('No songs. Open the Music tab once to find your songs.'))
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final t = list[i];
                return ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text(t.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(t.artist,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(fmtMs(t.durationMs)),
                  onTap: () => Navigator.pop(context, t),
                );
              },
            ),
    );
  }
}
