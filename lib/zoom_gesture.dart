import 'dart:math' as math;

/// Two-finger zoom for the video player, kept apart from the widgets so the
/// arbitration can be tested: a second finger must take over from the
/// one-finger brightness, volume and seek drags instead of fighting them.
class ZoomGesture {
  /// Screen = picture * zoom + offset.
  double zoom = 1;
  double offsetX = 0;
  double offsetY = 0;

  final Set<int> fingers = {};
  bool pinching = false;

  double _startDistance = 0;
  double _startZoom = 1;
  double _startOffsetX = 0;
  double _startOffsetY = 0;
  double _startFocalX = 0;
  double _startFocalY = 0;

  final Map<int, (double, double)> _positions = {};

  /// Whether a one-finger drag may act right now.
  bool get dragAllowed => !pinching && fingers.length < 2;

  void down(int pointer, double x, double y) {
    fingers.add(pointer);
    _positions[pointer] = (x, y);
    if (fingers.length < 2) return;
    // The pinch takes over: any running drag is dropped.
    pinching = true;
    final pts = _points;
    if (pts.length < 2) return;
    final dx = pts[0].$1 - pts[1].$1;
    final dy = pts[0].$2 - pts[1].$2;
    _startDistance = math.sqrt(dx * dx + dy * dy);
    _startFocalX = (pts[0].$1 + pts[1].$1) / 2;
    _startFocalY = (pts[0].$2 + pts[1].$2) / 2;
    _startZoom = zoom;
    _startOffsetX = offsetX;
    _startOffsetY = offsetY;
  }

  void move(int pointer, double x, double y, double width, double height) {
    if (!fingers.contains(pointer)) return;
    _positions[pointer] = (x, y);
    if (fingers.length < 2 || _startDistance < 8) return;
    final pts = _points;
    if (pts.length < 2) return;
    final dx = pts[0].$1 - pts[1].$1;
    final dy = pts[0].$2 - pts[1].$2;
    final distance = math.sqrt(dx * dx + dy * dy);
    final focalX = (pts[0].$1 + pts[1].$1) / 2;
    final focalY = (pts[0].$2 + pts[1].$2) / 2;
    final want = (_startZoom * distance / _startDistance).clamp(1.0, 4.0);
    // Keep the picture that was under the fingers under the fingers.
    final anchorX = (_startFocalX - _startOffsetX) / _startZoom;
    final anchorY = (_startFocalY - _startOffsetY) / _startZoom;
    zoom = want;
    offsetX = (focalX - anchorX * want).clamp(width * (1 - want), 0.0);
    offsetY = (focalY - anchorY * want).clamp(height * (1 - want), 0.0);
  }

  void up(int pointer) {
    _positions.remove(pointer);
    fingers.remove(pointer);
    if (fingers.isEmpty) pinching = false;
  }

  void reset() {
    zoom = 1;
    offsetX = 0;
    offsetY = 0;
  }

  List<(double, double)> get _points =>
      [for (final p in fingers) if (_positions[p] != null) _positions[p]!];
}
