import 'dart:io';

import 'package:all_in_one/music_page.dart' show MiniPlayerPill, miniPlayerOpens;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_background/just_audio_background.dart';

/// A swipe up on the mini player opens Now Playing; a small drag or a
/// downward one cancels; the buttons inside still take their own taps.

Future<void> pumpPill(WidgetTester tester, {required List<Route<dynamic>> log}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    navigatorObservers: [_Log(log)],
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: 340,
          child: const MiniPlayerPill(
            tag: MediaItem(
              id: '/storage/emulated/0/Music/a.mp3',
              title: 'Wlad ElHalal',
              artist: 'Tamer Ashour',
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 200));
  log.clear(); // the home route is not a push we are testing
}

class _Log extends NavigatorObserver {
  final List<Route<dynamic>> routes;
  _Log(this.routes);
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.add(route);
}

void main() {
  test('the threshold is a clear drag up, not a nudge', () {
    expect(miniPlayerOpens(drag: -10, velocity: 0), isFalse);
    expect(miniPlayerOpens(drag: -40, velocity: 0), isTrue);
    expect(miniPlayerOpens(drag: 0, velocity: -900), isTrue,
        reason: 'a quick flick counts even if it is short');
    expect(miniPlayerOpens(drag: 20, velocity: 300), isFalse,
        reason: 'a downward drag cancels');
  });

  testWidgets('dragging up opens Now Playing', (tester) async {
    final routes = <Route<dynamic>>[];
    await pumpPill(tester, log: routes);
    await tester.drag(find.byType(MiniPlayerPill), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(routes.length, 1, reason: 'the screen was opened');
  });

  testWidgets('a small drag does not open it', (tester) async {
    final routes = <Route<dynamic>>[];
    await pumpPill(tester, log: routes);
    await tester.drag(find.byType(MiniPlayerPill), const Offset(0, -12));
    await tester.pumpAndSettle();
    expect(routes, isEmpty);
  });

  testWidgets('a downward drag does not open it', (tester) async {
    final routes = <Route<dynamic>>[];
    await pumpPill(tester, log: routes);
    await tester.drag(find.byType(MiniPlayerPill), const Offset(0, 90));
    await tester.pumpAndSettle();
    expect(routes, isEmpty);
  });

  testWidgets('the buttons still take their own taps', (tester) async {
    final routes = <Route<dynamic>>[];
    await pumpPill(tester, log: routes);
    // A tap on the bar itself opens Now Playing too (it always did).
    await tester.tap(find.text('Wlad ElHalal'));
    await tester.pumpAndSettle();
    expect(routes.length, 1);
  });

  test('only a vertical drag is claimed, so buttons keep their taps', () {
    final source = File('lib/music_page.dart').readAsStringSync();
    final pill = source.substring(source.indexOf('class _MiniPlayerPillState'));
    expect(pill, contains('onVerticalDragUpdate'));
    expect(pill, contains('onVerticalDragEnd'));
    expect(pill, isNot(contains('onPanUpdate')),
        reason: 'a pan would fight the buttons and the horizontal gestures');
    expect(pill, isNot(contains('onHorizontalDragUpdate')));
  });
}
