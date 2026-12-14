import 'package:all_in_one/video_tools_page.dart';
import 'package:flutter_test/flutter_test.dart';

/// A "keep this part" cut over the whole file is a copy, not a cut, and it
/// re-encodes the entire video. That is what looks like the button doing
/// nothing, so it has to be refused out loud.

void main() {
  test('the whole file selected is not a cut', () {
    const dur = 2632000; // 43:52
    expect(coversWholeVideo(0, dur, dur), isTrue);
    expect(coversWholeVideo(120, dur - 120, dur), isTrue,
        reason: 'a moment at each end is still the whole thing');
  });

  test('a real selection is allowed', () {
    const dur = 2632000;
    expect(coversWholeVideo(0, 600000, dur), isFalse,
        reason: 'keeping the first ten minutes is a real cut');
    expect(coversWholeVideo(600000, dur, dur), isFalse);
    expect(coversWholeVideo(5000, 90000, dur), isFalse);
  });

  test('an unknown length never starts an encode', () {
    expect(coversWholeVideo(0, 0, 0), isTrue);
  });
}
