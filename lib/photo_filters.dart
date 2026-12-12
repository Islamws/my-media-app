/// Colour maths for the photo editor, kept free of Flutter so it can be tested
/// on its own. Matrices use Flutter's ColorFilter.matrix layout: four rows of
/// [r, g, b, a, offset], offsets on the 0..255 scale.
library;

const List<double> identityMatrix = <double>[
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// A ready-made look. [id] is what the editor stores; [name] is the chip label.
class PhotoFilter {
  final String id;
  final String name;
  final List<double> matrix;
  const PhotoFilter(this.id, this.name, this.matrix);
}

const List<PhotoFilter> photoFilters = <PhotoFilter>[
  PhotoFilter('none', 'Original', identityMatrix),
  PhotoFilter('vivid', 'Vivid', <double>[
    1.18, 0, 0, 0, -12, //
    0, 1.18, 0, 0, -12, //
    0, 0, 1.18, 0, -12, //
    0, 0, 0, 1, 0, //
  ]),
  PhotoFilter('warm', 'Warm', <double>[
    1.08, 0, 0, 0, 8, //
    0, 1.02, 0, 0, 2, //
    0, 0, 0.92, 0, -6, //
    0, 0, 0, 1, 0, //
  ]),
  PhotoFilter('cool', 'Cool', <double>[
    0.92, 0, 0, 0, -6, //
    0, 1.00, 0, 0, 0, //
    0, 0, 1.10, 0, 10, //
    0, 0, 0, 1, 0, //
  ]),
  PhotoFilter('mono', 'Mono', <double>[
    0.299, 0.587, 0.114, 0, 0, //
    0.299, 0.587, 0.114, 0, 0, //
    0.299, 0.587, 0.114, 0, 0, //
    0, 0, 0, 1, 0, //
  ]),
  PhotoFilter('noir', 'Noir', <double>[
    0.9, 1.6, 0.35, 0, -60, //
    0.9, 1.6, 0.35, 0, -60, //
    0.9, 1.6, 0.35, 0, -60, //
    0, 0, 0, 1, 0, //
  ]),
  PhotoFilter('fade', 'Fade', <double>[
    0.84, 0, 0, 0, 26, //
    0, 0.84, 0, 0, 24, //
    0, 0, 0.86, 0, 22, //
    0, 0, 0, 1, 0, //
  ]),
  PhotoFilter('film', 'Film', <double>[
    1.05, 0.02, 0, 0, 6, //
    0.01, 1.00, 0, 0, 0, //
    0, 0.02, 0.92, 0, -4, //
    0, 0, 0, 1, 0, //
  ]),
  PhotoFilter('sepia', 'Sepia', <double>[
    0.393, 0.769, 0.189, 0, 0, //
    0.349, 0.686, 0.168, 0, 0, //
    0.272, 0.534, 0.131, 0, 0, //
    0, 0, 0, 1, 0, //
  ]),
];

PhotoFilter filterById(String id) =>
    photoFilters.firstWhere((f) => f.id == id, orElse: () => photoFilters.first);

/// Applies [b] first, then [a].
List<double> combineMatrices(List<double> a, List<double> b) {
  final out = List<double>.filled(20, 0);
  for (var row = 0; row < 4; row++) {
    for (var col = 0; col < 4; col++) {
      var v = 0.0;
      for (var k = 0; k < 4; k++) {
        v += a[row * 5 + k] * b[k * 5 + col];
      }
      out[row * 5 + col] = v;
    }
    var off = a[row * 5 + 4];
    for (var k = 0; k < 4; k++) {
      off += a[row * 5 + k] * b[k * 5 + 4];
    }
    out[row * 5 + 4] = off;
  }
  return out;
}

/// Brightness, contrast, saturation and warmth, each -1..1 with 0 as the
/// untouched picture.
List<double> adjustMatrix({
  double brightness = 0,
  double contrast = 0,
  double saturation = 0,
  double warmth = 0,
}) {
  final b = brightness.clamp(-1.0, 1.0) * 90;
  final c = 1 + contrast.clamp(-1.0, 1.0) * 0.75;
  final s = 1 + saturation.clamp(-1.0, 1.0);
  final w = warmth.clamp(-1.0, 1.0);

  // Contrast pivots around mid grey, then brightness shifts.
  final contrastOffset = 128 * (1 - c) + b;
  final warm = <double>[
    1 + w * 0.12, 0, 0, 0, w * 32 + contrastOffset, //
    0, 1, 0, 0, contrastOffset, //
    0, 0, 1 - w * 0.12, 0, -w * 32 + contrastOffset, //
    0, 0, 0, 1, 0, //
  ];
  final contrastMatrix = <double>[
    c, 0, 0, 0, 0, //
    0, c, 0, 0, 0, //
    0, 0, c, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
  // Luminance weights keep greys grey while saturation changes.
  final sat = <double>[
    0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s, 0, 0, //
    0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s, 0, 0, //
    0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
  return combineMatrices(sat, combineMatrices(warm, contrastMatrix));
}

/// The whole look: the preset first, then the sliders on top of it.
List<double> photoMatrix({
  String filter = 'none',
  double brightness = 0,
  double contrast = 0,
  double saturation = 0,
  double warmth = 0,
}) {
  final base = filterById(filter).matrix;
  final adjust = adjustMatrix(
    brightness: brightness,
    contrast: contrast,
    saturation: saturation,
    warmth: warmth,
  );
  return combineMatrices(adjust, base);
}

/// Picture size after quarter turns.
(double, double) rotatedSize(double width, double height, int quarterTurns) {
  final turns = quarterTurns % 4;
  return turns.isOdd ? (height, width) : (width, height);
}

/// The saved picture's size: the crop of the turned picture, even numbers and
/// never smaller than two pixels.
(int, int) outputSize(
    double width, double height, int quarterTurns, double left, double top, double right, double bottom) {
  final (rw, rh) = rotatedSize(width, height, quarterTurns);
  var w = (rw * (right - left).clamp(0.02, 1.0)).round();
  var h = (rh * (bottom - top).clamp(0.02, 1.0)).round();
  if (w < 2) w = 2;
  if (h < 2) h = 2;
  return (w - w % 2, h - h % 2);
}

/// A file name for the edited copy, next to the original.
String editedName(String originalName, DateTime at) {
  final dot = originalName.lastIndexOf('.');
  final base = dot > 0 ? originalName.substring(0, dot) : originalName;
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp = '${at.year}${two(at.month)}${two(at.day)}_'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}';
  return '${base}_edit_$stamp.jpg';
}
