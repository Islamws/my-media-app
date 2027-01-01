import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Music top bar is one menu: Search and Settings. Tabs, Appearance,
/// View and Rescan moved into Settings; the equalizer into Now playing.

void main() {
  final music = File('lib/music_page.dart').readAsStringSync();

  int at(String needle) {
    final i = music.indexOf(needle);
    expect(i, isNonNegative, reason: 'missing: $needle');
    return i;
  }

  test('the search icon is out of the top bar', () {
    expect(music, isNot(contains('icon: const Icon(Icons.search)')));
    expect(music, contains('const ReportAction(),'));
  });

  test('the menu is the same dropdown as everywhere else', () {
    expect(music, contains('GlassMenuButton<String>('));
    expect(music, contains("icon: const Icon(Icons.more_vert)"));
  });

  test('the menu is search, then settings; the rest lives in Settings', () {
    expect(at("value: 'search'"), lessThan(at("value: 'settings'")));
    expect(music, contains("Text(tr('Search'))"));
    expect(music, contains("Text(tr('Settings'))"));
    for (final gone in ['tabs', 'look', 'view', 'rescan', 'eq']) {
      expect(music, isNot(contains("value: '$gone'")), reason: gone);
    }
    final settings = File('lib/settings_page.dart').readAsStringSync();
    for (final moved in ["'Tabs'", "'Appearance'", "'View'", "'Rescan'"]) {
      expect(settings, contains(moved), reason: moved);
    }
  });

  test('the equalizer sits in Now playing', () {
    final now = File('lib/now_playing_page.dart').readAsStringSync();
    expect(now, contains('openMusicEqualizer(context)'));
  });

  test('search still searches the folder he is in', () {
    expect(music, contains("case 'search':"));
    expect(
        music,
        contains(
            'openGlobalSearch(context,\n                folder: musicNav.path == musicRoot ? null : musicNav.path);'));
  });
}
