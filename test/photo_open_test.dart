import 'package:all_in_one/photos_page.dart';
import 'package:all_in_one/sort_order.dart';
import 'package:flutter_test/flutter_test.dart';

/// Inside an album the grid draws its photos in the chosen order, and a tap
/// has to open the photo under the finger. Indexing into the album's own
/// (unsorted) list opened a completely different picture.

PhotoFolder album() => PhotoFolder('/storage/emulated/0/DCIM/Camera', [
      // Newest first, as the library hands them over, with Arabic names.
      PhotoFile('/storage/emulated/0/DCIM/Camera/صورة-بغداد.jpg', 300,
          DateTime(2026, 12, 14, 9)),
      PhotoFile('/storage/emulated/0/DCIM/Camera/IMG_2026_11_07.jpg', 200,
          DateTime(2026, 11, 7, 20)),
      PhotoFile('/storage/emulated/0/DCIM/Camera/أحمد.jpg', 100,
          DateTime(2026, 10, 1, 8)),
    ]);

void main() {
  test('a tap opens the photo the grid is showing, in every order', () {
    for (final sort in SortOrder.values) {
      final shown = orderedPhotos(album(), sort);
      for (var i = 0; i < shown.length; i++) {
        final target = viewerTargetFor(shown, i);
        final opened = target.photos[target.index];
        expect(opened.path, shown[i].path,
            reason: 'tile $i under $sort must open the same photo');
      }
    }
  });

  test('the old way is the bug: the album list is a different order', () {
    final folder = album();
    final shown = orderedPhotos(folder, SortOrder.nameNatural);
    final wrong = <String>[];
    for (var i = 0; i < shown.length; i++) {
      if (folder.photos[i].path != shown[i].path) wrong.add(shown[i].path);
    }
    expect(wrong, isNotEmpty,
        reason: 'if these ever match, this test stops proving anything');
  });

  test('a swipe carries on in the order he sees', () {
    final shown = orderedPhotos(album(), SortOrder.nameNatural);
    final target = viewerTargetFor(shown, 0);
    expect(target.photos.map((p) => p.path).toList(),
        shown.map((p) => p.path).toList());
  });
}
