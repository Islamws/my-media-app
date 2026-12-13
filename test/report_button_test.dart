import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Report switch is only useful if the button is really in every top bar,
/// so this fails the build when a screen grows a bar without it.
void main() {
  test('every screen with a top bar offers the Report button', () {
    final missing = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final src = entity.readAsStringSync();
      if (!src.contains('AppBar(')) continue;
      if (src.contains('ReportAction')) continue;
      // The Music shell draws its bar through this helper, which carries it.
      if (src.contains('musicBarActions')) continue;
      missing.add(entity.path);
    }
    expect(missing, isEmpty,
        reason: 'These screens have a top bar but no Report button: $missing');
  });
}
