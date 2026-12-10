import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'audio_tools.dart';
import 'file_ops.dart';
import 'library.dart';
import 'song_actions.dart';

String _fmt(int ms) {
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}.${(ms % 1000) ~/ 100}';
}

/// Cut a part of a song and save it as a new file (e.g. a ringtone).
class TrimPage extends StatefulWidget {
  final Track track;
  const TrimPage({super.key, required this.track});

  @override
  State<TrimPage> createState() => _TrimPageState();
}

class _TrimPageState extends State<TrimPage> {
  final _preview = mk.Player();
  final _subs = <StreamSubscription>[];
  late final _name = TextEditingController(text: '${widget.track.title} - ringtone');
  int _dur = 0;
  int _start = 0;
  int _end = 0;
  int _pos = 0;
  bool _playing = false;
  bool _toRingtones = true;
  bool _saving = false;
  Future<void>? _opened;

  @override
  void initState() {
    super.initState();
    player.pause(); // don't play two things at once
    _setDuration(widget.track.durationMs);
    _subs.add(_preview.stream.duration.listen((d) {
      if (d.inMilliseconds > 0 && (_dur == 0 || (d.inMilliseconds - _dur).abs() > 1500)) {
        _setDuration(d.inMilliseconds);
      }
    }));
    _subs.add(_preview.stream.position.listen((p) {
      final ms = p.inMilliseconds;
      if (_playing && ms >= _end) _stop();
      if (mounted) setState(() => _pos = ms);
    }));
    _subs.add(_preview.stream.playing.listen((v) {
      if (mounted) setState(() => _playing = v);
    }));
    _subs.add(_preview.stream.error.listen((e) {
      if (!mounted || e.isEmpty) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text("Can't play the preview: $e")));
    }));
    // A plain path, like the video player uses (a file:// URI with Arabic
    // or spaces in the name doesn't play on Android).
    _opened = _preview.open(mk.Media(widget.track.path), play: false);
  }

  void _setDuration(int ms) {
    if (ms <= 0) return;
    setState(() {
      _dur = ms;
      _start = _start.clamp(0, ms);
      _end = (_end == 0 || _end > ms) ? (ms < 30000 ? ms : 30000) : _end;
      if (_end <= _start) _start = 0;
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _preview.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    await _opened;
    await _preview.setVolume(100);
    await _preview.seek(Duration(milliseconds: _start));
    await _preview.play();
  }

  Future<void> _stop() async {
    await _preview.pause();
  }

  void _nudge({required bool start, required int by}) {
    setState(() {
      if (start) {
        _start = (_start + by).clamp(0, _end - 500);
      } else {
        _end = (_end + by).clamp(_start + 500, _dur);
      }
    });
    if (_playing) _play();
  }

  Future<void> _save() async {
    final err = checkName(_name.text);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    final ext = trimOutputExt(widget.track.path)!;
    final src = widget.track.path;
    final dir = _toRingtones ? '$storageRoot/Ringtones' : src.substring(0, src.lastIndexOf('/'));
    setState(() => _saving = true);
    await _stop();
    String? out;
    try {
      await Directory(dir).create(recursive: true);
      out = uniquePath(dir, '${_name.text.trim()}.$ext');
      await trimAudio(src, out, _start, _end, title: _name.text.trim());
      await musicLibrary.refreshFile(out);
    } catch (e) {
      try {
        if (out != null) File(out).deleteSync();
      } catch (_) {}
      out = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Couldn't save the clip: ${e is FormatException ? e.message : e}")));
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (out == null) return;
    final saved = out;
    final use = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle_outline),
        title: const Text('Clip saved'),
        content: Text('${baseName(saved)}\n\nin ${dir.replaceFirst(storageRoot, 'main')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'set'), child: const Text('Set as ringtone…')),
        ],
      ),
    );
    if (use == 'set' && mounted) await pickRingtoneType(context, saved);
  }

  Widget _edge(String label, int value, {required bool start}) {
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        SizedBox(width: 48, child: Text(label, style: t.bodyMedium)),
        IconButton.outlined(
          tooltip: '-0.5 s',
          icon: const Icon(Icons.remove),
          onPressed: () => _nudge(start: start, by: -500),
        ),
        Expanded(
          child: Center(
            child: Text(_fmt(value), style: t.titleLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ),
        IconButton.outlined(
          tooltip: '+0.5 s',
          icon: const Icon(Icons.add),
          onPressed: () => _nudge(start: start, by: 500),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Set to the playing position',
          icon: const Icon(Icons.my_location),
          onPressed: _pos <= 0
              ? null
              : () => setState(() {
                    if (start) {
                      _start = _pos.clamp(0, _end - 500);
                    } else {
                      _end = _pos.clamp(_start + 500, _dur);
                    }
                  }),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final ready = _dur > 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Trim audio')),
      body: !ready
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Row(
                  children: [
                    Cover(path: widget.track.cover, size: 56),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.track.title,
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                          Text('Length ${_fmt(_dur)}', style: t.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Center(
                  child: Text('Selected: ${_fmt(_end - _start)}',
                      style: t.titleMedium?.copyWith(color: scheme.primary)),
                ),
                const SizedBox(height: 8),
                RangeSlider(
                  min: 0,
                  max: _dur.toDouble(),
                  values: RangeValues(_start.toDouble(), _end.toDouble()),
                  onChanged: (v) {
                    if (v.end - v.start < 500) return;
                    setState(() {
                      _start = v.start.round();
                      _end = v.end.round();
                    });
                  },
                  onChangeEnd: (_) {
                    if (_playing) _play();
                  },
                ),
                // Where the preview is playing.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: LinearProgressIndicator(
                    value: (_pos / _dur).clamp(0.0, 1.0),
                    minHeight: 3,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [Text('0:00', style: t.bodySmall), Text(_fmt(_dur), style: t.bodySmall)],
                  ),
                ),
                const SizedBox(height: 12),
                _edge('Start', _start, start: true),
                const SizedBox(height: 8),
                _edge('End', _end, start: false),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.tonalIcon(
                    onPressed: _playing ? _stop : _play,
                    icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
                    label: Text(_playing ? 'Stop' : 'Play selection'),
                  ),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: 'Name',
                    suffixText: '.${trimOutputExt(widget.track.path)}',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Save to', style: t.bodyMedium),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Ringtones folder'), icon: Icon(Icons.notifications_outlined)),
                    ButtonSegment(value: false, label: Text('Same folder'), icon: Icon(Icons.folder_outlined)),
                  ],
                  selected: {_toRingtones},
                  onSelectionChanged: (s) => setState(() => _toRingtones = s.first),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.content_cut),
                  label: Text(_saving ? 'Saving…' : 'Save clip'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                ),
              ],
            ),
    );
  }
}
