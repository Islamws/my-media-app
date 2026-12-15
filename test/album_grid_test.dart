import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The album grid is fixed: same tile size, same gaps, columns that line up.

void main() {
  final page = File('lib/photos_page.dart').readAsStringSync();

  test('the album grid has a fixed column count and equal gaps', () {
    expect(page, contains('SliverGridDelegateWithFixedCrossAxisCount'));
    expect(page, contains('crossAxisCount: columns'));
    expect(page, contains('mainAxisSpacing: 12'));
    expect(page, contains('crossAxisSpacing: 12'));
    expect(page, contains('final columns = (width / 190).round().clamp(2, 6);'));
  });

  test('every tile is a square picture with one line of caption', () {
    expect(page, contains('AspectRatio(\n                aspectRatio: 1,'));
    expect(page, contains("maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall"),
        reason: 'the count never wraps to a second line');
    expect(page, contains("maxLines: 1, overflow: TextOverflow.ellipsis, style: style"),
        reason: 'a long album name is cut, not wrapped');
  });
}
