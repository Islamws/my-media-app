import 'package:all_in_one/library.dart';
import 'package:all_in_one/smart_playlists.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final tracks = <Track>[
    const Track(path: '/m/a.mp3', title: 'Alpha', modified: 100, durationMs: 180000),
    const Track(path: '/m/b.mp3', title: 'Beta', modified: 300, durationMs: 420000),
    const Track(path: '/m/c.mp3', title: 'Gamma', modified: 200, durationMs: 300000),
    const Track(path: '/m/d.mp3', title: 'Delta', modified: 400, durationMs: 60000),
  ];

  const plays = <String, int>{
    '/m/a.mp3': 5,
    '/m/c.mp3': 12,
  };

  test('recentlyAdded sorts newest first', () {
    final list = SmartPlaylists.tracksFor(SmartPlaylistKind.recentlyAdded, tracks);
    expect(list.map((t) => t.title).toList(), ['Delta', 'Beta', 'Gamma', 'Alpha']);
  });

  test('mostPlayed keeps only played songs sorted by count descending', () {
    final list = SmartPlaylists.tracksFor(
      SmartPlaylistKind.mostPlayed,
      tracks,
      plays: plays,
    );
    expect(list.map((t) => t.title).toList(), ['Gamma', 'Alpha']);
  });

  test('neverPlayed lists songs with zero plays alphabetically', () {
    final list = SmartPlaylists.tracksFor(
      SmartPlaylistKind.neverPlayed,
      tracks,
      plays: plays,
    );
    expect(list.map((t) => t.title).toList(), ['Beta', 'Delta']);
  });

  test('longListens includes tracks >= 5 minutes sorted longest first', () {
    final list = SmartPlaylists.tracksFor(SmartPlaylistKind.longListens, tracks);
    expect(list.map((t) => t.title).toList(), ['Beta', 'Gamma']);
  });

  test('resolves smart playlist IDs cleanly', () {
    expect(SmartPlaylists.isSmartId('smart:recent'), isTrue);
    expect(SmartPlaylists.isSmartId('My Mix'), isFalse);
    expect(SmartPlaylistKind.byId('smart:long'), SmartPlaylistKind.longListens);
  });
}
