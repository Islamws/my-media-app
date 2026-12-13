import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'package:all_in_one/library.dart';
import 'package:all_in_one/now_playing_art.dart';

void main() {
  test('a web logo is never treated as a file', () {
    final stream = MediaItem(
      id: 'https://station.example/stream',
      title: 'A station',
      artUri: Uri.parse('https://station.example/logo.png'),
    );
    if (artworkFileOf(stream) != null) {
      throw StateError('a web address must not be read as a file path');
    }
    if (artworkUrlOf(stream) != 'https://station.example/logo.png') {
      throw StateError('the web logo should come back as a web address');
    }
    if (!isStreamItem(stream)) throw StateError('a url id is a stream');

    final song = MediaItem(
      id: '/storage/emulated/0/Music/a.mp3',
      title: 'A song',
      artUri: Uri.file('/tmp/cover.jpg'),
    );
    if (artworkFileOf(song) != '/tmp/cover.jpg') {
      throw StateError('a file cover keeps its path: ${artworkFileOf(song)}');
    }
    if (artworkUrlOf(song) != null) throw StateError('a file cover is not a web address');
    if (isStreamItem(song)) throw StateError('a path id is not a stream');
    if (artworkFileOf(null) != null || artworkUrlOf(null) != null) {
      throw StateError('nothing playing has no artwork');
    }
    print('now playing artwork: all checks passed');
  });

  testWidgets('a stream panel renders its station mark, not a blank box',
      (tester) async {
    tester.view.physicalSize = const Size(400, 400);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(
          useMaterial3: true, brightness: Brightness.dark, colorSchemeSeed: Colors.deepPurple),
      home: Scaffold(
        body: Column(children: [
          ArtworkPanel(
            media: MediaItem(
              id: 'https://station.example/stream',
              title: 'A station',
              artist: 'Egypt',
              artUri: Uri.parse('https://station.example/logo.png'),
            ),
          ),
        ]),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.radio), findsOneWidget);
    expect(find.text('Live radio'), findsOneWidget);
  });
}
