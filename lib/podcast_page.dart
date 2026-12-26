import 'diagnostics.dart';
import 'package:flutter/material.dart';

import 'library.dart';
import 'music_playback.dart';
import 'music_podcast_store.dart';
import 'music_podcasts.dart';
import 'music_ui.dart';
import 'net_json.dart';
import 'app_language.dart' show tr;

/// A show's episodes: play one, or keep it on the phone for later.
class PodcastPage extends StatefulWidget {
  final Podcast podcast;
  const PodcastPage({super.key, required this.podcast});

  @override
  State<PodcastPage> createState() => _PodcastPageState();
}

class _PodcastPageState extends State<PodcastPage> {
  PodcastFeed? _feed;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    podcastDownloads.load();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final feed = await PodcastDirectory.feed(widget.podcast.feedUrl);
      if (!mounted) return;
      setState(() {
        _feed = feed;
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
        _error = 'This podcast could not be loaded.';
        _loading = false;
      });
    }
  }

  void _tell(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  Future<void> _play(PodcastEpisode e) async {
    final saved = podcastDownloads.byUrl(e.url);
    if (saved != null) {
      await playQueue(
        [Track(path: saved.path, title: saved.title, artist: widget.podcast.name)],
        0,
      );
      return;
    }
    try {
      await playStream(
        e.url,
        title: e.title,
        subtitle: widget.podcast.name,
        artUrl: widget.podcast.artwork,
        // Podcast audio is a media stream like radio: many feeds still
        // publish plain http addresses.
        allowHttp: true,
      );
    } on NetError catch (error) {
      _tell('${e.title}: ${error.message}');
    } catch (_) {
      _tell('${e.title} could not be played');
    }
  }

  Future<void> _download(PodcastEpisode e) async {
    final done = await podcastDownloads.download(widget.podcast, e);
    if (!mounted) return;
    final message = done != null
        ? 'Saved "${e.title}" on the phone'
        : (podcastDownloads.errors[e.url] ?? 'The episode could not be saved');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(message))));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final feed = _feed;
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],
        title: Text(widget.podcast.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.podcasts, size: 56),
                      const SizedBox(height: 12),
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                        label: Text(tr('Try again')),
                      ),
                    ],
                  ),
                )
              : ListenableBuilder(
                  listenable: podcastDownloads,
                  builder: (context, _) {
                    final episodes = feed?.episodes ?? const <PodcastEpisode>[];
                    return ListView.builder(
                      padding: EdgeInsets.only(
                          bottom: MediaQuery.paddingOf(context).bottom + 24),
                      itemCount: episodes.length + 1,
                      itemBuilder: (context, i) {
                        if (i == 0) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CoverArt(
                                  url: widget.podcast.artwork,
                                  size: 104,
                                  radius: 20,
                                  fallback: Icons.podcasts,
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(widget.podcast.name,
                                          style: t.titleMedium?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              height: 1.2),
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis),
                                      if (widget.podcast.artist.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(widget.podcast.artist,
                                            style: t.bodySmall?.copyWith(
                                                color: scheme.onSurfaceVariant),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis),
                                      ],
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: scheme.primary
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          tr('${episodes.length} episodes'),
                                          style: t.labelSmall?.copyWith(
                                              color: scheme.primary,
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        final e = episodes[i - 1];
                        final saved = podcastDownloads.byUrl(e.url);
                        final progress = podcastDownloads.progress[e.url];
                        final date = e.date;
                        final bits = <String>[
                          if (date != null) '${date.day}/${date.month}/${date.year}',
                          if (e.durationText.isNotEmpty) e.durationText,
                          if (saved != null) 'saved',
                        ];
                        return ListTile(
                          contentPadding:
                              const EdgeInsets.fromLTRB(16, 2, 8, 2),
                          title: Text(e.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: t.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600)),
                          subtitle: bits.isEmpty
                              ? null
                              : Text(bits.join(' · '),
                                  style: t.bodySmall
                                      ?.copyWith(color: scheme.onSurfaceVariant)),
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: (saved != null ? scheme.primary : scheme.onSurface)
                                  .withValues(alpha: 0.12),
                            ),
                            child: Icon(
                              saved != null
                                  ? Icons.download_done_rounded
                                  : Icons.play_arrow_rounded,
                              size: 20,
                              color: saved != null
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                          trailing: progress != null
                              ? SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CircularProgressIndicator(
                                      value: progress == 0 ? null : progress,
                                      strokeWidth: 2.5),
                                )
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.play_arrow),
                                      tooltip: tr('Play'),
                                      onPressed: () => _play(e),
                                    ),
                                    IconButton(
                                      icon: Icon(saved != null
                                          ? Icons.download_done
                                          : Icons.download_outlined),
                                      tooltip: saved != null ? 'Saved on the phone' : 'Save for offline',
                                      onPressed: saved != null ? null : () => _download(e),
                                    ),
                                  ],
                                ),
                          onTap: () => _play(e),
                        );
                      },
                    );
                  },
                ),
    );
  }
}

/// The episodes kept on the phone.
class PodcastDownloadsPage extends StatelessWidget {
  const PodcastDownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: Text(tr('Saved episodes'))),
      body: ListenableBuilder(
        listenable: podcastDownloads,
        builder: (context, _) {
          final items = podcastDownloads.items;
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(tr('No episodes saved yet.\nOpen a podcast and tap the download button to keep an episode on the phone.'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.builder(
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final e = items[i];
              return ArtTile(
                art: CoverArt(url: e.artwork, size: 52, fallback: Icons.podcasts),
                title: e.title,
                subtitle: e.podcast,
                trailing: QuietButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: tr('Delete the file'),
                  onPressed: () => podcastDownloads.remove(e),
                ),
                onTap: () => playQueue(
                  [Track(path: e.path, title: e.title, artist: e.podcast)],
                  0,
                ),
              );
            },
          );
        },
      ),
    );
  }
}
