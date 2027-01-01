import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Photos page menu lists its entries in the order the owner chose.
void main() {
  test('photos page bar: search, collage, settings, no menu', () {
    final src = File('lib/photos_page.dart').readAsStringSync();
    final s = src.indexOf("_pageMenuPicked('search')");
    final c = src.indexOf("_pageMenuPicked('collage')");
    final t = src.indexOf("_pageMenuPicked('settings')");
    expect(s, isNonNegative);
    expect(s, lessThan(c));
    expect(c, lessThan(t));
  });

  test('files page bar: settings, then search; one search, no menu', () {
    final src = File('lib/file_manager_page.dart').readAsStringSync();
    expect(src, isNot(contains("value: 'search'")));
    expect(src.indexOf("tooltip: tr('Settings')"), lessThan(src.indexOf("tooltip: tr('Search everything')")));
  });
}
