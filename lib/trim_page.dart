import 'diagnostics.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'audio_tools.dart';
import 'file_ops.dart';
import 'library.dart';
import 'song_actions.dart';
import 'app_language.dart' show tr;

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
  final _subs = <StreamSubscription>[];
  late final _name = TextEditingController(text: '${widget.track.title} - ringtone');
  int _dur = 0;
  int _start = 0;
  int _end = 0;
  int _pos = 0;
  bool _playing = false;
  bool _toRingtones = true;
  bool _saving = false;

  // The preview uses the app's music player (the one that plays songs), so
  // it sounds exactly like normal playback. What was loaded before is put
  // back when this page closes.
  AudioSource? _before;
  int? _beforeIndex;
  Duration _beforePos = Duration.zero;
  bool _hadPlayer = false;
  bool _usedPlayer = false;
  bool _keepPlayer = false; // the user chose to play the saved clip
  (int, int)? _loaded; // the start/end that is loaded now

  @override
  void initState() {
    super.initState();
    player.pause(); // don't play two things at once
    _before = player.audioSource;
    _beforeIndex = player.currentIndex;
    _beforePos = player.position;
    _hadPlayer = _before != null && !miniPlayerClosed.value;
    _setDuration(widget.track.durationMs);
    if (_dur == 0) _probeDuration();
  }

  /// The song has no length in the library: load it once to find out.
  Future<void> _probeDuration() async {
    try {
      _usedPlayer = true;
      final d = await player.setAudioSource(
          AudioSource.file(widget.track.path, tag: widget.track.toMediaItem()));
      _loaded = null;
      if (d != null) _setDuration(d.inMilliseconds);
    } catch (e) {
      _error(e);
    }
  }

  void _setDuration(int ms) {
    if (ms <= 0 || !mounted) return;
    setState(() {
      _dur = ms;
      _start = _start.clamp(0, ms);
      _end = (_end == 0 || _end > ms) ? (ms < 30000 ? ms : 30000) : _end;
      if (_end <= _start) _start = 0;
    });
  }

  void _error(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text("Can't play this song: $e")));
  }

  void _listen() {
    if (_subs.isNotEmpty) return;
    _subs.add(player.positionStream.listen((p) {
      if (_loaded == null || !mounted) return;
      setState(() => _pos = _loaded!.$1 + p.inMilliseconds);
    }));
    _subs.add(player.playerStateStream.listen((st) {
      if (!mounted) return;
      final on = st.playing && st.processingState != ProcessingState.completed;
      if (st.processingState == ProcessingState.completed) player.pause();
      if (on != _playing) setState(() => _playing = on);
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _name.dispose();
    if (_usedPlayer && !_keepPlayer) _restore();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      await player.pause();
      final b = _before;
      if (b != null) {
        await player.setAudioSource(b, initialIndex: _beforeIndex, initialPosition: _beforePos);
        if (!_hadPlayer) miniPlayerClosed.value = true;
      } else {
        await closePlayer();
      }
    } catch (_) {}
  }

  Future<void> _play() async {
    _listen();
    _usedPlayer = true;
    try {
      final range = (_start, _end);
      if (_loaded != range) {
        final item = widget.track.toMediaItem();
        await player.setAudioSource(ClippingAudioSource(
          child: AudioSource.file(widget.track.path, tag: item),
          start: Duration(milliseconds: _start),
          end: Duration(milliseconds: _end),
          tag: item,
        ));
        _loaded = range;
      } else {
        await player.seek(Duration.zero);
      }
      await player.setVolume(1);
      player.play();
    } catch (e) {
      _loaded = null;
      _error(e);
    }
  }

  Future<void> _stop() async {
    await player.pause();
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(err))));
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
        title: Text(tr('Clip saved')),
        content: Text('${baseName(saved)}\n\nin ${dir.replaceFirst(storageRoot, 'main')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Done'))),
          TextButton(onPressed: () => Navigator.pop(ctx, 'play'), child: Text(tr('Play it'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'set'), child: Text(tr('Set as ringtone…'))),
        ],
      ),
    );
    if (use == 'play' && mounted) {
      _keepPlayer = true;
      _loaded = null;
      try {
        await playQueue([musicLibrary.trackFor(saved)], 0);
      } catch (e) {
        _error(e);
      }
      return;
    }
    if (use == 'set' && mounted) await pickRingtoneType(context, saved);
  }

  Widget _edge(String label, int value, {required bool start}) {
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        SizedBox(width: 48, child: Text(tr(label), style: t.bodyMedium)),
        IconButton.outlined(
          tooltip: tr('-0.5 s'),
          icon: const Icon(Icons.remove),
          onPressed: () => _nudge(start: start, by: -500),
        ),
        Expanded(
          child: Center(
            child: Text(_fmt(value), style: t.titleLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ),
        IconButton.outlined(
          tooltip: tr('+0.5 s'),
          icon: const Icon(Icons.add),
          onPressed: () => _nudge(start: start, by: 500),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: tr('Set to the playing position'),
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
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: Text(tr('Trim audio'))),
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
                          Text(tr('Length ${_fmt(_dur)}'), style: t.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Center(
                  child: Text(tr('Selected: ${_fmt(_end - _start)}'),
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
                    labelText: tr('Name'),
                    suffixText: '.${trimOutputExt(widget.track.path)}',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Text(tr('Save to'), style: t.bodyMedium),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text(tr('Ringtones folder')), icon: Icon(Icons.notifications_outlined)),
                    ButtonSegment(value: false, label: Text(tr('Same folder')), icon: Icon(Icons.folder_outlined)),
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
