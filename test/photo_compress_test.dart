import 'dart:io';

import 'package:all_in_one/photo_compress.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Compressing a batch of photos: the copies land next to the originals, the
/// originals are never touched, and a copy that is not smaller is thrown away.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('allinone/photo');
  late Directory dir;

  void encoder(int bytesOut) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'compressPhoto') {
        final out = (call.arguments as Map)['out'] as String;
        File(out).writeAsBytesSync(List.filled(bytesOut, 7));
        return 'ok';
      }
      if (call.method == 'mediaScan') return true;
      return null;
    });
  }

  String photo(String name, {int bytes = 1000}) {
    final f = File('${dir.path}/$name');
    f.writeAsBytesSync(List.filled(bytes, 1));
    return f.path;
  }

  setUp(() => dir = Directory.systemTemp.createTempSync('compress-test'));
  tearDown(() {
    dir.deleteSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('a smaller copy lands next to the original, which stays as it was', () async {
    encoder(200);
    final path = photo('IMG_1.jpg', bytes: 4000);
    final out = await compressPhotos([path], quality: CompressQuality.balanced);
    expect(out.count, 1);
    expect(out.made.single.to.path, endsWith('IMG_1-compressed.jpg'));
    expect(out.made.single.to.lengthSync(), 200);
    expect(File(path).lengthSync(), 4000, reason: 'the original is untouched');
    expect(out.saved, 3800);
  });

  test('a copy that is not smaller is thrown away, not kept', () async {
    encoder(9000);
    final path = photo('IMG_2.jpg', bytes: 4000);
    final out = await compressPhotos([path]);
    expect(out.count, 0);
    expect(out.skipped, [path]);
    expect(File('${dir.path}/IMG_2-compressed.jpg').existsSync(), isFalse);
    expect(File(path).lengthSync(), 4000);
  });

  test('an existing copy is never overwritten', () async {
    encoder(200);
    File('${dir.path}/IMG_3-compressed.jpg').writeAsBytesSync([1, 2, 3]);
    final path = photo('IMG_3.jpg', bytes: 4000);
    final out = await compressPhotos([path]);
    expect(out.made.single.to.path, isNot('${dir.path}/IMG_3-compressed.jpg'));
    expect(File('${dir.path}/IMG_3-compressed.jpg').lengthSync(), 3,
        reason: 'the file that was already there is untouched');
  });

  test('stopping keeps what is done and stops the rest', () async {
    encoder(200);
    final paths = [photo('a.jpg'), photo('b.jpg'), photo('c.jpg'), photo('d.jpg')];
    var seen = 0;
    final out = await compressPhotos(
      paths,
      cancelled: () => seen >= 2,
      onProgress: (done, total) => seen = done,
    );
    expect(out.count, 2);
    expect(File('${dir.path}/c-compressed.jpg').existsSync(), isFalse);
  });

  test('a file that is not a photo is left alone', () async {
    encoder(200);
    final path = photo('notes.txt');
    final out = await compressPhotos([path]);
    expect(out.count, 0);
    expect(out.skipped, isEmpty);
    expect(File('${dir.path}/notes-compressed.jpg').existsSync(), isFalse);
  });

  test('the copy is named after the photo it came from', () {
    expect(compressedName('/x/IMG 1.jpg'), 'IMG 1-compressed.jpg');
    expect(compressedName('/x/no-extension'), 'no-extension-compressed.jpg');
  });
}
