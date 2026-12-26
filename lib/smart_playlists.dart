import 'library.dart';

/// Auto-updating playlists derived from the existing music library and play counts.
/// Never touches or alters manual playlists stored in [PlaylistStore].
enum SmartPlaylistKind {
  recentlyAdded('smart:recent', 'Recently added', 'Latest 50 songs by date'),
  mostPlayed('smart:most', 'Most played', 'Songs you play the most'),
  neverPlayed('smart:never', 'Never played', 'Rediscover unplayed songs'),
  longListens('smart:long', 'Long listens', 'Tracks 5 minutes or longer');

  final String id;
  final String title;
  final String subtitle;

  const SmartPlaylistKind(this.id, this.title, this.subtitle);

  static SmartPlaylistKind? byId(String id) {
    for (final kind in SmartPlaylistKind.values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}

class SmartPlaylists {
  static const int recentLimit = 50;
  static const int longThresholdMs = 5 * 60 * 1000;

  static bool isSmartId(String id) => SmartPlaylistKind.byId(id) != null;

  /// Computes the track list for [kind] using [tracks] and optional [plays] map.
  static List<Track> tracksFor(
    SmartPlaylistKind kind,
    List<Track> tracks, {
    Map<String, int> plays = const {},
  }) {
    if (tracks.isEmpty) return const [];
    switch (kind) {
      case SmartPlaylistKind.recentlyAdded:
        final sorted = List<Track>.from(tracks)
          ..sort((a, b) => b.modified.compareTo(a.modified));
        return sorted.length > recentLimit
            ? sorted.sublist(0, recentLimit)
            : sorted;

      case SmartPlaylistKind.mostPlayed:
        final played = tracks.where((t) => (plays[t.path] ?? 0) > 0).toList()
          ..sort((a, b) {
            final cmp = (plays[b.path] ?? 0).compareTo(plays[a.path] ?? 0);
            return cmp != 0 ? cmp : a.title.compareTo(b.title);
          });
        return played;

      case SmartPlaylistKind.neverPlayed:
        return tracks.where((t) => (plays[t.path] ?? 0) == 0).toList()
          ..sort((a, b) => a.title.compareTo(b.title));

      case SmartPlaylistKind.longListens:
        return tracks.where((t) => t.durationMs >= longThresholdMs).toList()
          ..sort((a, b) => b.durationMs.compareTo(a.durationMs));
    }
  }
}
