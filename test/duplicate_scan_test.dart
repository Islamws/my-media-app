import 'dart:io';
import 'dart:typed_data';

import 'package:all_in_one/duplicate_scan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('dups'));
  tearDown(() => root.deleteSync(recursive: true));

  void write(String rel, List<int> bytes) {
    final f = File('${root.path}/$rel')..createSync(recursive: true);
    f.writeAsBytesSync(bytes);
  }

  List<int> data(int size, int seed) =>
      Uint8List.fromList(List.generate(size, (i) => (i * 31 + seed) & 0xFF));

  test('exact copies are found, a same-size different file is not', () {
    write('Music/song.mp3', data(300000, 1));
    write('Download/song (1).mp3', data(300000, 1));
    write('Movies/other.mp3', data(300000, 2));
    final groups = scanDuplicates(root.path, minBytes: 1000);
    expect(groups.length, 1);
    expect(groups.single.copies, 2);
    expect(groups.single.confirmed, isTrue);
    expect(groups.single.reclaimableBytes, 300000);
  });

  test('a difference in the middle is still a different file', () {
    final a = data(400000, 3);
    final b = List<int>.from(a)..[200000] ^= 0xFF;
    write('a.bin', a);
    write('b.bin', b);
    expect(scanDuplicates(root.path, minBytes: 1000), isEmpty);
  });

  test('small, hidden and Android files are left out', () {
    write('tiny1.txt', data(500, 4));
    write('tiny2.txt', data(500, 4));
    write('.hidden/x.mp4', data(5000, 5));
    write('y.mp4', data(5000, 5));
    write('Android/data/app/z.mp4', data(5000, 5));
    expect(scanDuplicates(root.path, minBytes: 1000), isEmpty);
  });

  test('the shortest path is kept', () {
    expect(keeperOf(['/s/Download/a (1).jpg', '/s/a.jpg', '/s/DCIM/a.jpg']), '/s/a.jpg');
  });
}
