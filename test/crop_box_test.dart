import '../lib/crop_box.dart';

bool near(double a, double b) => (a - b).abs() < 0.0001;

void expectBox(CropBox b, double l, double t, double r, double bb, String what) {
  if (!near(b.l, l) || !near(b.t, t) || !near(b.r, r) || !near(b.b, bb)) {
    throw StateError('$what: got $b, wanted ($l, $t, $r, $bb)');
  }
}

Future<void> main() async {
  // Free corners: any size, any position.
  expectBox(resizeCorner(CropBox.full, 0, 0.25, 0.30), 0.25, 0.30, 1, 1, 'top-left');
  expectBox(resizeCorner(CropBox.full, 1, 0.70, 0.10), 0, 0.10, 0.70, 1, 'top-right');
  expectBox(resizeCorner(CropBox.full, 2, 0.15, 0.85), 0.15, 0, 1, 0.85, 'bottom-left');
  expectBox(resizeCorner(CropBox.full, 3, 0.55, 0.45), 0, 0, 0.55, 0.45, 'bottom-right');

  // A corner dragged past the picture stays inside it.
  expectBox(resizeCorner(CropBox.full, 3, 1.4, 1.9), 0, 0, 1, 1, 'outside');

  // Never collapses below the minimum size.
  final tiny = clampCrop(0.5, 0.5, 0.5001, 0.5001);
  if (tiny.width < cropMin - 0.0001 || tiny.height < cropMin - 0.0001) {
    throw StateError('crop collapsed: $tiny');
  }

  // Dragging a corner past the opposite one flips instead of inverting.
  final flipped = clampCrop(0.8, 0.7, 0.2, 0.3);
  expectBox(flipped, 0.2, 0.3, 0.8, 0.7, 'flipped');

  // Moving keeps the size and stops at the edges.
  final moved = moveCrop(const CropBox(0.2, 0.2, 0.6, 0.6), 0.1, 0.05);
  expectBox(moved, 0.3, 0.25, 0.7, 0.65, 'move');
  final edge = moveCrop(const CropBox(0.2, 0.2, 0.6, 0.6), 0.9, -0.9);
  expectBox(edge, 0.6, 0, 1, 0.4, 'move clamped');

  // Pinch zooms around the fingers and keeps that point where it was.
  final zoomed = zoomCrop(CropBox.full,
      fromX: 0.5, fromY: 0.5, toX: 0.5, toY: 0.5, scale: 2);
  expectBox(zoomed, 0.25, 0.25, 0.75, 0.75, 'pinch in');
  final out = zoomCrop(const CropBox(0.25, 0.25, 0.75, 0.75),
      fromX: 0.5, fromY: 0.5, toX: 0.5, toY: 0.5, scale: 0.5);
  expectBox(out, 0, 0, 1, 1, 'pinch out clamps to the picture');
  final dragged = zoomCrop(const CropBox(0.2, 0.2, 0.6, 0.6),
      fromX: 0.4, fromY: 0.4, toX: 0.5, toY: 0.4, scale: 1);
  expectBox(dragged, 0.3, 0.2, 0.7, 0.6, 'pinch carries the box');

  // Presets are shortcuts to the largest centred box of that shape.
  expectBox(presetCrop(16 / 9, 16 / 9), 0, 0, 1, 1, 'same shape');
  final square = presetCrop(16 / 9, 1);
  if (!near(square.width, 9 / 16) || !near(square.l, (1 - 9 / 16) / 2)) {
    throw StateError('square preset: $square');
  }
  final wide = presetCrop(1, 16 / 9);
  if (!near(wide.height, 9 / 16) || !near(wide.l, 0) || !near(wide.r, 1)) {
    throw StateError('wide preset: $wide');
  }
  // A preset's shape is measured on the picture, not on the fractions.
  if (!near(square.width * (16 / 9), square.height)) {
    throw StateError('square preset shape drift: $square');
  }
  if (!near(wide.height * (16 / 9), wide.width)) {
    throw StateError('wide preset shape drift: $wide');
  }

  print('Free crop geometry cases passed');
}
