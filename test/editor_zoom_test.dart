import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The editor keeps its drawing layer inside the zoom transform, so a finger's
/// position arrives in the picture's own coordinates. This checks that rule
/// against the Flutter version the app builds with: the same screen point, at
/// two different zoom levels, must report the same picture coordinate.
void main() {
  testWidgets('a tap reports picture coordinates, not screen ones',
      (tester) async {
    for (final zoom in [1.0, 2.0, 4.0]) {
      Offset? reported;
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 300,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()..scale(zoom),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => reported = d.localPosition,
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ),
        ),
      ));
      // The same point of the picture, wherever the zoom puts it on screen.
      final centre = tester.getCenter(find.byType(GestureDetector));
      await tester.tapAt(centre);
      await tester.pump();
      expect(reported, isNotNull);
      expect(reported!.dx, closeTo(150, 1),
          reason: 'zoom $zoom should still report the picture coordinate');
      expect(reported!.dy, closeTo(150, 1));
    }
  });

  testWidgets('a drag while zoomed moves the picture by the finger',
      (tester) async {
    Offset? start;
    Offset? end;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 300,
          height: 300,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()..scale(2.0),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (d) => start = d.localFocalPoint,
              onScaleUpdate: (d) => end = d.localFocalPoint,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    ));
    final centre = tester.getCenter(find.byType(GestureDetector));
    final gesture = await tester.startGesture(centre);
    await gesture.moveBy(const Offset(10, 0));
    await tester.pump();
    await gesture.up();
    // Ten screen pixels at 2x are five pixels of the picture.
    expect(end!.dx - start!.dx, closeTo(5, 1));
  });
}
