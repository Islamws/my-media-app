import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Dims everything outside [keep], outlines it, draws a thirds grid and the
/// corner grips. Shared by the video crop and the photo editor.
class CropPainter extends CustomPainter {
  final Rect keep;
  final Color accent;
  final bool grips;
  CropPainter(this.keep, {this.accent = const Color(0xFF00E5CC), this.grips = true});

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()..color = Colors.black.withValues(alpha: 0.6);
    final all = Path()..addRect(Offset.zero & size);
    final hole = Path()..addRect(keep);
    canvas.drawPath(Path.combine(PathOperation.difference, all, hole), dim);
    canvas.drawRect(
        keep,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = accent);
    final grid = Paint()..color = Colors.white30;
    for (var k = 1; k < 3; k++) {
      final x = keep.left + keep.width * k / 3;
      final y = keep.top + keep.height * k / 3;
      canvas.drawLine(Offset(x, keep.top), Offset(x, keep.bottom), grid);
      canvas.drawLine(Offset(keep.left, y), Offset(keep.right, y), grid);
    }
    if (!grips) return;
    final grip = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    const arm = 16.0;
    void corner(Offset c, double dx, double dy) {
      canvas.drawLine(c, c + Offset(dx * arm, 0), grip);
      canvas.drawLine(c, c + Offset(0, dy * arm), grip);
    }

    corner(keep.topLeft, 1, 1);
    corner(keep.topRight, -1, 1);
    corner(keep.bottomLeft, 1, -1);
    corner(keep.bottomRight, -1, -1);
  }

  @override
  bool shouldRepaint(CropPainter old) => old.keep != keep || old.accent != accent || old.grips != grips;
}

/// Handles for a free crop: corners resize, inside moves, a drag across the
/// whole picture draws a new area, two fingers zoom.
class CropGesture {
  CropGesture(this.box);

  /// Kept part of the picture, 0..1.
  Rect box;
  int handle = -1;
  Rect _start = Rect.zero;
  Offset _startFocal = Offset.zero;

  int handleAt(Offset p, Rect pixels) {
    const reach = 36.0;
    bool near(Offset c) => (p - c).distance <= reach;
    if (near(pixels.topLeft)) return 0;
    if (near(pixels.topRight)) return 1;
    if (near(pixels.bottomLeft)) return 2;
    if (near(pixels.bottomRight)) return 3;
    if (pixels.contains(p)) return 4;
    return -1;
  }

  /// [focal] is in 0..1 of the picture, the same units as [box]. [frame] is the
  /// kept part on screen and [picture] the whole picture on screen: the finger
  /// is put back into screen pixels before the handles are measured, because
  /// the grips are 36 screen pixels wide.
  void begin(Offset focal, Rect frame, Rect picture, int pointers) {
    _start = box;
    _startFocal = focal;
    final px = Offset(picture.left + focal.dx * picture.width,
        picture.top + focal.dy * picture.height);
    handle = pointers >= 2 ? 4 : handleAt(px, frame);
    // A frame that is still the whole picture cannot be dragged anywhere, so a
    // drag inside it draws a new area from where his finger went down.
    if (handle == 4 && box.width >= 0.999 && box.height >= 0.999) handle = 5;
  }

  /// [focal] is the fingers' middle in 0..1 of the picture, [scale] the pinch
  /// factor (1 with one finger).
  void update(Offset focal, double scale) {
    final shift = focal - _startFocal;
    if (scale != 1 && (handle == 4 || handle < 0)) {
      final k = 1 / scale.clamp(0.2, 5.0);
      final f = _startFocal;
      box = _clamp(
        f.dx - (f.dx - _start.left) * k + shift.dx,
        f.dy - (f.dy - _start.top) * k + shift.dy,
        f.dx + (_start.right - f.dx) * k + shift.dx,
        f.dy + (_start.bottom - f.dy) * k + shift.dy,
      );
      return;
    }
    if (handle == 5) {
      box = _clamp(
        math.min(_startFocal.dx, focal.dx),
        math.min(_startFocal.dy, focal.dy),
        math.max(_startFocal.dx, focal.dx),
        math.max(_startFocal.dy, focal.dy),
      );
      return;
    }
    if (handle == 4) {
      final w = _start.width;
      final h = _start.height;
      final l = (_start.left + shift.dx).clamp(0.0, 1.0 - w);
      final t = (_start.top + shift.dy).clamp(0.0, 1.0 - h);
      box = Rect.fromLTWH(l, t, w, h);
      return;
    }
    if (handle < 0) return;
    box = switch (handle) {
      0 => _clamp(focal.dx, focal.dy, _start.right, _start.bottom),
      1 => _clamp(_start.left, focal.dy, focal.dx, _start.bottom),
      2 => _clamp(focal.dx, _start.top, _start.right, focal.dy),
      _ => _clamp(_start.left, _start.top, focal.dx, focal.dy),
    };
  }

  static const minSide = 0.06;

  Rect _clamp(double l, double t, double r, double b) {
    if (r < l) {
      final m = l;
      l = r;
      r = m;
    }
    if (b < t) {
      final m = t;
      t = b;
      b = m;
    }
    final w = (r - l).clamp(minSide, 1.0);
    final h = (b - t).clamp(minSide, 1.0);
    final nl = l.clamp(0.0, 1.0 - w);
    final nt = t.clamp(0.0, 1.0 - h);
    return Rect.fromLTWH(nl, nt, w, h);
  }
}

/// Distance from [p] to the closest point of a polyline, in the same units.
double distanceToPath(List<Offset> points, Offset p) {
  var best = double.infinity;
  for (final q in points) {
    final d = (q - p).distance;
    if (d < best) best = d;
  }
  return best;
}

double clampDouble(double v, double lo, double hi) => math.min(hi, math.max(lo, v));
