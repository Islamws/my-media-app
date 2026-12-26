import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Music top bar is one menu. Search lives inside it, in the order he
/// asked for, one word a line, and the menu drops down from the dots.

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

  test('the order is search, tabs, appearance, view, rescan, equalizer', () {
    final search = at("value: 'search'");
    final tabs = at("value: 'tabs'");
    final look = at("value: 'look'");
    final view = at("value: 'view'");
    final rescan = at("value: 'rescan'");
    final eq = at("value: 'eq'");
    expect(search, lessThan(tabs));
    expect(tabs, lessThan(look));
    expect(look, lessThan(view));
    expect(view, lessThan(rescan));
    expect(rescan, lessThan(eq));
  });

  test('every line is one word', () {
    for (final label in [
      "Text(tr('Search'))",
      "Text(tr('Tabs'))",
      "Text(tr('Appearance'))",
      "Text(tr('View'))",
      "Text(tr('Rescan'))",
      "Text(tr('Equalizer'))",
    ]) {
      expect(music, contains(label), reason: label);
    }
    for (final gone in ['Rescan songs', 'Music tabs', 'View & sort']) {
      expect(music, isNot(contains("Text(tr('$gone'))")), reason: gone);
    }
  });

  test('search still searches the folder he is in', () {
    expect(music, contains("case 'search':"));
    expect(
        music,
        contains(
            'openGlobalSearch(context,\n                folder: musicNav.path == musicRoot ? null : musicNav.path);'));
  });
}
