/// The kept part of a picture for the video crop, as fractions 0..1.
///
/// Free crop: any rectangle, not only the preset shapes. Kept apart from the
/// widgets so the geometry can be tested without a running app.
class CropBox {
  final double l, t, r, b;
  const CropBox(this.l, this.t, this.r, this.b);

  double get width => r - l;
  double get height => b - t;

  static const full = CropBox(0, 0, 1, 1);

  @override
  bool operator ==(Object other) =>
      other is CropBox && other.l == l && other.t == t && other.r == r && other.b == b;

  @override
  int get hashCode => Object.hash(l, t, r, b);

  @override
  String toString() => 'CropBox($l, $t, $r, $b)';
}

/// Smallest kept side, so a crop can never collapse to nothing.
const double cropMin = 0.06;

/// Keeps a dragged rectangle inside the picture and above the minimum size.
/// Corners dragged past each other swap, so the box follows the finger.
CropBox clampCrop(double l, double t, double r, double b) {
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
  final w = (r - l).clamp(cropMin, 1.0);
  final h = (b - t).clamp(cropMin, 1.0);
  final nl = l.clamp(0.0, 1.0 - w);
  final nt = t.clamp(0.0, 1.0 - h);
  return CropBox(nl, nt, nl + w, nt + h);
}

/// The largest centred box of the wanted shape.
CropBox presetCrop(double sourceAspect, double wantAspect) {
  if (sourceAspect <= 0 || wantAspect <= 0) return CropBox.full;
  if ((wantAspect - sourceAspect).abs() < 0.001) return CropBox.full;
  if (wantAspect < sourceAspect) {
    final w = wantAspect / sourceAspect;
    final l = (1 - w) / 2;
    return CropBox(l, 0, l + w, 1);
  }
  final h = sourceAspect / wantAspect;
  final t = (1 - h) / 2;
  return CropBox(0, t, 1, t + h);
}

/// Pulls one corner to (x, y). Corner: 0 top-left, 1 top-right, 2 bottom-left,
/// 3 bottom-right.
CropBox resizeCorner(CropBox start, int corner, double x, double y) {
  switch (corner) {
    case 0:
      return clampCrop(x, y, start.r, start.b);
    case 1:
      return clampCrop(start.l, y, x, start.b);
    case 2:
      return clampCrop(x, start.t, start.r, y);
    case 3:
      return clampCrop(start.l, start.t, x, y);
    default:
      return start;
  }
}

/// Slides the box without changing its size, stopping at the edges.
CropBox moveCrop(CropBox start, double dx, double dy) {
  final l = (start.l + dx).clamp(0.0, 1.0 - start.width);
  final t = (start.t + dy).clamp(0.0, 1.0 - start.height);
  return CropBox(l, t, l + start.width, t + start.height);
}

/// Two fingers: zooms the kept area around them and carries it along, so the
/// picture grows inside the frame.
CropBox zoomCrop(CropBox start,
    {required double fromX,
    required double fromY,
    required double toX,
    required double toY,
    required double scale}) {
  final k = 1 / scale.clamp(0.2, 5.0);
  return clampCrop(
    toX - (fromX - start.l) * k,
    toY - (fromY - start.t) * k,
    toX + (start.r - fromX) * k,
    toY + (start.b - fromY) * k,
  );
}
