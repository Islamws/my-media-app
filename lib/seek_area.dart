import 'package:flutter/widgets.dart';

/// The part of a seek line his finger works on: as wide as the room it is
/// given, with an optional bubble above it. Places are 0..1 along the line.
class SeekArea extends StatelessWidget {
  final CustomPainter painter;
  final ValueChanged<double> onDown, onMove;
  final VoidCallback onDone, onCancel;
  final Widget? Function(double width)? bubble; // a Positioned
  const SeekArea({
    super.key,
    required this.painter,
    required this.onDown,
    required this.onMove,
    required this.onDone,
    required this.onCancel,
    this.bubble,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        double at(Offset o) => w <= 0 ? 0.0 : (o.dx / w).clamp(0.0, 1.0).toDouble();
        final above = bubble?.call(w);
        return Stack(clipBehavior: Clip.none, children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => onDown(at(d.localPosition)),
            onTapUp: (_) => onDone(),
            // A hold or an up-and-down drag elsewhere took the touch: let go,
            // or the line would stay where the finger was.
            onTapCancel: onCancel,
            onHorizontalDragStart: (d) => onDown(at(d.localPosition)),
            onHorizontalDragUpdate: (d) => onMove(at(d.localPosition)),
            onHorizontalDragEnd: (_) => onDone(),
            // The width must be said: a Stack lets its children be as small as
            // they like, and a bare CustomPaint then shrinks to nothing.
            child: SizedBox(width: w, height: 32, child: CustomPaint(painter: painter)),
          ),
          if (above != null) above,
        ]);
      });
}
