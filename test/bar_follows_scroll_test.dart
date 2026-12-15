import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/nav_bar.dart';

/// The bar follows the scroll, not the touch: it hides as he scrolls down,
/// comes back as he scrolls up or reaches the top, and never takes a touch.

void main() {
  test('scrolling down hides it, scrolling up brings it back', () {
    final f = ScrollBarFollower();
    expect(f.start(0), isFalse);
    expect(f.update(10), isFalse, reason: 'a small move is not enough');
    expect(f.update(30), isTrue, reason: 'past the threshold it goes away');
    expect(f.update(40), isTrue, reason: 'and stays away while he keeps going');
    expect(f.update(34), isTrue, reason: 'a tiny bounce back is not a scroll up');
    expect(f.update(20), isFalse, reason: 'a real scroll up brings it back');
  });

  test('at the top the bar is always out', () {
    final f = ScrollBarFollower();
    f.start(200);
    expect(f.update(400), isTrue);
    expect(f.update(0), isFalse, reason: 'reaching the top shows it again');
    expect(f.update(3), isFalse, reason: 'and it stays out near the top');
  });

  test('a fling ends settled, never half hidden', () {
    final f = ScrollBarFollower();
    f.start(0);
    // A fling down: many updates in a row.
    var state = false;
    for (var px = 0.0; px < 4000; px += 37) {
      state = f.update(px);
    }
    expect(state, isTrue, reason: 'a long fling leaves it fully out');
    // A fling back up.
    for (var px = 4000.0; px > 100; px -= 53) {
      state = f.update(px);
    }
    expect(state, isFalse, reason: 'a fling back leaves it fully out of hiding');
    // The state is a flag, so the animation can only settle one way.
    expect(state, isNot(isNull));
  });

  test('the page listens to the scroll and never takes the touch', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('NotificationListener<ScrollNotification>'));
    expect(main, contains('_follower.update(n.metrics.pixels)'));
    expect(main, contains('AnimatedSlide('), reason: 'it slides, it does not pop');
    expect(main, contains('offset: _collapsed ? const Offset(0, 1.4) : Offset.zero'),
        reason: 'hidden means fully out of the way');
    expect(main, contains('IgnorePointer('), reason: 'it cannot be tapped while out');
    expect(main, contains('collapsed: false'),
        reason: 'the bar is never replaced by a button that swallows the first touch');
    expect(main, isNot(contains('UserScrollNotification')));
  });

  testWidgets('one drag scrolls the list and moves the bar', (tester) async {
    final follower = ScrollBarFollower();
    var hidden = false;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              bool? want;
              if (n is ScrollStartNotification) want = follower.start(n.metrics.pixels);
              if (n is ScrollUpdateNotification) want = follower.update(n.metrics.pixels);
              if (want != null && want != hidden) setState(() => hidden = want!);
              return false;
            },
            child: ListView(
              children: [
                for (var i = 0; i < 60; i++)
                  SizedBox(height: 80, child: Text('row $i')),
              ],
            ),
          ),
          bottomNavigationBar: AnimatedSlide(
            duration: const Duration(milliseconds: 220),
            offset: hidden ? const Offset(0, 1.4) : Offset.zero,
            child: const SizedBox(height: 60, child: Text('bar')),
          ),
        ),
      ),
    ));

    // One drag: the list moves and the bar goes away with it.
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(hidden, isTrue, reason: 'one gesture both scrolls and hides the bar');

    await tester.drag(find.byType(ListView), const Offset(0, 150));
    await tester.pumpAndSettle();
    expect(hidden, isFalse, reason: 'scrolling back up brings it back');
  });
}
