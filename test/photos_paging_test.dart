import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photos_page.dart';

/// The grid holds only the tiles he can reach and grows as he scrolls.

PhotoFile p(String path, int i) =>
    PhotoFile(path, 1, DateTime.fromMillisecondsSinceEpoch(i));

void main() {
  final many = [for (var i = 0; i < 1000; i++) p('/dcim/$i.jpg', i)];

  test('the list starts as a prefix of the order', () {
    final page = pagedPhotos(many, 200);
    expect(page.length, 200);
    expect(page.first.path, '/dcim/0.jpg');
    expect(page.last.path, '/dcim/199.jpg');
    expect(identical(pagedPhotos(many, 5000), many), isTrue,
        reason: 'a small album is handed over whole, in its own order');
  });

  test('the grid grows as he scrolls and never reorders', () {
    final page = File('lib/photos_page.dart').readAsStringSync();
    expect(page, contains('pagedPhotos(shown, _pageLimit)'));
    expect(page, contains('_pageLimit += _pageStep'));
    expect(page, contains('NotificationListener<ScrollNotification>'));
    expect(page, contains('itemCount: paged.length'));
    expect(page, contains('viewerTargetFor(shown, i)'),
        reason: 'the viewer still pages through the whole album');
  });

  test('a new album or order starts paging again', () {
    final page = File('lib/photos_page.dart').readAsStringSync();
    expect(page, contains("final pageKey = '\${folder.path}#\${_sort.name}';"));
    expect(page, contains('_pageLimit = _pageStep;'));
  });
}
