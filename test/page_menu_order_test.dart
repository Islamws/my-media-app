import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Photos page menu lists its entries in the order the owner chose.
void main() {
  test('photos page menu order and names', () {
    final src = File('lib/photos_page.dart').readAsStringSync();
    final start = src.indexOf('List<GlassMenuItem<String>> _pageMenuItems()');
    final body = src.substring(start, src.indexOf('];', start));
    final labels = [
      for (final m in RegExp(r"GlassMenuItem\('\w+',\s*'([^']+)'").allMatches(body))
        m.group(1)!
    ];
    expect(labels, [
      'Search', 'Sort', 'Collage', 'Appearance', 'View', 'Rescan', 'Bin',
      'Show', 'Favorites', 'Private', 'Report', 'Backup', 'Restore', 'About',
    ]);
  });

  test('files page menu order and names', () {
    final src = File('lib/file_manager_page.dart').readAsStringSync();
    final start = src.indexOf("// The order and names the owner chose.");
    final body = src.substring(start, src.indexOf('          ],', start));
    final labels = [
      for (final m in RegExp(r"title: (?:const )?Text\('([^']+)'\)").allMatches(body))
        m.group(1)!
    ];
    expect(labels, [
      'Search', 'Sort', 'Appearance', 'View', 'New', 'Bin', 'Show',
      'Favorites', 'Analyzer', 'Private', 'Report', 'Backup', 'Restore', 'About',
    ]);
  });
}
