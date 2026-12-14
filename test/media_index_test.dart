import 'dart:io';

import 'package:all_in_one/media_index.dart';
import 'package:all_in_one/photos_page.dart';
import 'package:all_in_one/video_page.dart';
import 'package:flutter_test/flutter_test.dart';

/// The saved index is what lets a tab open on what it already knows instead of
/// walking the whole of storage before showing anything. It must survive a
/// restart, and a damaged file must never be worse than no index at all.

Directory tempDir() {
  final d = Directory.systemTemp.createTempSync('media-index-test');
  addTearDown(() {
    if (d.existsSync()) d.deleteSync(recursive: true);
  });
  MediaIndex.overrideDir = d;
  return d;
}

void main() {
  tearDown(() => MediaIndex.overrideDir = null);

  test('what was saved comes back, unchanged', () async {
    tempDir();
    final entries = {
      '/storage/emulated/0/DCIM/Camera/صورة-بغداد.jpg': const IndexEntry(300, 1765000000000),
      '/storage/emulated/0/Movies/clip.mp4': const IndexEntry(900, 1765000000001),
    };
    await MediaIndex.flush('photos', entries);
    final back = await MediaIndex.load('photos');
    expect(back.keys.toSet(), entries.keys.toSet());
    for (final e in entries.entries) {
      expect(back[e.key]!.size, e.value.size);
      expect(back[e.key]!.modified, e.value.modified);
    }
  });

  test('a damaged index is no index, not a crash', () async {
    final dir = tempDir();
    File('${dir.path}/photos.index.json').writeAsStringSync('{"v":1,"files":[[/broken');
    expect(await MediaIndex.load('photos'), isEmpty);
  });

  test('an index from another version is ignored', () async {
    final dir = tempDir();
    File('${dir.path}/photos.index.json')
        .writeAsStringSync('{"v":99,"files":[["/a.jpg",1,2]]}');
    expect(await MediaIndex.load('photos'), isEmpty);
  });

  test('rows that do not make sense are skipped, the rest kept', () async {
    final dir = tempDir();
    File('${dir.path}/photos.index.json').writeAsStringSync(
        '{"v":1,"files":[["/good.jpg",10,20],["/short.jpg"],"junk",["/bad.jpg","x",2]]}');
    final back = await MediaIndex.load('photos');
    expect(back.keys, ['/good.jpg']);
    expect(back['/good.jpg']!.size, 10);
  });

  test('the photo library builds its albums from the index alone', () {
    final lib = PhotoLibrary();
    lib.applyIndex({
      '/dcim/camera/one.jpg': const IndexEntry(10, 2000),
      '/dcim/camera/two.jpg': const IndexEntry(20, 1000),
      '/dcim/wa/three.jpg': const IndexEntry(30, 3000),
    });
    expect(lib.hasScanned, isTrue);
    expect(lib.fromIndex, isTrue);
    expect(lib.folders.length, 2, reason: 'two albums');
    final camera = lib.folders.firstWhere((f) => f.path == '/dcim/camera');
    expect(camera.photos.map((p) => p.path).toList(),
        ['/dcim/camera/one.jpg', '/dcim/camera/two.jpg'],
        reason: 'newest first inside an album');
    expect(lib.folders.first.path, '/dcim/wa', reason: 'albums by newest photo');
  });

  test('the photo index it writes is the one it can read', () async {
    tempDir();
    final lib = PhotoLibrary();
    lib.applyIndex({
      '/dcim/camera/one.jpg': const IndexEntry(10, 2000),
      '/dcim/wa/three.jpg': const IndexEntry(30, 3000),
    });
    await MediaIndex.flush('photos', lib.indexEntries());
    final back = await MediaIndex.load('photos');
    expect(back.length, 2);
    expect(back['/dcim/wa/three.jpg']!.modified, 3000);
  });

  test('the video library builds its list from the index alone', () async {
    tempDir();
    final lib = VideoLibrary();
    lib.applyIndex({
      '/movies/a.mp4': const IndexEntry(100, 5000),
      '/movies/b.mkv': const IndexEntry(200, 4000),
    });
    expect(lib.files.length, 2);
    expect(lib.hasScanned, isTrue);
    expect(lib.fromIndex, isTrue);
    await MediaIndex.flush('videos', lib.indexEntries());
    expect((await MediaIndex.load('videos')).length, 2);
  });
}
