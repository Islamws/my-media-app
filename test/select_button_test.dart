import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A Select button beside search starts selection mode without a long press,
/// in Videos, Photos and Files.

void main() {
  final videos = File('lib/video_page.dart').readAsStringSync();
  final photos = File('lib/photos_page.dart').readAsStringSync();
  final files = File('lib/file_manager_page.dart').readAsStringSync();

  test('Videos has a select toggle in its top bar', () {
    expect(videos, contains("tooltip: _selecting ? 'Stop selecting' : 'Select'"));
    expect(videos, contains('bool _selecting = false;'));
    // Search moved into the menu, so the toggle is the only button beside the
    // dots while a folder is open.
    expect(videos, contains('actions: [\n          const ReportAction(),\n          if (inFolder)'));
    expect(videos, contains('inFolder && (_selecting || _sel.isNotEmpty)'),
        reason: 'the count bar shows as soon as selection mode starts');
  });

  test('Photos and Files have the same toggle', () {
    for (final (name, src) in [('photos', photos), ('files', files)]) {
      expect(src, contains('void _toggleSelectMode()'), reason: '$name');
      expect(src, contains("tooltip: _selecting ? 'Stop selecting' : 'Select'"),
          reason: '$name');
      expect(src, contains('bool _selectMode = false;'), reason: '$name');
    }
  });

  test('a tap ticks items once selection mode is on', () {
    expect(videos, contains('selecting ? _toggle(paths[i]) : _playFile'));
    expect(files, contains('_selecting ? _toggle(e.path) : _open(e)'));
  });
}
