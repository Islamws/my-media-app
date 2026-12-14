import 'package:all_in_one/video_folder_actions.dart';
import 'package:all_in_one/video_tools_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The editor is one of the video tools now, not a row of its own in the card's
/// menu: the bar keeps Play, Share, Rename, Delete, More.

void main() {
  testWidgets('the actions sheet hands the editor over to Video tools',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showVideoActions(context, const ['/x/clip.mp4'],
                bytes: 1024),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Video tools'), findsOneWidget);
    expect(find.text('Edit in video editor'), findsNothing,
        reason: 'it belongs inside the tools, not beside them');
    expect(find.text('Play'), findsNothing,
        reason: 'the card\'s own bar is the way into the player');
    expect(find.text('Play as a feed'), findsNothing,
        reason: 'he does not need a second way into the feed');
  });

  testWidgets('Video tools carries the editor as one of its tiles',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showVideoTools(context, '/x/clip.mp4'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Edit in video editor'), findsOneWidget);
    for (final label in ['Cut video', 'Compress', 'Crop', 'Extract MP3', 'Rotate']) {
      expect(find.text(label), findsOneWidget, reason: '$label is still there');
    }
  });
}
