import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photo_editor.dart';

/// Local only: the five Doodle shapes as the painter draws them.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the five shapes', () async {
    final edit = PhotoEdit();
    const w = Color(0xFFFFFFFF);
    edit.shapes.add(ShapeMark(ShapeKind.squiggle, Offset.zero, Offset.zero, w, 0.012,
        points: const [
          Offset(0.08, 0.20), Offset(0.14, 0.10), Offset(0.20, 0.22),
          Offset(0.26, 0.10), Offset(0.32, 0.20),
        ]));
    edit.shapes.add(ShapeMark(
        ShapeKind.arrow, const Offset(0.42, 0.16), const Offset(0.88, 0.16), w, 0.012));
    edit.shapes.add(ShapeMark(
        ShapeKind.line, const Offset(0.08, 0.38), const Offset(0.88, 0.38), w, 0.012));
    edit.shapes.add(ShapeMark(
        ShapeKind.square, const Offset(0.08, 0.52), const Offset(0.42, 0.86), w, 0.012));
    edit.shapes.add(ShapeMark(
        ShapeKind.circle, const Offset(0.52, 0.52), const Offset(0.88, 0.86), w, 0.012));

    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(const Rect.fromLTWH(0, 0, 600, 600),
        Paint()..color = const Color(0xFF1B2430));
    paintEdited(c, _blank(), edit, area: const Rect.fromLTWH(0, 0, 600, 600));
    final img = await rec.endRecording().toImage(600, 600);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('/downloads/doodle-five-shapes.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

ui.Image _blank() {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 600, 600), Paint()..color = const Color(0xFF1B2430));
  return rec.endRecording().toImageSync(600, 600);
}
