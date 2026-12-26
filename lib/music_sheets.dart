import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'library.dart';
import 'music_lyrics.dart';
import 'music_playback.dart';
import 'net_json.dart';
import 'sleep_timer.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

// ---------------------------------------------------------------- queue

/// What is playing and what comes next, with a way to jump or drop a song.
void showQueueSheet(BuildContext context) {
  showGlassSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => StreamBuilder<SequenceState?>(
        stream: player.sequenceStateStream,
        initialData: player.sequenceState,
        builder: (ctx, snap) {
          final rows = currentQueue();
          final t = Theme.of(ctx).textTheme;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Row(
                  children: [
                    Text(tr('Queue'), style: t.titleLarge),
                    const SizedBox(width: 10),
                    Text(tr('${rows.length} songs'), style: t.bodySmall),
                  ],
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? Center(child: Text(tr('Nothing is queued.')))
                    : ListView.builder(
                        controller: scroll,
                        itemCount: rows.length,
                        itemBuilder: (ctx, i) {
                          final row = rows[i];
                          final scheme = Theme.of(ctx).colorScheme;
                          return ListTile(
                            dense: true,
                            leading: row.current
                                ? Icon(Icons.volume_up, color: scheme.primary)
                                : SizedBox(
                                    width: 24,
                                    child: Text('${i + 1}',
                                        textAlign: TextAlign.center,
                                        style: t.bodySmall),
                                  ),
                            title: Text(tr(row.title),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: row.current
                                    ? TextStyle(
                                        color: scheme.primary,
                                        fontWeight: FontWeight.w600)
                                    : null),
                            subtitle: row.subtitle.isEmpty
                                ? null
                                : Text(tr(row.subtitle),
                                    maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: row.current
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    tooltip: tr('Remove from queue'),
                                    onPressed: () async {
                                      final ok = await removeFromQueue(row.index);
                                      if (!ok && ctx.mounted) {
                                        ScaffoldMessenger.of(ctx)
                                          ..hideCurrentSnackBar()
                                          ..showSnackBar(SnackBar(
                                              content: Text(tr('This one cannot be removed now'))));
                                      }
                                    },
                                  ),
                            onTap: () => playQueueIndex(row.index),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

// --------------------------------------------------------------- sleep

/// The sleep timer: a number of minutes, or the end of the song playing.
Future<void> showSleepSheet(BuildContext context) async {
  await showGlassSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListenableBuilder(
        listenable: sleepTimer,
        builder: (ctx, _) {
          final t = Theme.of(ctx).textTheme;
          Widget option(IconData icon, String label, String sub, VoidCallback onTap) =>
              ListTile(
                leading: Icon(icon),
                title: Text(tr(label)),
                subtitle: Text(tr(sub)),
                onTap: () {
                  Navigator.pop(ctx);
                  onTap();
                },
              );
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text(tr('Sleep timer'), style: t.titleLarge),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    sleepTimer.active
                        ? 'The music stops by itself. The volume goes down first.'
                        : 'Stop the music after a while, or at the end of this song.',
                    style: t.bodySmall,
                  ),
                ),
                for (final minutes in [15, 30, 45, 60, 90])
                  option(
                    Icons.timer_outlined,
                    '$minutes minutes',
                    'Stops the music after $minutes minutes',
                    () => sleepTimer.start(Duration(minutes: minutes)),
                  ),
                option(
                  Icons.music_note_outlined,
                  'End of this song',
                  'Stops when the song playing now finishes',
                  sleepTimer.stopAtEndOfTrack,
                ),
                if (sleepTimer.active)
                  option(
                    Icons.timer_off_outlined,
                    'Turn the timer off',
                    'Keep playing',
                    sleepTimer.cancel,
                  ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    ),
  );
}

// -------------------------------------------------------------- lyrics

/// The song's words, timed when the source has them. The line being sung is
/// highlighted.
Future<void> showLyricsSheet(BuildContext context, {Track? track}) async {
  await showGlassSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => _LyricsView(track: track, scroll: scroll),
    ),
  );
}

class _LyricsView extends StatefulWidget {
  final Track? track;
  final ScrollController scroll;
  const _LyricsView({required this.track, required this.scroll});

  @override
  State<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<_LyricsView> {
  Lyrics? _lyrics;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final track = widget.track ?? playingTrack;
    if (track == null) {
      setState(() {
        _loading = false;
        _error = 'Play a song from the phone to see its lyrics.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final cached = await _readCache(track);
    if (cached != null && mounted) {
      setState(() {
        _lyrics = cached;
        _loading = false;
      });
      return;
    }
    try {
      final found = await LyricsApi.find(track.title, track.artist,
          durationMs: track.durationMs);
      if (!mounted) return;
      if (found != null) await _writeCache(track, found);
      setState(() {
        _lyrics = found;
        _loading = false;
      });
    } on NetError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'The lyrics could not be loaded.';
        _loading = false;
      });
    }
  }

  static Future<File?> _cacheFile(Track t) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final d = Directory('${dir.path}/lyrics');
      await d.create(recursive: true);
      return File('${d.path}/${t.path.hashCode.toUnsigned(32).toRadixString(16)}.json');
    } catch (_) {
      return null;
    }
  }

  Future<Lyrics?> _readCache(Track t) async {
    try {
      final f = await _cacheFile(t);
      if (f == null || !await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return null;
      return Lyrics.fromJson(Map<String, dynamic>.from(j));
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(Track t, Lyrics lyrics) async {
    try {
      final f = await _cacheFile(t);
      await f?.writeAsString(jsonEncode(lyrics.toJson()));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final track = widget.track ?? playingTrack;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(tr('Lyrics'), style: t.titleLarge),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            track == null ? '' : [track.title, track.artist].where((e) => e.isNotEmpty).join(' · '),
            style: t.bodySmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.lyrics_outlined, size: 48),
                            const SizedBox(height: 10),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh),
                              label: Text(tr('Try again')),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _lyrics == null || _lyrics!.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(tr('No lyrics found for this song.'),
                                textAlign: TextAlign.center, style: t.bodyMedium),
                          ),
                        )
                      : _lyrics!.hasSynced
                          ? StreamBuilder<Duration>(
                              stream: player.positionStream,
                              builder: (context, snap) {
                                final pos = (snap.data ?? Duration.zero).inMilliseconds;
                                final lines = _lyrics!.synced;
                                final at = lyricIndexAt(lines, pos);
                                return ListView.builder(
                                  controller: widget.scroll,
                                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                                  itemCount: lines.length,
                                  itemBuilder: (context, i) => Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Text(
                                      lines[i].text,
                                      style: t.bodyLarge?.copyWith(
                                        height: 1.4,
                                        color: i == at
                                            ? scheme.primary
                                            : scheme.onSurface.withValues(alpha: 0.72),
                                        fontWeight:
                                            i == at ? FontWeight.w600 : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            )
                          : SingleChildScrollView(
                              controller: widget.scroll,
                              padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                              child: SelectableText(
                                _lyrics!.plain,
                                style: t.bodyLarge?.copyWith(height: 1.5),
                              ),
                            ),
        ),
      ],
    );
  }
}
