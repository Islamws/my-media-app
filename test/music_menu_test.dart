import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Music top bar has no menu behind dots: Search and Settings are
/// buttons. Tabs, Appearance and View live in Settings; the equalizer in Now
/// playing.

void main() {
  final music = File('lib/music_page.dart').readAsStringSync();

  test('no three-dot menu in the bar', () {
    final bar = music.substring(music.indexOf('List<Widget> musicBarActions('));
    final end = bar.indexOf('\n}\n');
    final body = bar.substring(0, end);
    expect(body, isNot(contains('GlassMenuButton')));
    expect(body, contains('const ReportAction(),'));
    expect(body, contains("tooltip: tr('Search')"));
    expect(body, contains("tooltip: tr('Settings')"));
  });

  test('search still searches the folder he is in', () {
    expect(music, contains('folder: musicNav.path == musicRoot ? null : musicNav.path'));
  });

  test('the moved entries are in Settings', () {
    final settings = File('lib/settings_page.dart').readAsStringSync();
    for (final moved in ["'Tabs'", "'Appearance'", "'View'", "'Rescan'"]) {
      expect(settings, contains(moved), reason: moved);
    }
  });

  test('the equalizer sits in Now playing', () {
    final now = File('lib/now_playing_page.dart').readAsStringSync();
    expect(now, contains('openMusicEqualizer(context)'));
  });
}
