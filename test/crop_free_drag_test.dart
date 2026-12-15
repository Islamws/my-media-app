import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/crop_overlay.dart';

/// Free crop: the frame answers his finger. Corners resize, the body moves, and
/// a drag across a frame that is still the whole picture draws a new area.
/// The picture sits at y=100 on screen, 600 by 600, so a touch in the middle of
/// the screen is 0.5,0.5 of the picture.

const _area = Rect.fromLTWH(0, 100, 600, 600);

Offset unit(Offset pixels) =>
    Offset((pixels.dx - _area.left) / _area.width, (pixels.dy - _area.top) / _area.height);

Rect frameOf(Rect box) => Rect.fromLTWH(_area.left + box.left * _area.width,
    _area.top + box.top * _area.height, box.width * _area.width, box.height * _area.height);

/// A touch on the screen, in the 0..1 of the picture that the gesture uses.
Offset at(Offset screen) => unit(screen);

void expectRect(Rect got, Rect want, String what) {
  for (final (a, b, name) in [
    (got.left, want.left, 'left'),
    (got.top, want.top, 'top'),
    (got.right, want.right, 'right'),
    (got.bottom, want.bottom, 'bottom'),
  ]) {
    if ((a - b).abs() > 0.0001) throw StateError('$what: $name got $a, wanted $b ($got)');
  }
}

void main() {
  test('a drag on the frame body moves the frame in free mode', () {
    const box = Rect.fromLTWH(0.2, 0.2, 0.4, 0.4);
    final g = CropGesture(box);
    // Finger down in the middle of the frame, where he would put it.
    g.begin(unit(const Offset(300, 400)), frameOf(box), _area, 1);
    expect(g.handle, 4, reason: 'the body is grabbed, not ignored');
    g.update(unit(const Offset(360, 460)), 1);
    expectRect(g.box, const Rect.fromLTWH(0.3, 0.3, 0.4, 0.4),
        'the frame follows the finger and keeps its size');
  });

  test('a drag past the edge stops at the picture', () {
    const box = Rect.fromLTWH(0.2, 0.2, 0.4, 0.4);
    final g = CropGesture(box);
    g.begin(unit(const Offset(300, 400)), frameOf(box), _area, 1);
    g.update(unit(const Offset(900, 1000)), 1);
    expectRect(g.box, const Rect.fromLTWH(0.6, 0.6, 0.4, 0.4), 'clamped to the edge');
  });

  test('a corner is grabbed where it is drawn', () {
    const box = Rect.fromLTWH(0.2, 0.2, 0.4, 0.4);
    final g = CropGesture(box);
    // Bottom-right corner of the frame: 0.6 of the picture.
    g.begin(unit(const Offset(360, 460)), frameOf(box), _area, 1);
    expect(g.handle, 3, reason: 'the bottom-right grip');
    g.update(unit(const Offset(540, 610)), 1);
    expectRect(g.box, const Rect.fromLTWH(0.2, 0.2, 0.7, 0.65), 'resized from the corner');
  });

  test('picking free and dragging sets the area', () {
    // Free starts on the whole picture, which cannot be moved anywhere.
    const whole = Rect.fromLTWH(0, 0, 1, 1);
    final g = CropGesture(whole);
    g.begin(unit(const Offset(120, 220)), frameOf(whole), _area, 1);
    expect(g.handle, 5, reason: 'a drag across the whole picture draws a new area');
    g.update(unit(const Offset(420, 520)), 1);
    expectRect(g.box, const Rect.fromLTWH(0.2, 0.2, 0.5, 0.5), 'the area follows the finger');
  });

  test('the canvas hands the gesture the frame and the picture', () {
    // The grips are measured on screen, so the gesture needs both rects.
    final page = File('lib/photo_editor_page.dart').readAsStringSync();
    expect(page, contains('_cropPixels(area), area, d.pointerCount'));
    expect(page, contains('behavior: HitTestBehavior.opaque'));
    expect(File('lib/crop_overlay.dart').readAsStringSync(),
        contains('void begin(Offset focal, Rect frame, Rect picture, int pointers)'));
  });

  test('a touch outside the frame leaves it alone', () {
    const box = Rect.fromLTWH(0.4, 0.4, 0.2, 0.2);
    final g = CropGesture(box);
    g.begin(unit(const Offset(30, 130)), frameOf(box), _area, 1);
    expect(g.handle, -1);
    g.update(unit(const Offset(300, 400)), 1);
    expectRect(g.box, const Rect.fromLTWH(0.4, 0.4, 0.2, 0.2), 'unchanged');
  });
}
