import 'dart:convert';
import 'dart:io';

import 'package:all_in_one/album_grid.dart';
import 'package:all_in_one/media_view.dart';
import 'package:flutter_test/flutter_test.dart';

/// The icon size works on the albums grid, and every folder keeps its own: the
/// album grid never changes a folder's photos, and a folder never changes the
/// album grid. Each size survives a restart.

Directory tempDir() {
  final d = Directory.systemTemp.createTempSync('icon-size-test');
  addTearDown(() {
    if (d.existsSync()) d.deleteSync(recursive: true);
  });
  return d;
}

void main() {
  tearDown(() => MediaView.debugDir = null);

  test('a bigger icon size means fewer, bigger album tiles', () {
    // 336 is the width the grid gets on a 360dp phone.
    expect(albumColumns(336, 0.35), 3, reason: 'his three columns today');
    expect(albumColumns(336, 1.0), 2, reason: 'the biggest tiles');
    expect(albumColumns(336, 0.0), 5, reason: 'the smallest tiles');
    expect(albumColumns(336, 1.0), lessThan(albumColumns(336, 0.35)));
    expect(albumColumns(336, 0.0), greaterThan(albumColumns(336, 0.35)));
  });

  test('the album grid aims at the same tile the folder grid uses', () {
    for (final size in [0.0, 0.35, 0.5, 1.0]) {
      // photos_page: final tile = 60 + v.size * 190;
      expect(albumTileTarget(size), closeTo(60 + size * 190, 0.001));
    }
  });

  test('the albums grid and a folder each keep their own size', () async {
    final dir = tempDir();
    MediaView.debugDir = dir;
    final v = MediaView('photos_view.json', 'photos', layout: MediaLayout.grid);
    await v.ready;
    expect(v.size, closeTo(0.35, 0.001), reason: 'the default');

    // Resizing the album grid leaves every folder alone.
    v.update((v) => v.size = 0.9);
    await v.saved;
    v.folder = '/storage/emulated/0/DCIM/Camera';
    expect(v.size, closeTo(0.35, 0.001), reason: 'a folder has its own size');

    // Resizing inside a folder leaves the album grid alone.
    v.update((v) => v.size = 0.1);
    await v.saved;
    v.folder = '';
    expect(v.size, closeTo(0.9, 0.001), reason: 'the album grid did not move');

    // And a second folder has its own size too.
    v.folder = '/storage/emulated/0/Pictures';
    expect(v.size, closeTo(0.35, 0.001));
  });

  test('each size is still there after a restart', () async {
    final dir = tempDir();
    MediaView.debugDir = dir;
    final first = MediaView('photos_view.json', 'photos', layout: MediaLayout.grid);
    await first.ready;
    first.update((v) => v.size = 0.7);
    await first.saved;
    first.folder = '/storage/emulated/0/DCIM/Camera';
    first.update((v) => v.size = 0.2);
    await first.saved;

    final saved = jsonDecode(File('${dir.path}/photos_view.json').readAsStringSync()) as Map;
    final folders = saved['folders'] as Map;
    expect((folders['']['size'] as num).toDouble(), closeTo(0.7, 0.001));
    expect((folders['/storage/emulated/0/DCIM/Camera']['size'] as num).toDouble(),
        closeTo(0.2, 0.001));

    final second = MediaView('photos_view.json', 'photos', layout: MediaLayout.grid);
    await second.ready;
    expect(second.size, closeTo(0.7, 0.001), reason: 'the album grid keeps its size');
    second.folder = '/storage/emulated/0/DCIM/Camera';
    expect(second.size, closeTo(0.2, 0.001), reason: 'the folder keeps its own');
  });

  test('a file saved with a per-folder size is read back as it was', () async {
    final dir = tempDir();
    MediaView.debugDir = dir;
    File('${dir.path}/photos_view.json').writeAsStringSync(jsonEncode({
      'order': 'name',
      'folders': {
        '': {'layout': 'grid', 'size': 0.62, 'shape': 'rounded'},
        '/storage/emulated/0/DCIM/Camera': {'layout': 'grid', 'size': 0.15, 'shape': 'rounded'},
      },
    }));
    final v = MediaView('photos_view.json', 'photos', layout: MediaLayout.grid);
    await v.ready;
    expect(v.size, closeTo(0.62, 0.001));
    v.folder = '/storage/emulated/0/DCIM/Camera';
    expect(v.size, closeTo(0.15, 0.001));
  });

  test('the size is clamped to the slider', () async {
    final dir = tempDir();
    MediaView.debugDir = dir;
    final v = MediaView('photos_view.json', 'photos', layout: MediaLayout.grid);
    await v.ready;
    v.update((v) => v.size = 4);
    expect(v.size, 1.0);
    v.update((v) => v.size = -2);
    expect(v.size, 0.0);
    await v.saved;
  });

  test('layout and shape stay per folder', () async {
    final dir = tempDir();
    MediaView.debugDir = dir;
    final v = MediaView('photos_view.json', 'photos', layout: MediaLayout.grid);
    await v.ready;
    v.folder = '/a';
    v.update((v) => v.layout = MediaLayout.list);
    await v.saved;
    v.folder = '/b';
    expect(v.layout, MediaLayout.grid, reason: 'the other folder keeps its own look');
  });
}
