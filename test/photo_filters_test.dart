import '../lib/photo_filters.dart';

bool near(double a, double b, [double tol = 0.01]) => (a - b).abs() <= tol;

void expectMatrix(List<double> m, List<double> want, String what) {
  for (var i = 0; i < 20; i++) {
    if (!near(m[i], want[i], 0.6)) {
      throw StateError('$what: index $i is ${m[i]}, wanted ${want[i]} in $m');
    }
  }
}

Future<void> main() async {
  // No sliders and no filter leaves the picture alone.
  expectMatrix(
      photoMatrix(), identityMatrix, 'untouched picture');

  // Brightness lifts every channel.
  final bright = photoMatrix(brightness: 0.5);
  if (bright[4] < 30) throw StateError('brightness must lift the offset: ${bright[4]}');

  // Contrast pushes away from mid grey.
  final contrast = photoMatrix(contrast: 1);
  if (contrast[0] <= 1.2) throw StateError('contrast must scale the channels: ${contrast[0]}');
  if (contrast[4] >= 0) throw StateError('contrast must darken the low end: ${contrast[4]}');

  // Full desaturation makes every channel the same.
  final grey = photoMatrix(saturation: -1);
  for (var row = 1; row < 3; row++) {
    for (var col = 0; col < 3; col++) {
      if (!near(grey[col], grey[row * 5 + col])) {
        throw StateError('desaturation must equalise the channels: $grey');
      }
    }
  }

  // Warmth trades blue for red.
  final warm = photoMatrix(warmth: 1);
  if (!(warm[4] > warm[14])) {
    throw StateError('warmth must favour red over blue: ${warm[4]} vs ${warm[14]}');
  }

  // A preset is the base, the sliders sit on top of it.
  final mono = photoMatrix(filter: 'mono', brightness: 0.5);
  if (!(mono[4] > photoMatrix(filter: 'mono')[4] + 10)) {
    throw StateError('brightness must apply on top of a filter');
  }
  if (!near(mono[0], mono[5])) throw StateError('a mono preset must stay mono: $mono');

  // Combining is "b first, then a".
  final scaled = <double>[2, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 1, 0];
  final shifted = <double>[1, 0, 0, 0, 10, 0, 1, 0, 0, 10, 0, 0, 1, 0, 10, 0, 0, 0, 1, 0];
  final both = combineMatrices(shifted, scaled);
  if (!near(both[0], 2) || !near(both[4], 10)) {
    throw StateError('order of combination is wrong: $both');
  }

  // Turning swaps the picture's sides.
  final (w1, h1) = rotatedSize(4000, 3000, 1);
  if (w1 != 3000 || h1 != 4000) throw StateError('a quarter turn must swap the sides');
  final (w2, h2) = rotatedSize(4000, 3000, 2);
  if (w2 != 4000 || h2 != 3000) throw StateError('half a turn keeps the sides');

  // The saved picture follows the crop, with even sides.
  final (ow, oh) = outputSize(4000, 3000, 0, 0, 0, 0.5, 0.5);
  if (ow != 2000 || oh != 1500) throw StateError('crop size: $ow x $oh');
  final (tw, th) = outputSize(4000, 3000, 1, 0, 0, 1, 1);
  if (tw != 3000 || th != 4000) throw StateError('turned crop size: $tw x $th');
  final (mw, mh) = outputSize(4000, 3000, 0, 0, 0, 0.001, 0.001);
  if (mw < 2 || mh < 2 || mw.isOdd || mh.isOdd) {
    throw StateError('tiny crops must stay valid and even: $mw x $mh');
  }

  // The copy is a new file next to the original.
  final name = editedName('IMG_1234.jpg', DateTime(2026, 12, 12, 23, 4, 5));
  if (name != 'IMG_1234_edit_20261212_230405.jpg') {
    throw StateError('edited name: $name');
  }

  print('Photo filter and size cases passed');
}
