import 'package:all_in_one/seek_area.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Blank extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {}
  @override
  bool shouldRepaint(_Blank old) => false;
}

void main() {
  late List<double> places;
  late int done, cancelled;

  Future<void> show(WidgetTester tester, {VoidCallback? onHold}) async {
    places = [];
    done = 0;
    cancelled = 0;
    // Laid out as in the player: a time, the line, a time.
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: GestureDetector(
          onLongPress: onHold,
          child: SizedBox(
            width: 500,
            child: Row(children: [
              const SizedBox(width: 50),
              Expanded(
                child: SeekArea(
                  painter: _Blank(),
                  onDown: places.add,
                  onMove: places.add,
                  onDone: () => done++,
                  onCancel: () => cancelled++,
                ),
              ),
              const SizedBox(width: 50),
            ]),
          ),
        ),
      ),
    ));
  }

  final line = find.descendant(of: find.byType(SeekArea), matching: find.byType(CustomPaint));

  testWidgets('the line fills the room between the two times', (tester) async {
    await show(tester);
    expect(tester.getSize(line), const Size(400, 32));
  });

  testWidgets('a tap far along the line seeks there', (tester) async {
    await show(tester);
    await tester.tapAt(tester.getTopLeft(find.byType(SeekArea)) + const Offset(300, 16));
    await tester.pump();
    expect(places.last, closeTo(0.75, 0.01));
    expect(done, 1);
  });

  testWidgets('a drag follows the finger and seeks once', (tester) async {
    await show(tester);
    final start = tester.getTopLeft(find.byType(SeekArea)) + const Offset(100, 16);
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(50, 0));
    await finger.moveBy(const Offset(150, 0));
    await finger.up();
    await tester.pump();
    expect(places.last, closeTo(0.75, 0.01));
    expect(done, 1);
  });

  testWidgets('a hold taken by the player lets go of the line', (tester) async {
    await show(tester, onHold: () {});
    await tester.longPressAt(tester.getTopLeft(find.byType(SeekArea)) + const Offset(200, 16));
    await tester.pump();
    expect(cancelled, 1);
    expect(done, 0);
  });
}
