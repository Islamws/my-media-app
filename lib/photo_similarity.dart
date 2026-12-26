/// Perceptual image hashing (64-bit dHash) to find visually similar photos
/// even when resized or recompressed (e.g., WhatsApp copies).
///
/// Pure Dart with zero external dependencies.
class SimilarPhoto {
  final String path;
  final int bytes;
  final int dHash;

  const SimilarPhoto({
    required this.path,
    required this.bytes,
    required this.dHash,
  });
}

class SimilarPhotoGroup {
  final List<SimilarPhoto> items;

  const SimilarPhotoGroup(this.items);

  /// Extra bytes used if keeping the largest/highest-quality photo.
  int get extraBytes {
    if (items.length <= 1) return 0;
    final sorted = List<SimilarPhoto>.from(items)
      ..sort((a, b) => b.bytes.compareTo(a.bytes));
    return sorted.skip(1).fold(0, (sum, item) => sum + item.bytes);
  }
}

class PhotoSimilarity {
  /// Default Hamming distance threshold (out of 64 bits) for visually similar images.
  static const int defaultMaxDistance = 8;

  /// Computes a 64-bit horizontal difference hash from a 9x8 grayscale grid
  /// (72 luminance samples in row-major order).
  static int computeDHash(List<int> grayscale9x8) {
    if (grayscale9x8.length != 72) {
      throw ArgumentError.value(
        grayscale9x8.length,
        'grayscale9x8.length',
        'Expected 72 samples (9x8)',
      );
    }
    var hash = 0;
    var bit = 0;
    for (var y = 0; y < 8; y++) {
      final row = y * 9;
      for (var x = 0; x < 8; x++) {
        if (grayscale9x8[row + x] < grayscale9x8[row + x + 1]) {
          hash |= 1 << bit;
        }
        bit++;
      }
    }
    return hash;
  }

  /// Downsamples an RGBA byte buffer into a 9x8 grayscale luminance grid.
  static List<int> grayscale9x8FromRgba(List<int> rgba, int width, int height) {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
      return const [];
    }
    final out = List<int>.filled(72, 0);
    for (var gy = 0; gy < 8; gy++) {
      final y0 = (gy * height) ~/ 8;
      final y1 = ((gy + 1) * height) ~/ 8;
      for (var gx = 0; gx < 9; gx++) {
        final x0 = (gx * width) ~/ 9;
        final x1 = ((gx + 1) * width) ~/ 9;
        var sum = 0;
        var count = 0;
        for (var y = y0; y < (y1 > y0 ? y1 : y0 + 1) && y < height; y++) {
          for (var x = x0; x < (x1 > x0 ? x1 : x0 + 1) && x < width; x++) {
            final idx = (y * width + x) * 4;
            final r = rgba[idx];
            final g = rgba[idx + 1];
            final b = rgba[idx + 2];
            sum += (r * 299 + g * 587 + b * 114) ~/ 1000;
            count++;
          }
        }
        out[gy * 9 + gx] = count == 0 ? 0 : sum ~/ count;
      }
    }
    return out;
  }

  /// Number of differing bits between two 64-bit hashes.
  static int hammingDistance(int a, int b) {
    var x = a ^ b;
    var count = 0;
    while (x != 0) {
      x &= x - 1;
      count++;
    }
    return count;
  }

  /// Groups visually similar photos whose [dHash] Hamming distance is <= [maxDistance].
  /// Photos inside each group are ordered largest-first so the best copy comes first.
  static List<SimilarPhotoGroup> groupSimilar(
    List<SimilarPhoto> photos, {
    int maxDistance = defaultMaxDistance,
  }) {
    final used = List<bool>.filled(photos.length, false);
    final groups = <SimilarPhotoGroup>[];

    for (var i = 0; i < photos.length; i++) {
      if (used[i]) continue;
      final cluster = <SimilarPhoto>[photos[i]];
      used[i] = true;
      for (var j = i + 1; j < photos.length; j++) {
        if (used[j]) continue;
        if (hammingDistance(photos[i].dHash, photos[j].dHash) <= maxDistance) {
          cluster.add(photos[j]);
          used[j] = true;
        }
      }
      if (cluster.length >= 2) {
        cluster.sort((a, b) => b.bytes.compareTo(a.bytes));
        groups.add(SimilarPhotoGroup(cluster));
      }
    }
    groups.sort((a, b) => b.extraBytes.compareTo(a.extraBytes));
    return groups;
  }
}
