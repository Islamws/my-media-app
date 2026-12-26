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

  test('the order is search, editor, appearance, view, rescan', () {
    final search = at("value: 'search'");
    final editor = at("value: 'editor'");
    final look = at("value: 'look'");
    final view = at("value: 'view'");
    final rescan = at("value: 'rescan'");
    expect(search, lessThan(editor));
    expect(editor, lessThan(look));
    expect(look, lessThan(view));
    expect(view, lessThan(rescan));
  });

  test('every line is one word', () {
    for (final label in [
      "Text(tr('Search'))",
      "Text(tr('Editor'))",
      "Text(tr('Appearance'))",
      "Text(tr('View'))",
      "Text(tr('Rescan'))",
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
