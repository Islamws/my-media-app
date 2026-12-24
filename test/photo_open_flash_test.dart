import 'package:all_in_one/photo_display.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an ordinary photo is known at once, without waiting', () {
    expect(displayCopyNow('/sdcard/DCIM/a.jpg', max: 2000), (true, '/sdcard/DCIM/a.jpg'));
    expect(displayCopyNow('/sdcard/DCIM/a.png'), (true, '/sdcard/DCIM/a.png'));
  });

  test('a HEIC photo or a grid copy not made yet is not known', () {
    expect(displayCopyNow('/sdcard/DCIM/b.heic', max: 2000).$1, isFalse);
    expect(displayCopyNow('/sdcard/DCIM/c.jpg', max: 300, always: true).$1, isFalse);
  });

  testWidgets('a new copy of the photo draws it on its very first frame',
      (tester) async {
    // Building the photo again (as happens when the opening animation ends)
    // must not leave a frame with nothing on screen.
    await tester.pumpWidget(const MaterialApp(
        home: SmartPhoto('/sdcard/DCIM/a.jpg', cacheWidth: 2000)));
    expect(find.byType(Image), findsOneWidget);
  });
}
