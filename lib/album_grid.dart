import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The size a tile is aimed at, from the tab's icon size: the same numbers the
/// photo grid inside a folder uses, so one slider moves both.
double albumTileTarget(double size) => 60 + size.clamp(0.0, 1.0) * 190;

/// How many album tiles fit across [inner] at icon size [size]. A bigger size
/// means bigger tiles and fewer columns.
int albumColumns(double inner, double size) {
  final tile = albumTileTarget(size);
  return ((inner + AlbumGrid.gap) / (tile + AlbumGrid.gap)).round().clamp(2, 8);
}

/// The albums as a grid of equal tiles: the same width in every column, the
/// same gap across and down, and every tile inside the page padding. The tile
/// size comes from the tab's icon size, so the slider and a pinch both change
/// it, and the rows re-flow to match.
class AlbumGrid extends StatefulWidget {
  final int count;
  final double bottomInset;
  /// 0..1, the same icon size the folders use.
  final double size;
  /// Called with the new size when a pinch changes it.
  final ValueChanged<double>? onSize;

  /// The tile, given the width its column has.
  final Widget Function(BuildContext context, int index, double tileWidth)
      tileBuilder;

  const AlbumGrid({
    super.key,
    required this.count,
    required this.tileBuilder,
    this.size = 0.35,
    this.onSize,
    this.bottomInset = 0,
  });

  /// The padding around the grid and between its tiles.
  static const double pad = 12;
  static const double gap = 12;

  @override
  State<AlbumGrid> createState() => _AlbumGridState();
}

class _AlbumGridState extends State<AlbumGrid> {
  final Map<int, Offset> _pointers = {};
  double? _pinchStart;
  double _pinchFrom = 0.35;

  double _spread() {
    final points = _pointers.values.toList();
    if (points.length < 2) return 0;
    return (points[0] - points[1]).distance;
  }

  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      _pinchStart = _spread();
      _pinchFrom = widget.size;
    }
  }

  void _move(PointerMoveEvent e, double inner) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    final start = _pinchStart;
    if (_pointers.length != 2 || start == null || start <= 0) return;
    // Fingers apart means bigger tiles, so the icon size goes up.
    final want = (_pinchFrom * (_spread() / start)).clamp(0.0, 1.0);
    // Only write when the pinch would actually change the column count: the
    // size is saved to disk, so it is not worth a write for every pixel.
    if (albumColumns(inner, widget.size) == albumColumns(inner, want)) return;
    widget.onSize?.call(want);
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
      final columns = albumColumns(inner, widget.size);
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
