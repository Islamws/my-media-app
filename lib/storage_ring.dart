import 'package:flutter/material.dart';

/// The pieces of the storage ring, worked out apart from the page so they can
/// be checked: each file type's share of the whole volume, what Android and
/// the apps keep for themselves (used space the scan cannot list), and free.
const storageColors = {
  'Video': Color(0xFFFF7A6B),
  'Audio': Color(0xFFC77DFF),
  'Images': Color(0xFF5AB0FF),
  'Documents': Color(0xFF8BD46A),
  'Archives': Color(0xFFFFB547),
  'Apps': Color(0xFF4FD8C4),
  'Other': Color(0xFF7C8593),
};
const systemColor = Color(0xFF8A8F99);
const systemLabel = 'System & app data';

typedef RingPiece = ({String label, double fraction});

/// Used space the scan could not see: Android itself and private app data.
int systemBytes({required int used, required int counted}) =>
    used > counted ? used - counted : 0;

/// The ring, in order: each type, then the system's part. What is left of the
/// circle is free. Without the volume's size the types share the whole ring.
List<RingPiece> ringPieces({
  required Map<String, int> categories,
  required List<String> order,
  int? total,
  int? used,
}) {
  final counted = categories.values.fold<int>(0, (a, b) => a + b);
  final whole = (total != null && total > 0) ? total : counted;
  if (whole <= 0) return const [];
  final pieces = <RingPiece>[
    for (final c in order)
      if ((categories[c] ?? 0) > 0)
        (label: c, fraction: (categories[c]! / whole).clamp(0.0, 1.0)),
  ];
  if (total != null && total > 0 && used != null) {
    final system = systemBytes(used: used, counted: counted);
    if (system > 0) {
      pieces.add((label: systemLabel, fraction: (system / whole).clamp(0.0, 1.0)));
    }
  }
  // Rounding never lets the pieces run past a full circle.
  var sum = 0.0;
  final out = <RingPiece>[];
  for (final p in pieces) {
    final f = p.fraction < 1.0 - sum ? p.fraction : 1.0 - sum;
    if (f <= 0) break;
    out.add((label: p.label, fraction: f));
    sum += f;
  }
  return out;
}

/// "69%" of the files; a type too small to round up says so instead of 0%.
String sharePercent(int bytes, int counted) {
  if (counted <= 0 || bytes <= 0) return '0%';
  final p = bytes * 100 / counted;
  if (p < 1) return '<1%';
  return '${p.round()}%';
}

/// Draws the ring: a dim track for the free part, the pieces over it, each
/// with a hairline gap so neighbouring colours stay apart.
class StorageRingPainter extends CustomPainter {
  final List<RingPiece> pieces;
  final Color track;
  final double thickness;
  StorageRingPainter(
      {required this.pieces, required this.track, this.thickness = 34});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(thickness / 2, thickness / 2,
        size.width - thickness, size.height - thickness);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness;
    paint.color = track;
    canvas.drawArc(rect, 0, 6.283185307179586, false, paint);
    var start = -1.5707963267948966;
    const gap = 0.012;
    for (final p in pieces) {
      final sweep = p.fraction * 6.283185307179586;
      if (sweep <= 0) continue;
      paint.color = p.label == systemLabel
          ? systemColor
          : storageColors[p.label] ?? systemColor;
      final drawn = sweep > gap * 2 ? sweep - gap : sweep;
      canvas.drawArc(rect, start, drawn, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(StorageRingPainter old) =>
      old.pieces != pieces || old.track != track;
}
