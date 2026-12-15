import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Selection mode never follows him into another folder or another tab: it
/// ends and the ticks go with it.

void main() {
  final videos = File('lib/video_page.dart').readAsStringSync();
  final photos = File('lib/photos_page.dart').readAsStringSync();
  final files = File('lib/file_manager_page.dart').readAsStringSync();

  test('opening a folder ends selection in all three', () {
    expect(videos, contains('setState(() { openFolder = dir; _leaveSelection(); })'));
    expect(photos, contains('openFolder = path;\n        _leaveSelection();'));
    expect(files, contains('_dir = dir;\n      _revealedFile = reveal;\n      _leaveSelection();'));
  });

  test('leaving the tab ends selection in all three', () {
    for (final (name, src) in [('videos', videos), ('photos', photos), ('files', files)]) {
      expect(src, contains('if (!widget.isActive && old.isActive'),
          reason: '$name must drop it when he leaves the tab');
      expect(src, contains('setState(_leaveSelection)'), reason: name);
    }
  });

  test('ending selection drops the ticks as well as the mode', () {
    for (final (name, src) in [('videos', videos), ('photos', photos), ('files', files)]) {
      expect(src, contains('void _leaveSelection()'), reason: name);
    }
    expect(videos, contains('_selecting = false;\n    _sel.clear();'));
    expect(photos, contains('_selectMode = false;\n    _selected.clear();'));
    expect(files, contains('_selectMode = false;\n    _selected.clear();'));
  });

  test('nothing clears the ticks without ending the mode', () {
    for (final (name, src) in [('videos', videos), ('photos', photos), ('files', files)]) {
      final bare = RegExp(r'_selected\.clear\(\)|_sel\.clear\(\)').allMatches(src).length;
      // The page's own helper, plus the bin in the Photos file which has no
      // selection mode of its own.
      final allowed = name == 'photos' ? 2 : 1;
      expect(bare, allowed, reason: '$name clears the set only inside _leaveSelection');
    }
  });
}
