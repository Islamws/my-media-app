import 'package:all_in_one/video_feed_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the real video player so the feed's own behaviour can be
/// checked: which video it opens, and what a swipe and a tap do.
class _FakePlayer implements FeedPlayer {
  final List<String> opened = [];
  final List<String> order = [];
  int plays = 0;

  @override
  Future<void> ready() async => order.add('ready');

  @override
  Widget view() => const ColoredBox(color: Colors.black);

  @override
  Future<void> open(String path, {Duration start = Duration.zero}) async {
    order.add('open');
    opened.add(path);
  }

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Stream<void> get completed => const Stream<void>.empty();

  @override
  bool get isPlaying => true;

  @override
  Duration get position => Duration.zero;

  @override
  Duration get duration => Duration.zero;

  @override
  void dispose() {}
}

/// Stands in for a player that drops the first one or two play asks while the
/// file is still loading, which is what leaves the first frame drawn and
/// nothing moving.
class _LazyPlayer extends _FakePlayer {
  bool _playing = false;
  int _asked = 0;
  bool _opened = false;

  @override
  Future<void> open(String path, {Duration start = Duration.zero}) async {
    await super.open(path, start: start);
    _opened = true;
  }

  @override
  Future<void> play() async {
    await super.play();
    _asked++;
    // The first two asks land before the file is ready and are dropped.
    if (_asked >= 3) _playing = true;
  }

  @override
  bool get isPlaying => _playing;

  @override
  Duration get duration => _opened ? const Duration(seconds: 30) : Duration.zero;
}

const _paths = ['/v/a.mp4', '/v/b.mp4', '/v/c.mp4'];

void main() {
  testWidgets('a video opens full screen and a swipe moves through the folder',
      (tester) async {
    final fake = _FakePlayer();
    final tapped = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: _paths,
        index: 0,
        playerFactory: () => fake,
        onOpenPlayer: tapped.add,
      ),
    ));
    await tester.pumpAndSettle();

    // The video under the finger starts by itself.
    expect(fake.opened, ['/v/a.mp4']);
    expect(fake.plays, greaterThan(0));

    // Swiping up plays the next one, without leaving the feed.
    await tester.fling(find.byType(PageView), const Offset(0, -500), 1500);
    await tester.pumpAndSettle();
    expect(fake.opened.last, '/v/b.mp4');
    expect(find.byType(VideoFeedPage), findsOneWidget);

    // Swiping down goes back to the previous one.
    await tester.fling(find.byType(PageView), const Offset(0, 500), 1500);
    await tester.pumpAndSettle();
    expect(fake.opened.last, '/v/a.mp4');

    // Tapping the playing video opens the player for it.
    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(tapped, [0]);
  });

  testWidgets('no file is opened before the video surface is ready',
      (tester) async {
    final fake = _FakePlayer();
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: _paths,
        index: 0,
        playerFactory: () => fake,
        onOpenPlayer: (_) {},
      ),
    ));
    await tester.pumpAndSettle();
    // Opening a file first is what left the feed and the peek black while the
    // full player, which waits a frame, played fine.
    expect(fake.order, ['ready', 'open']);
  });

  testWidgets('playback starts even when the first play asks are dropped',
      (tester) async {
    final lazy = _LazyPlayer();
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: _paths,
        index: 0,
        playerFactory: () => lazy,
        onOpenPlayer: (_) {},
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // Drawn but standing still, the way it looked on his phone.
    expect(lazy.isPlaying, isFalse);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(lazy.isPlaying, isTrue);
  });

  testWidgets('the feed starts on the video that was tapped', (tester) async {
    final fake = _FakePlayer();
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: _paths,
        index: 2,
        playerFactory: () => fake,
        onOpenPlayer: (_) {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(fake.opened, ['/v/c.mp4']);
    expect(find.text('3 / 3'), findsOneWidget);
  });

  testWidgets('a landscape clip sits on the app background, not on black bands',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: const ['/v/wide.mp4'],
        index: 0,
        playerFactory: _FakePlayer.new,
        onOpenPlayer: (_) {},
      ),
    ));
    await tester.pumpAndSettle();
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, Colors.transparent,
        reason: 'black above and below a landscape clip reads as a broken page');
  });

  testWidgets('one video is still a feed, with no swipe hint', (tester) async {
    final fake = _FakePlayer();
    await tester.pumpWidget(MaterialApp(
      home: VideoFeedPage(
        paths: const ['/v/only.mp4'],
        index: 0,
        playerFactory: () => fake,
        onOpenPlayer: (_) {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(fake.opened, ['/v/only.mp4']);
    expect(find.text('Tap to open the player'), findsOneWidget);
  });
}
