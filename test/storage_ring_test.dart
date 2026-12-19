import 'package:all_in_one/storage_ring.dart';
import 'package:all_in_one/storage_scan.dart';
import 'package:flutter_test/flutter_test.dart';

const gb = 1024 * 1024 * 1024;

void main() {
  final cats = {
    'Video': 76 * gb,
    'Audio': 23 * gb,
    'Images': 7 * gb,
    'Documents': 2 * gb,
    'Archives': 0,
    'Apps': 0,
    'Other': 2 * gb,
  };

  test('the system part is used space the scan cannot list', () {
    expect(systemBytes(used: 164 * gb, counted: 110 * gb), 54 * gb);
    expect(systemBytes(used: 100 * gb, counted: 110 * gb), 0);
  });

  test('the ring is each type of the whole volume, then the system, then free', () {
    final pieces = ringPieces(
        categories: cats, order: storageCategories, total: 220 * gb, used: 164 * gb);
    expect(pieces.map((p) => p.label).toList(),
        ['Video', 'Audio', 'Images', 'Documents', 'Other', systemLabel]);
    expect(pieces.first.fraction, closeTo(76 / 220, 1e-9));
    expect(pieces.last.fraction, closeTo(54 / 220, 1e-9));
    final sum = pieces.fold<double>(0, (a, p) => a + p.fraction);
    expect(sum, closeTo(164 / 220, 1e-9));
  });

  test('without the volume size the types share the whole ring', () {
    final pieces = ringPieces(categories: cats, order: storageCategories);
    final sum = pieces.fold<double>(0, (a, p) => a + p.fraction);
    expect(sum, closeTo(1, 1e-9));
    expect(pieces.any((p) => p.label == systemLabel), isFalse);
  });

  test('the ring never runs past a full circle', () {
    final pieces = ringPieces(
        categories: cats, order: storageCategories, total: 50 * gb, used: 200 * gb);
    final sum = pieces.fold<double>(0, (a, p) => a + p.fraction);
    expect(sum, lessThanOrEqualTo(1.0 + 1e-9));
  });

  test('shares are of the files, and a sliver says so', () {
    expect(sharePercent(76 * gb, 110 * gb), '69%');
    expect(sharePercent(gb ~/ 5, 110 * gb), '<1%');
    expect(sharePercent(0, 110 * gb), '0%');
  });

  test('every file type has a colour', () {
    for (final c in storageCategories) {
      expect(storageColors[c], isNotNull, reason: c);
    }
  });
}
