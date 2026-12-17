import 'dart:io';

import 'package:all_in_one/playback_failure.dart';
import 'package:all_in_one/video_feed_page.dart';
import 'package:all_in_one/video_watch_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A file that will not play gets plain words and a way out, in the player and
/// in the feed, and a slow but healthy file is never called broken.

class _SilentPlayer implements FeedPlayer {
  final List<String> opened = [];
  bool throwOnOpen = false;
  Duration reported = Duration.zero;

  @override
  Future<void> ready() async {}

  @override
  Widget view() => const ColoredBox(color: Colors.black);

  @override
  Future<void> open(String path, {Duration start = Duration.zero}) async {
    opened.add(path);
    if (throwOnOpen) throw StateError('no decoder for this file');
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Stream<void> get completed => const Stream<void>.empty();

  @override
  bool get isPlaying => false;

  @override
  Duration get position => Duration.zero;

  @override
  Duration get duration => reported;

  @override
  void dispose() {}
}

const _paths = ['/v/a.mp4', '/v/b.mp4'];

void main() {
  final player = File('lib/video_player_page.dart').readAsStringSync();
  final feed = File('lib/video_feed_page.dart').readAsStringSync();

  testWidgets('the failure panel says it in plain words and offers a way out',
      (tester) async {
    var retried = 0, nexted = 0, closed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PlaybackFailure(
          title: 'holiday clip.mp4',
          canNext: true,
          onRetry: () => retried++,
          onNext: () => nexted++,
          onClose: () => closed++,
        ),
      ),
    ));
    expect(find.text("This video won't play"), findsOneWidget);
    expect(find.text('holiday clip.mp4'), findsOneWidget);
    expect(find.textContaining('may be damaged'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Next video'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    // No technical strings on screen.
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.textContaining('PlatformException'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.tap(find.text('Next video'));
    await tester.tap(find.text('Close'));
    expect([retried, nexted, closed], [1, 1, 1]);
  });

  testWidgets('the last file offers no next', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PlaybackFailure(title: 'last.mp4', canNext: false),
      ),
    ));
    expect(find.text('Next video'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the feed shows its own line on the page that would not open',
      (tester) async {
    var skipped = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FeedPlaybackFailure(title: 'broken.mkv', onSkip: () => skipped++),
      ),
    ));
    expect(find.text("This video won't play"), findsOneWidget);
    expect(find.text('broken.mkv'), findsOneWidget);
    await tester.tap(find.text('Next video'));
    expect(skipped, 1);
  });

  testWidgets('a feed page that throws while opening is marked, not swapped out',
      (tester) async {
    final fake = _SilentPlayer()..throwOnOpen = true;
    var openedPlayer = 0;
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: _paths,
        index: 0,
        playerFactory: () => fake,
        onOpenPlayer: (_) => openedPlayer++,
      ),
    ));
    await tester.pumpAndSettle();
    expect(fake.opened, ['/v/a.mp4']);
    expect(find.text("This video won't play"), findsOneWidget);
    expect(openedPlayer, 0, reason: 'the feed never changes screen under him');
    expect(find.byType(VideoFeedPage), findsOneWidget);

    // He can move past it, and the next one opens.
    await tester.tap(find.text('Next video'));
    await tester.pumpAndSettle();
    expect(fake.opened.last, '/v/b.mp4');
  });

  testWidgets('a silent file is marked after the wait, without changing screen',
      (tester) async {
    final fake = _SilentPlayer();
    var openedPlayer = 0;
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: _paths,
        index: 0,
        playerFactory: () => fake,
        onOpenPlayer: (_) => openedPlayer++,
      ),
    ));
    await tester.pump();
    // Loading, but not called broken yet.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text("This video won't play"), findsNothing);

    await tester.pump(const Duration(seconds: 13));
    await tester.pump();
    expect(find.text("This video won't play"), findsOneWidget);
    expect(openedPlayer, 0);
  });

  testWidgets('a slow but healthy file is never called broken', (tester) async {
    final fake = _SilentPlayer()..reported = const Duration(seconds: 90);
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: _paths,
        index: 0,
        playerFactory: () => fake,
        onOpenPlayer: (_) {},
      ),
    ));
    await tester.pump(const Duration(seconds: 13));
    await tester.pump();
    expect(find.text("This video won't play"), findsNothing,
        reason: 'it reported a length, so it is playing');
  });

  group('the player', () {
    test('a failed open or a player error brings the panel up', () {
      expect(player, contains('} catch (e) {\n      if (!mounted || gen != _openGen) return;\n      _fail('),
          reason: 'opening a file can throw');
      expect(player, contains("if (mounted) _fail('\$e');"),
          reason: 'the player error stream');
      expect(player, contains('if (_failed)'));
      expect(player, contains('PlaybackFailure('));
      expect(player, isNot(contains('_error!,')),
          reason: 'the raw text is not drawn on screen any more');
    });

    test('the technical text goes to the log, not to him', () {
      expect(player, contains('_error = detail;'));
      expect(player, contains("_log('  failed: \$detail');"));
    });

    test('a silent file is judged on silence, not on speed', () {
      expect(player, contains('_deadTimer = Timer(const Duration(seconds: 20)'));
      expect(player, contains('if (st.duration > Duration.zero || st.position > Duration.zero) return;'));
    });

    test('ready clears the panel', () {
      expect(player, contains('_deadTimer?.cancel();\n    _log(\'  ready at'));
    });
  });

  group('the feed', () {
    test('nothing is handed to the full player from a timer any more', () {
      expect(feed, isNot(contains('_fellBack')));
      expect(feed, contains('_failPage(gen, i,'));
      expect(feed, contains('FeedPlaybackFailure('));
    });

    test('its wait is on silence too', () {
      expect(feed, contains('_watchdog = Timer(const Duration(seconds: 12)'));
      expect(feed, contains('if (_player.duration > Duration.zero ||'));
      expect(feed, contains('_player.position > Duration.zero ||'));
      expect(feed, contains('_player.isPlaying) {'));
    });

    test('a failed page can be skipped', () {
      expect(feed, contains('void _skip() {'));
      expect(feed, contains('onSkip: _skip'));
    });
  });
}
