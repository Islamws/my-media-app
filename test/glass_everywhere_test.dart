import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every sheet in the app opens with the same glass material, through one
/// helper, so they cannot drift apart.

void main() {
  final lib = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  test('no sheet is opened with a flat panel', () {
    final offenders = <String>[];
    for (final f in lib) {
      if (f.path.endsWith('glass_sheet.dart')) continue;
      if (f.readAsStringSync().contains('showModalBottomSheet')) offenders.add(f.path);
    }
    expect(offenders, isEmpty,
        reason: 'every sheet must go through showGlassSheet');
  });

  test('the sheets that open go through the glass helper', () {
    var sheets = 0;
    for (final f in lib) {
      final src = f.readAsStringSync();
      final n = RegExp(r'showGlassSheet<').allMatches(src).length;
      if (n == 0) continue;
      sheets += n;
      expect(src, contains("glass_sheet.dart'"),
          reason: '${f.path} must import the shared glass sheet');
    }
    // 40 sheets until the album menu stopped being two steps: the three-dot
    // menu inside an album now opens the album actions directly instead of a
    // sheet that opens another sheet.
    expect(sheets, greaterThanOrEqualTo(39), reason: 'the whole app was covered');
  });

  test('three-dot menus open with the same glass', () {
    final offenders = <String>[];
    for (final f in lib) {
      if (f.path.endsWith('glass_sheet.dart')) continue;
      if (f.readAsStringSync().contains('PopupMenuButton')) offenders.add(f.path);
    }
    expect(offenders, isEmpty, reason: 'menus go through GlassMenuButton too');
    expect(File('lib/glass_sheet.dart').readAsStringSync(),
        contains('class GlassMenuButton<T>'));
  });

  test('the helper wraps the content, it does not replace it', () {
    final helper = File('lib/glass_sheet.dart').readAsStringSync();
    expect(helper, contains('builder: (ctx) => GlassSheet('));
    expect(helper, contains('backgroundColor: Colors.transparent'));
    expect(helper, contains('elevation: 0'));
    // The helper itself must call the framework, never itself.
    final body = helper.substring(helper.indexOf('Future<T?> showGlassSheet<T>('));
    expect(RegExp(r'showModalBottomSheet<').allMatches(body).length, 1);
  });
}
