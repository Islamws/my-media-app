import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Cut video is gone from the app: it is not in the tools list, it has no
/// route, and nothing navigates to it. Cutting is the editor's job now.

void main() {
  final tools = File('lib/video_tools_page.dart').readAsStringSync();

  test('the tools list has no cut tool', () {
    expect(tools, isNot(contains('Cut video')));
    expect(tools, isNot(contains('VTool.cut')));
    expect(tools, contains('enum VTool { compress, crop, mp3, watermark, unwatermark, rotate }'));
  });

  test('the cut screen and its guard are gone, not hidden', () {
    expect(tools, isNot(contains('Remove this part')));
    expect(tools, isNot(contains('coversWholeVideo')));
    expect(File('test/cut_guard_test.dart').existsSync(), isFalse);
  });

  test('nothing in the app navigates to a cut tool', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      if (text.contains("VTool.cut") || text.contains("byName('cut')")) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty);
  });

  test('the tools that stay are still there', () {
    for (final label in ['Compress', 'Crop', 'Extract MP3', 'Add watermark',
      'Remove watermark', 'Rotate']) {
      expect(tools, contains("'$label'"), reason: '$label must survive');
    }
  });
}
