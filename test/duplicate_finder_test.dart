import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/duplicate_finder.dart';

DuplicateCandidate file(String path, int bytes, {String? hash}) =>
    DuplicateCandidate(path, bytes, hash: hash);

void main() {
  test('same size groups together and the saving is the extra copies', () {
    final groups = findDuplicates([
      file('/sd/WhatsApp/IMG_1.jpg', 1000),
      file('/sd/Camera/IMG_1.jpg', 1000),
      file('/sd/Camera/IMG_2.jpg', 1000),
      file('/sd/Music/song.mp3', 5000),
    ]);
    expect(groups, hasLength(1));
    expect(groups.single.copies, 3);
    expect(groups.single.bytesEach, 1000);
    expect(groups.single.reclaimableBytes, 2000);
    expect(groups.single.confirmed, isFalse,
        reason: 'size alone is a suspicion, not a proof');
    // Paths come back sorted, whatever order they went in.
    expect(groups.single.paths, [
      '/sd/Camera/IMG_1.jpg',
      '/sd/Camera/IMG_2.jpg',
      '/sd/WhatsApp/IMG_1.jpg',
    ]);
    expect(totalReclaimableBytes(groups), 2000);
  });

  test('a matching hash confirms, a different hash separates', () {
    final groups = findDuplicates([
      file('/a/video.mp4', 9000, hash: 'abc'),
      file('/b/video.mp4', 9000, hash: 'abc'),
      file('/c/other.mp4', 9000, hash: 'xyz'),
    ]);
    expect(groups, hasLength(1));
    expect(groups.single.confirmed, isTrue);
    expect(groups.single.paths, ['/a/video.mp4', '/b/video.mp4']);
  });

  test('matching by name keeps same-sized strangers apart', () {
    final candidates = [
      file('/a/photo.jpg', 1000),
      file('/b/PHOTO.jpg', 1000),
      file('/c/diagram.png', 1000),
    ];
    final byName = findDuplicates(candidates, matchByName: true);
    expect(byName, hasLength(1));
    expect(byName.single.paths, ['/a/photo.jpg', '/b/PHOTO.jpg']);
    // Without the name rule all three weigh the same and group together.
    expect(findDuplicates(candidates).single.copies, 3);
  });

  test('zero-byte, hidden, trashed and repeated files are ignored', () {
    final groups = findDuplicates([
      file('/a/empty.txt', 0),
      file('/b/empty.txt', 0),
      file('/a/.hidden.jpg', 1000),
      file('/b/.hidden.jpg', 1000),
      file('/storage/emulated/0/.AllInOneTrash/photo.jpg', 1000),
      file('/storage/emulated/0/DCIM/photo.jpg', 1000),
      file('/storage/emulated/0/DCIM/photo.jpg', 1000), // same path twice
      file('', 1000),
    ]);
    expect(groups, isEmpty,
        reason: 'the one real photo has no visible twin');
    // Asking for hidden files brings the hidden pair back.
    final withHidden = findDuplicates([
      file('/a/.hidden.jpg', 1000),
      file('/b/.hidden.jpg', 1000),
    ], includeHidden: true);
    expect(withHidden.single.copies, 2);
  });

  test('a minimum size keeps small fry out of the report', () {
    final groups = findDuplicates([
      file('/a/note.txt', 10),
      file('/b/note.txt', 10),
      file('/a/movie.mkv', 100000),
      file('/b/movie.mkv', 100000),
    ], minBytes: 1000);
    expect(groups, hasLength(1));
    expect(groups.single.bytesEach, 100000);
  });

  test('the biggest saving comes first, every time', () {
    final groups = findDuplicates([
      file('/a/small.bin', 100),
      file('/b/small.bin', 100),
      file('/a/big.bin', 10000),
      file('/b/big.bin', 10000),
      file('/c/big.bin', 10000),
      file('/a/mid.bin', 5000),
      file('/b/mid.bin', 5000),
    ]);
    expect([for (final g in groups) g.reclaimableBytes], [20000, 5000, 100]);
    expect(totalReclaimableBytes(groups), 25100);
    expect(totalReclaimableBytes(const []), 0);
    expect(findDuplicates(const []), isEmpty);
  });
}
