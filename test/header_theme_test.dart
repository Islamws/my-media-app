import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One header for the whole app: transparent, no tint, no lift, so every screen
/// is one colour from the status bar down. The full-screen editors that paint
/// their own dark bar keep it on purpose; they are not on his background.

void main() {
  final main = File('lib/main.dart').readAsStringSync();

  test('the header has no colour of its own anywhere', () {
    expect(main, contains('backgroundColor: Colors.transparent'));
    expect(main, contains('surfaceTintColor: Colors.transparent'));
    expect(main, contains('scrolledUnderElevation: 0'));
    expect(main, isNot(contains('Colors.black.withValues(alpha: 0.28)')),
        reason: 'that was the band');
  });

  test('the status bar icons stay light', () {
    expect(main, contains('systemOverlayStyle: SystemUiOverlayStyle.light'));
  });

  test('the header theme is not conditional on a background being chosen', () {
    final theme = main.substring(main.indexOf('appBarTheme:'));
    expect(theme.substring(0, 400), isNot(contains('custom ?')),
        reason: 'one header, whether or not he picked a picture');
  });

  test('only the full-screen editors paint their own bar', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      if (!text.contains('AppBar(')) continue;
      // A colour set inside an AppBar's own arguments.
      final appBar = text.substring(text.indexOf('AppBar('));
      final head = appBar.substring(0, appBar.length < 300 ? appBar.length : 300);
      if (head.contains('backgroundColor:')) offenders.add(f.path);
    }
    const allowed = {
      'lib/editor/editor_page.dart',
      'lib/photo_editor_page.dart',
      'lib/photo_tools.dart',
      'lib/video_tools_page.dart',
      'lib/now_playing_page.dart', // transparent, and the reference
    };
    expect(offenders.toSet().difference(allowed), isEmpty,
        reason: 'a screen painting its own header colour would band again');
  });
}
