import 'package:all_in_one/frame_watch.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Coming back to the app asks for a frame at once, so a surface Android gave
/// back is drawn again instead of staying black until he closes the app.

void main() {
  testWidgets('coming back to the app forces a frame', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final w = FrameWatch();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    w.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(tester.binding.hasScheduledFrame, isTrue);
    w.dispose();
  });
}
