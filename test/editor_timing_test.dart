import '../lib/editor/editor_timing.dart';

void expect(int actual, int expected, String scenario) {
  if (actual != expected)
    throw StateError('$scenario: wanted $expected, got $actual');
}

void main() {
  expect(clipDurationMs(1250, 5250, 2), 2000, 'trimmed 2x duration');
  expect(clipSourceMs(1250, 5250, 2, 0), 1250, 'trim start');
  expect(clipSourceMs(1250, 5250, 2, 700), 2650, 'seek at 2x');
  expect(
    clipLocalMs(1250, 2000, 2, 2650),
    700,
    'map native playback to edited time',
  );
  expect(clipSourceMs(1250, 5250, 2, 2000), 5249, 'exclusive trim end');
  expect(clipSourceMs(1250, 5250, 2, -100), 1250, 'clip left boundary');
  expect(clipDurationMs(1250, 5250, 0.5), 8000, 'trimmed slow duration');
  expect(
    clipLocalMs(1250, 8000, 0.5, 2650),
    2800,
    'same source after speed change',
  );
  expect(
    clipSourceMs(1250, 5250, 0.5, 2800),
    2650,
    'source held after speed change',
  );
  expect(musicSourceMs(900, 1200, 299), 1199, 'end of trimmed short loop');
  expect(musicSourceMs(900, 1200, 300), 900, 'loop at actual end');
  expect(musicSourceMs(900, 1200, 950), 950, 'seek across multiple loops');
  print('12 editor timing cases passed');
}
