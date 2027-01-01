import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Video top bar is one menu. Search lives inside it, first, and the rest
/// follow in the order he asked for, one word a line.

void main() {
  final video = File('lib/video_page.dart').readAsStringSync();

  int at(String needle) {
    final i = video.indexOf(needle);
    expect(i, isNonNegative, reason: 'missing: $needle');
    return i;
  }

  test('the search icon is out of the top bar', () {
    expect(video, isNot(contains("tooltip: 'Search everything'")));
  });

  test('the menu is the same dropdown as everywhere else', () {
    expect(video, contains('GlassMenuButton<String>('));
    expect(video, contains("icon: const Icon(Icons.more_vert)"));
  });

  test('the menu is search and settings; the rest lives in Settings', () {
    expect(at("value: 'search'"), lessThan(at("value: 'settings'")));
    for (final gone in ['look', 'view', 'rescan', 'link', 'editor']) {
      expect(video, isNot(contains("value: '$gone'")), reason: gone);
    }
    final settings = File('lib/settings_page.dart').readAsStringSync();
    expect(settings, contains('openVideoLink(c)'));
    expect(settings, contains('openVideoEditor(c)'));
  });

  test('every line is one word', () {
    for (final label in [
      "Text(tr('Search'))",
      "Text(tr('Settings'))",
    ]) {
      expect(video, contains(label), reason: label);
    }
    for (final gone in ['Video editor', 'View & sort', 'Folder options']) {
      expect(video, isNot(contains("Text(tr('$gone'))")), reason: gone);
    }
  });

  test('search keeps the scope it had: the folder he is in', () {
    expect(video, contains("case 'search':"));
    expect(video,
        contains('openGlobalSearch(context, folder: inFolder ? openFolder : null);'));
  });

  test('the folder actions are still there, only inside a folder', () {
    expect(video, contains("value: 'folder'"));
    expect(video, contains('if (inFolder)'));
  });
}
