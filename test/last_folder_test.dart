import 'dart:io';

import 'package:all_in_one/folder_highlight.dart';
import 'package:all_in_one/video_watch_index.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exactly one folder is marked on the folders screen: the one he played a
/// file from last. Playing from another folder moves the mark, and the old
/// folder goes back to normal on the same screen.

VideoVersion v(String path) => (path: path, modified: 1, size: 10);

void main() {
  final page = File('lib/video_page.dart').readAsStringSync();

  test('the mark starts empty and is set by playing a file', () {
    final index = VideoWatchIndex();
    expect(index.lastFolder, isNull);

    expect(index.playedFrom('/storage/DCIM/Camera/a.mp4'), isTrue);
    expect(index.lastFolder, '/storage/DCIM/Camera');
  });

  test('playing from another folder replaces the mark, it does not add one', () {
    final index = VideoWatchIndex();
    index.playedFrom('/storage/DCIM/Camera/a.mp4');
    index.playedFrom('/storage/Movies/b.mp4');
    expect(index.lastFolder, '/storage/Movies');
    expect(index.lastFolder, isNot('/storage/DCIM/Camera'),
        reason: 'the old folder is not marked any more');
  });

  test('the same folder twice is not a change', () {
    final index = VideoWatchIndex();
    index.playedFrom('/storage/DCIM/Camera/a.mp4');
    expect(index.playedFrom('/storage/DCIM/Camera/b.mp4'), isFalse,
        reason: 'nothing to redraw');
  });

  test('the mark goes away when the folder goes away', () {
    final index = VideoWatchIndex();
    index.discover([v('/storage/DCIM/Camera/a.mp4')], full: true);
    index.playedFrom('/storage/DCIM/Camera/a.mp4');
    expect(index.lastFolder, '/storage/DCIM/Camera');

    index.forget(['/storage/DCIM/Camera/a.mp4']);
    expect(index.lastFolder, isNull, reason: 'nothing is left in that folder');
  });

  test('another folder disappearing does not touch the mark', () {
    final index = VideoWatchIndex();
    index.discover([v('/a/one.mp4'), v('/b/two.mp4')], full: true);
    index.playedFrom('/a/one.mp4');
    index.forget(['/b/two.mp4']);
    expect(index.lastFolder, '/a');
  });

  test('a renamed folder keeps the mark', () {
    final index = VideoWatchIndex();
    index.playedFrom('/storage/Old/a.mp4');
    index.relocate(v('/storage/Old/a.mp4'), v('/storage/New/a.mp4'));
    expect(index.lastFolder, '/storage/New');
  });

  test('a full scan that no longer has the folder clears the mark', () {
    final index = VideoWatchIndex();
    index.discover([v('/gone/a.mp4'), v('/kept/b.mp4')], full: true);
    index.playedFrom('/gone/a.mp4');
    index.discover([v('/kept/b.mp4')], full: true);
    expect(index.lastFolder, isNull);
  });

  test('the mark survives a restart', () {
    final index = VideoWatchIndex();
    index.playedFrom('/storage/DCIM/Camera/a.mp4');
    final saved = index.toJson();
    expect(saved['lastFolder'], '/storage/DCIM/Camera');

    final back = VideoWatchIndex()..read(Map<String, dynamic>.from(saved));
    expect(back.lastFolder, '/storage/DCIM/Camera');
  });

  test('only the marked folder gets the accent colour', () {
    const accent = Color(0xFF7C4DFF);
    expect(folderHighlightColor(folder: '/a', lastPlayed: '/a', accent: accent), accent);
    expect(folderHighlightColor(folder: '/b', lastPlayed: '/a', accent: accent), isNull);
    expect(folderHighlightColor(folder: '/a', lastPlayed: null, accent: accent), isNull,
        reason: 'nothing played yet, nothing marked');
  });

  testWidgets('one coloured name, and it moves when he plays from another folder',
      (tester) async {
    const accent = Color(0xFF7C4DFF);
    const folders = ['/storage/DCIM/Camera', '/storage/Movies', '/storage/TikTok'];
    String? last;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (context, set) {
          return Column(children: [
            for (final f in folders)
              Text(f.split('/').last,
                  style: TextStyle(
                      color: folderHighlightColor(
                          folder: f, lastPlayed: last, accent: accent))),
            TextButton(
                onPressed: () => set(() => last = '/storage/Movies'),
                child: const Text('play from Movies')),
            TextButton(
                onPressed: () => set(() => last = '/storage/TikTok'),
                child: const Text('play from TikTok')),
          ]);
        }),
      ),
    ));

    List<Color?> colours() => [
          for (final f in folders)
            tester.widget<Text>(find.text(f.split('/').last)).style?.color,
        ];
    expect(colours(), everyElement(isNull));

    await tester.tap(find.text('play from Movies'));
    await tester.pump();
    expect(colours().where((c) => c == accent).length, 1);
    expect(tester.widget<Text>(find.text('Movies')).style?.color, accent);

    await tester.tap(find.text('play from TikTok'));
    await tester.pump();
    expect(colours().where((c) => c == accent).length, 1,
        reason: 'still exactly one coloured folder');
    expect(tester.widget<Text>(find.text('TikTok')).style?.color, accent);
    expect(tester.widget<Text>(find.text('Movies')).style?.color, isNull,
        reason: 'the old folder went back to normal on the same screen');
  });

  test('the folders screen marks the last-played folder and nothing else', () {
    expect(page, contains('lastPlayed: videoWatch.lastFolder'));
    expect(page, contains('folderHighlightColor('));
    expect(page, isNot(contains('watchedPercent(f.version) != null) ? accent')),
        reason: 'a set of partly-watched folders is what he saw as several colours');
  });

  test('a play records the folder it came from', () {
    expect(page, contains('videoWatch.playedFrom(path);'));
    expect(page, contains('videoWatch.playedFrom(sorted[index].path);'));
  });

  test('a folder is drawn as a folder, not as a brand icon guessed from its name', () {
    expect(page, isNot(contains('videoFolderIconRole')));
    expect(page, isNot(contains('videoFolderIcon(')));
  });
}
