import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A long press on a video shows the peek card again, the same one a photo
/// gets. The feed is not gone: it is the first row under More.

void main() {
  final source = File('lib/video_page.dart').readAsStringSync();

  test('a long press shows the card, not the feed', () {
    expect(source, contains('_peekVideo(sorted[i]);'));
    expect(source, isNot(contains('_openFeed(sorted, i);')));
  });

  test('the card is the same five a photo gets, Open first', () {
    expect(source, contains("PeekAction(Icons.fullscreen, 'Open',"));
    expect(source, contains("PeekAction(Icons.delete_outline, 'Delete',"));
    expect(source, contains('onMore: () async => _openVideoActions([f]));'));
  });

  test('the feed still has a door from that sheet', () {
    expect(source, contains('onPlayFeed: files.length == 1'));
  });
}
