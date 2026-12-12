import '../lib/zoom_gesture.dart';

bool near(double a, double b, [double tol = 0.5]) => (a - b).abs() <= tol;

Future<void> main() async {
  const w = 1080.0;
  const h = 1920.0;

  // One finger never zooms, and a drag is allowed.
  final g = ZoomGesture();
  g.down(1, 100, 200);
  if (!g.dragAllowed) throw StateError('a single finger must allow the drags');
  g.move(1, 100, 400, w, h);
  if (g.zoom != 1 || g.offsetX != 0 || g.offsetY != 0) {
    throw StateError('one finger must not zoom: $g');
  }

  // A second finger takes over from the brightness drag straight away.
  g.down(2, 300, 200);
  if (g.dragAllowed) throw StateError('two fingers must stop the brightness drag');
  if (!g.pinching) throw StateError('two fingers must start the pinch');

  // Spreading the fingers zooms in and keeps the picture under them.
  g.move(1, 0, 200, w, h);
  g.move(2, 600, 200, w, h);
  if (g.zoom < 1.5) throw StateError('spread must zoom in: ${g.zoom}');
  if (g.offsetX > 0.5 || g.offsetX < w * (1 - g.zoom) - 0.5) {
    throw StateError('offset must stay inside the picture: ${g.offsetX}');
  }
  if (g.offsetY > 0.5 || g.offsetY < h * (1 - g.zoom) - 0.5) {
    throw StateError('vertical offset must stay inside the picture: ${g.offsetY}');
  }

  // Lifting one finger keeps the pinch alive until the last one leaves.
  g.up(2);
  if (!g.pinching || g.dragAllowed) {
    throw StateError('one finger left must not restart the drags');
  }
  g.up(1);
  if (g.pinching || !g.dragAllowed) {
    throw StateError('all fingers up must allow the drags again');
  }

  // Pinching back together returns to the whole picture, never past it.
  final back = ZoomGesture();
  back.down(1, 0, 0);
  back.down(2, 400, 0);
  back.move(1, 0, 0, w, h);
  back.move(2, 100, 0, w, h);
  if (back.zoom != 1 || back.offsetX != 0 || back.offsetY != 0) {
    throw StateError('pinching in must stop at the whole picture: $back');
  }

  // Pinching never goes past 4x.
  final far = ZoomGesture();
  far.down(1, 0, 0);
  far.down(2, 10, 0);
  far.move(1, 0, 0, w, h);
  far.move(2, 1000, 0, w, h);
  if (far.zoom > 4.0) throw StateError('zoom must cap at 4x: ${far.zoom}');

  // Dragging with both fingers together pans the zoomed picture.
  final pan = ZoomGesture();
  pan.down(1, 200, 300);
  pan.down(2, 600, 300);
  pan.move(1, 100, 300, w, h);
  pan.move(2, 500, 300, w, h);
  if (pan.zoom != 1 || pan.offsetX != 0) {
    throw StateError('same-distance fingers must not zoom or pan at 1x: $pan');
  }

  // Reset puts the picture back.
  far.reset();
  if (far.zoom != 1 || far.offsetX != 0 || far.offsetY != 0) {
    throw StateError('reset must return to the whole picture');
  }

  print('Pinch zoom gesture cases passed');
}
