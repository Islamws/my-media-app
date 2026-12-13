import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:all_in_one/favourites.dart';
import 'package:all_in_one/favourites_page.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('stars and collections behave', () async {
  final dir = Directory.systemTemp.createTempSync('fav_test');
  final song = File('${dir.path}/a song.mp3')..writeAsStringSync('x');
  final photo = File('${dir.path}/b.jpg')..writeAsStringSync('x');
  final clip = File('${dir.path}/c.mp4')..writeAsStringSync('x');
  final doc = File('${dir.path}/d.pdf')..writeAsStringSync('x');

  check(FavKindInfo.ofPath(song.path) == FavKind.song, 'mp3 is a song');
  check(FavKindInfo.ofPath(photo.path) == FavKind.photo, 'jpg is a photo');
  check(FavKindInfo.ofPath(clip.path) == FavKind.video, 'mp4 is a video');
  check(FavKindInfo.ofPath(doc.path) == FavKind.file, 'pdf is a file');

  final store = FavouriteStore();
  await store.load();
  check(store.all.isEmpty, 'nothing starred at the start');

  check(await store.toggle(song.path), 'starring a song returns true');
  check(store.has(song.path), 'the song is starred');
  check(store.ofKind(FavKind.song).length == 1, 'one song favourite');
  check(!await store.toggle(song.path), 'unstarring returns false');
  check(store.all.isEmpty, 'the star is gone');

  await store.toggle(photo.path);
  await store.toggle(clip.path);
  check(store.all.length == 2, 'two favourites');
  check(store.ofKind(FavKind.photo).length == 1, 'one photo favourite');

  check(await store.createCollection('Trips'), 'a new collection is made');
  check(!await store.createCollection('trips'), 'the same name twice is refused');
  await store.addToCollection('Trips', doc.path);
  check(store.has(doc.path), 'adding to a collection stars the file');
  check(store.inCollection('Trips').length == 1, 'the collection holds it');
  check(store.collections.contains('Trips'), 'the collection is listed');

  await store.removeFromCollection('Trips', doc.path);
  check(store.inCollection('Trips').isEmpty, 'taken out of the collection');
  check(store.has(doc.path), 'still starred after leaving a collection');

  dir.deleteSync(recursive: true);
  });

  testWidgets('the favourites screen opens with nothing starred', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('fav_page').path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async => 0,
    );
    await tester.pumpWidget(const MaterialApp(home: FavouritesPage()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('Favourites'), findsWidgets);
    expect(find.text('Nothing starred yet'), findsOneWidget);
  });
}
