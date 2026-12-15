import 'dart:math' as math;

import 'package:flutter/material.dart';

/// How many album tiles fit across [inner] at [zoom]. Zooming in means bigger
/// tiles and fewer columns; zooming out means more.
int albumColumns(double inner, double zoom) {
  final base = (inner / 110).round().clamp(2, 6);
  return (base / zoom).round().clamp(2, 8);
}

/// The albums as a grid of equal tiles: the same width in every column, the
/// same gap across and down, and every tile inside the page padding. Pinching
/// changes the column count, and the rows re-flow to match.
class AlbumGrid extends StatefulWidget {
  final int count;
  final double bottomInset;
  final ValueChanged<double>? onZoom;

  /// The tile, given the width its column has.
  final Widget Function(BuildContext context, int index, double tileWidth)
      tileBuilder;

  const AlbumGrid({
    super.key,
    required this.count,
    required this.tileBuilder,
    this.bottomInset = 0,
    this.onZoom,
  });

  /// The padding around the grid and between its tiles.
  static const double pad = 12;
  static const double gap = 12;

  @override
  State<AlbumGrid> createState() => _AlbumGridState();
}

class _AlbumGridState extends State<AlbumGrid> {
  double _zoom = 1.0;
  final Map<int, Offset> _pointers = {};
  double? _pinchStart;
  double _pinchFrom = 1.0;

  double _spread() {
    final points = _pointers.values.toList();
    if (points.length < 2) return 0;
    return (points[0] - points[1]).distance;
  }

  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      _pinchStart = _spread();
      _pinchFrom = _zoom;
    }
  }

  void _move(PointerMoveEvent e, double inner) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    final start = _pinchStart;
    if (_pointers.length != 2 || start == null || start <= 0) return;
    final want = (_pinchFrom * (_spread() / start)).clamp(0.55, 2.2);
    // Only rebuild when the pinch would actually change the column count.
    if (albumColumns(inner, _zoom) == albumColumns(inner, want)) return;
    setState(() => _zoom = want);
    widget.onZoom?.call(want);
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    _pinchStart = null;
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // One caption line, and the picture is a square as wide as its column, so
    // the tile's height is exactly its width plus its two lines of caption.
    final line = scaler.scale(14) * 1.4;
    final caption = 6 + line * 2;
    return LayoutBuilder(builder: (context, box) {
      final inner =
          math.max(0.0, box.maxWidth - AlbumGrid.pad * 2);
      final columns = albumColumns(inner, _zoom);
      final tileWidth = math.max(
          0.0, (inner - AlbumGrid.gap * (columns - 1)) / columns);
      return Listener(
        onPointerDown: _down,
        onPointerMove: (e) => _move(e, inner),
        onPointerUp: _up,
        onPointerCancel: _up,
        child: GridView.builder(
          padding: EdgeInsets.fromLTRB(
              AlbumGrid.pad, AlbumGrid.pad, AlbumGrid.pad,
              AlbumGrid.pad + widget.bottomInset),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: AlbumGrid.gap,
            crossAxisSpacing: AlbumGrid.gap,
            mainAxisExtent: tileWidth + caption,
          ),
          itemCount: widget.count,
          itemBuilder: (context, i) =>
              widget.tileBuilder(context, i, tileWidth),
        ),
      );
    });
  }
}

/// The picture and the two caption lines of one album, sized to fill a tile of
/// [width]. Nothing here can grow past the tile, so a long name is cut with an
/// ellipsis instead of pushing the row out of shape.
class AlbumTile extends StatelessWidget {
  final double width;
  final Widget picture;
  final Widget name;
  final Widget count;
  final double radius;

  const AlbumTile({
    super.key,
    required this.width,
    required this.picture,
    required this.name,
    required this.count,
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final line = scaler.scale(14) * 1.4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: width,
          height: width,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: picture,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: line,
          child: Align(alignment: Alignment.centerLeft, child: name),
        ),
        SizedBox(
          height: line,
          child: Align(alignment: Alignment.centerLeft, child: count),
        ),
      ],
    );
  }
}
