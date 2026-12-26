import 'package:all_in_one/photo_similarity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('computeDHash produces identical hashes for identical brightness gradients', () {
    final a = List<int>.generate(72, (i) => (i % 9) * 20);
    final b = List<int>.generate(72, (i) => (i % 9) * 15 + 10);
    expect(PhotoSimilarity.computeDHash(a), PhotoSimilarity.computeDHash(b));
  });

  test('hammingDistance counts differing bits accurately', () {
    expect(PhotoSimilarity.hammingDistance(0, 0), 0);
    expect(PhotoSimilarity.hammingDistance(0x0A, 0x0F), 2);
    expect(PhotoSimilarity.hammingDistance(0xFF, 0x00), 8);
  });

  test('groupSimilar clusters close hashes and keeps largest copy first', () {
    final groups = PhotoSimilarity.groupSimilar([
      const SimilarPhoto(path: '/p/small.jpg', bytes: 200, dHash: 0xF0),
      const SimilarPhoto(path: '/p/orig.jpg', bytes: 900, dHash: 0xF1),
      const SimilarPhoto(path: '/p/other.jpg', bytes: 500, dHash: 0x00FFFF00),
    ], maxDistance: 4);

    expect(groups.length, 1);
    expect(groups.first.items.map((e) => e.path).toList(), ['/p/orig.jpg', '/p/small.jpg']);
    expect(groups.first.extraBytes, 200);
  });

  test('grayscale9x8FromRgba handles valid buffers and rejects invalid input', () {
    final rgba = List<int>.filled(9 * 8 * 4, 255);
    final grid = PhotoSimilarity.grayscale9x8FromRgba(rgba, 9, 8);
    expect(grid.length, 72);
    expect(grid.first, 255);
    expect(PhotoSimilarity.grayscale9x8FromRgba(const [], 0, 0), isEmpty);
  });
}
