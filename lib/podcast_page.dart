import 'package:flutter/material.dart';

import 'library.dart';
import 'music_playback.dart';
import 'music_podcast_store.dart';
import 'music_podcasts.dart';
import 'net_json.dart';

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
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _play(PodcastEpisode e) async {
    if (!e.url.toLowerCase().startsWith('https://')) {
      _tell('This episode is only offered over an insecure address, so it was not opened.');
      return;
    }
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
      );
    } on NetError catch (error) {
      _tell(error.message);
    }
  }

  Future<void> _download(PodcastEpisode e) async {
    if (!e.url.toLowerCase().startsWith('https://')) {
      _tell('This episode is only offered over an insecure address, so it was not saved.');
      return;
    }
    final done = await podcastDownloads.download(widget.podcast, e);
    if (!mounted) return;
    final message = done != null
        ? 'Saved "${e.title}" on the phone'
        : (podcastDownloads.errors[e.url] ?? 'The episode could not be saved');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final feed = _feed;
    return Scaffold(
      appBar: AppBar(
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
                        label: const Text('Try again'),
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
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _Art(url: widget.podcast.artwork, size: 96),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(widget.podcast.name,
                                          style: t.titleMedium,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis),
                                      if (widget.podcast.artist.isNotEmpty)
                                        Text(widget.podcast.artist,
                                            style: t.bodySmall,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 6),
                                      Text('${episodes.length} episodes',
                                          style: t.bodySmall?.copyWith(
                                              color: scheme.onSurfaceVariant)),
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
                          title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: bits.isEmpty ? null : Text(bits.join(' · ')),
                          leading: Icon(
                            saved != null ? Icons.download_done : Icons.podcasts,
                            color: saved != null ? scheme.primary : null,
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
                                      tooltip: 'Play',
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

/// A podcast cover from the web, with a plain icon when it cannot load.
class _Art extends StatelessWidget {
  final String url;
  final double size;
  const _Art({required this.url, this.size = 56});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = Container(
      width: size,
      height: size,
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.podcasts, size: size * 0.45, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: url.isEmpty
          ? empty
          : Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => empty,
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
      appBar: AppBar(title: const Text('Saved episodes')),
      body: ListenableBuilder(
        listenable: podcastDownloads,
        builder: (context, _) {
          final items = podcastDownloads.items;
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No episodes saved yet.\nOpen a podcast and tap the download button to keep an episode on the phone.',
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
              return ListTile(
                leading: const Icon(Icons.download_done),
                title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(e.podcast, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete the file',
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
