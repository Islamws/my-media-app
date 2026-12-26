import 'dart:io';

import 'package:all_in_one/similar_photos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a brighter-to-the-right picture gives the opposite fingerprint', () {
    final rising = [for (var y = 0; y < 8; y++) for (var x = 0; x < 9; x++) x * 10];
    final falling = [for (var y = 0; y < 8; y++) for (var x = 0; x < 9; x++) 200 - x * 10];
    expect(differenceHash(rising), 0);
    expect(bitsApart(differenceHash(rising), differenceHash(falling)), 64);
  });

  test('look-alikes are grouped, different pictures are not', () {
    const base = 0x0F0F00FF33CC55AA;
    final groups = groupSimilar({
      '/a.jpg': base,
      '/a-whatsapp.jpg': base ^ 0x5, // two bits apart
      '/a-small.jpg': base ^ 0x100000, // one bit apart
      '/other.jpg': ~base, // every bit different
      '/alone.jpg': 0x123456789ABCDEF,
    });
    expect(groups.length, 1);
    expect(groups.first.toSet(), {'/a.jpg', '/a-whatsapp.jpg', '/a-small.jpg'});
  });

  test('pictures more than six bits apart stay apart', () {
    const base = 0x0F0F00FF33CC55AA;
    expect(groupSimilar({'/x': base, '/y': base ^ 0x7F}), isEmpty);
  });

  test('Photos menu opens it, and nothing is ticked for him', () {
    expect(File('lib/photos_page.dart').readAsStringSync(), contains('SimilarPhotosPage()'));
    final page = File('lib/similar_photos.dart').readAsStringSync();
    expect(page, contains('afterDelete: photoLibrary.remove'));
    expect(page.contains('_ticked.addAll'), isFalse);
  });
}
