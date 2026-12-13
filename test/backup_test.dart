import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/backup.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('backup_test_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('playlists from a backup are merged, not duplicated', () async {
    final file = File('${dir.path}/playlists.json');
    file.writeAsStringSync(jsonEncode([
      {'name': 'Gym', 'paths': ['/a.mp3']}
    ]));
    final added = await mergePlaylistsInto(file, [
      {'name': 'Gym', 'paths': ['/a.mp3', '/b.mp3']},
      {'name': 'Night', 'paths': ['/c.mp3']},
    ]);
    expect(added, 1);
    final out = jsonDecode(file.readAsStringSync()) as List;
    expect(out.length, 2);
    expect((out[0]['paths'] as List), ['/a.mp3', '/b.mp3']);
    expect(out[1]['name'], 'Night');
  });

  test('playlists merge into a missing file', () async {
    final file = File('${dir.path}/playlists.json');
    final added = await mergePlaylistsInto(file, [
      {'name': 'Mix', 'paths': ['/x.mp3']},
    ]);
    expect(added, 1);
    expect((jsonDecode(file.readAsStringSync()) as List).length, 1);
  });

  test('favourites merge keeps what is on the phone', () async {
    final file = File('${dir.path}/favourites.json');
    file.writeAsStringSync(jsonEncode({
      'items': {
        '/keep.mp3': {'kind': 'song', 'added': '2026-01-01'}
      },
      'collections': {'Road trip': ['/keep.mp3']}
    }));
    final added = await mergeFavouritesInto(file, {
      'items': {
        '/new.mp3': {'kind': 'video', 'added': '2026-02-02'},
        '/keep.mp3': {'kind': 'song', 'added': '2025-01-01'},
      },
      'collections': {'Road trip': ['/new.mp3']}
    });
    expect(added, 1);
    final out = jsonDecode(file.readAsStringSync()) as Map;
    expect((out['items'] as Map).length, 2);
    expect(((out['items'] as Map)['/keep.mp3'] as Map)['added'], '2026-01-01');
    expect((out['collections'] as Map)['Road trip'], ['/keep.mp3', '/new.mp3']);
  });
}
