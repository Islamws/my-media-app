import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A folder in the Music tab opens at its first song. Without a key of its
/// own, the list of the folder just opened reused the scroll position of the
/// one before, so a long folder opened in its middle or at its end.
void main() {
  final src = File('lib/music_page.dart').readAsStringSync();

  test('every folder, album, artist and playlist list keeps its own place', () {
    expect(RegExp(r"PageStorageKey\('music-folder:\$\{node\.path\}'\)").allMatches(src).length, 2,
        reason: 'the folder list and the folder grid');
    expect(src, contains("PageStorageKey('music-detail:"));
    expect(src, contains("PageStorageKey('music-playlist:"));
  });

  testWidgets('a list keyed by its folder opens the next folder at the top',
      (tester) async {
    // The same pattern as the Music tab, in small: one list widget whose
    // folder changes underneath it.
    var folder = 'a';
    late StateSetter set;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, s) {
        set = s;
        return ListView.builder(
          key: PageStorageKey('music-folder:$folder'),
          itemCount: 200,
          itemExtent: 50,
          itemBuilder: (_, i) => Text('$folder $i'),
        );
      }),
    ));
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('a 0'), findsNothing);
    set(() => folder = 'b');
    await tester.pumpAndSettle();
    expect(find.text('b 0'), findsOneWidget, reason: 'the new folder starts at its top');
    set(() => folder = 'a');
    await tester.pumpAndSettle();
    expect(find.text('a 0'), findsNothing, reason: 'going back finds the old place');
  });
}
