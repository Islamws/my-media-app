import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photo_editor.dart';

/// The Doodle shapes are objects on the canvas, not paint. He draws one, then
/// drags it, resizes it, copies it and deletes it, and only saving flattens it
/// into the picture.

ui.Image _white(int w, int h) {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF));
  return rec.endRecording().toImageSync(w, h);
}

Future<Uint8List> _render(ui.Image img, PhotoEdit edit, int w, int h) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  paintEdited(c, img, edit,
      area: Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  final out = await rec.endRecording().toImage(w, h);
  final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
  return data!.buffer.asUint8List();
}

Color _at(Uint8List px, int w, int x, int y) {
  final i = (y * w + x) * 4;
  return Color.fromARGB(px[i + 3], px[i], px[i + 1], px[i + 2]);
}

/// The least white pixel in a small window, so an anti-aliased edge still
/// counts as drawn.
double _leastGreen(Uint8List px, int w, int x, int y) {
  var least = 1.0;
  for (var dy = -2; dy <= 2; dy++) {
    for (var dx = -2; dx <= 2; dx++) {
      final g = _at(px, w, x + dx, y + dy).g;
      if (g < least) least = g;
    }
  }
  return least;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the five shape tools exist', () {
    expect(ShapeKind.values, [
      ShapeKind.squiggle,
      ShapeKind.arrow,
      ShapeKind.line,
      ShapeKind.square,
      ShapeKind.circle,
    ]);
    final page = File('lib/photo_editor_page.dart').readAsStringSync();
    for (final label in ['Squiggle', 'Arrow', 'Line', 'Square', 'Circle']) {
      expect(page, contains("'$label'"), reason: '$label must be offered');
    }
    expect(page, contains('Copy this shape'));
    expect(page, contains('Delete this shape'));
  });

  test('a shape is an object: it moves and resizes', () {
    final s = ShapeMark(ShapeKind.square, const Offset(0.1, 0.1),
        const Offset(0.3, 0.3), Colors.red, 0.01);
    s.moveBy(const Offset(0.2, 0.05));
    expect(s.bounds.left, closeTo(0.3, 1e-9));
    expect(s.bounds.top, closeTo(0.15, 1e-9));
    expect(s.bounds.width, closeTo(0.2, 1e-9), reason: 'moving keeps the size');
    s.fitInto(const Rect.fromLTRB(0.1, 0.1, 0.5, 0.5));
    expect(s.bounds.width, closeTo(0.4, 1e-9));
    expect(s.bounds.height, closeTo(0.4, 1e-9));
  });

  test('a squiggle resizes with its points', () {
    final s = ShapeMark(ShapeKind.squiggle, const Offset(0.2, 0.2),
        const Offset(0.2, 0.2), Colors.red, 0.01,
        points: const [Offset(0.2, 0.2), Offset(0.4, 0.4)]);
    expect(s.bounds.width, closeTo(0.2, 1e-9));
    s.fitInto(const Rect.fromLTRB(0.0, 0.0, 0.4, 0.4));
    expect(s.bounds.right, closeTo(0.4, 1e-9));
    expect(s.points.last.dx, closeTo(0.4, 1e-9));
  });

  test('tapping picks the shape under the finger', () {
    final line = ShapeMark(ShapeKind.line, const Offset(0.1, 0.5),
        const Offset(0.9, 0.5), Colors.red, 0.01);
    expect(line.hitTest(const Offset(0.5, 0.5), 0.05), isTrue);
    expect(line.hitTest(const Offset(0.5, 0.8), 0.05), isFalse);
  });

  test('copying an edit copies the shapes, not the same objects', () {
    final edit = PhotoEdit();
    edit.shapes.add(ShapeMark(ShapeKind.circle, const Offset(0.2, 0.2),
        const Offset(0.5, 0.5), Colors.red, 0.01));
    final copy = edit.copy();
    copy.shapes.first.moveBy(const Offset(0.1, 0));
    expect(edit.shapes.first.bounds.left, closeTo(0.2, 1e-9));
    expect(copy.shapes.first.bounds.left, closeTo(0.3, 1e-9));
    expect(PhotoEdit().hasMarks, isFalse);
    expect(edit.hasMarks, isTrue, reason: 'a shape counts as an edit');
  });

  test('saving flattens the shape where he left it', () async {
    final img = _white(100, 100);
    final edit = PhotoEdit();
    final square = ShapeMark(ShapeKind.square, const Offset(0.1, 0.1),
        const Offset(0.5, 0.5), const Color(0xFFFF0000), 0.02);
    edit.shapes.add(square);

    // The square is an outline, so its top edge sits at 10% down.
    var px = await _render(img, edit, 100, 100);
    expect(_leastGreen(px, 100, 30, 10), lessThan(0.3), reason: 'drawn');
    expect(_at(px, 100, 30, 10).r, greaterThan(0.8));
    expect(_leastGreen(px, 100, 80, 80), greaterThan(0.9), reason: 'empty');

    square.moveBy(const Offset(0.4, 0.4));
    px = await _render(img, edit, 100, 100);
    expect(_leastGreen(px, 100, 70, 50), lessThan(0.3),
        reason: 'flattened where it moved to');
    expect(_leastGreen(px, 100, 30, 10), greaterThan(0.9),
        reason: 'nothing left behind');
  });

  test('the canvas wires drawing, selecting, moving and resizing', () {
    final page = File('lib/photo_editor_page.dart').readAsStringSync();
    for (final call in [
      '_startShape(',
      '_updateShape(',
      '_endShape(',
      '_nearHandle(',
      'moveBy(',
      'fitInto(',
      'selectedShape: _selShape',
    ]) {
      expect(page, contains(call), reason: '$call must be wired');
    }
  });
}
