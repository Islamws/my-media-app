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

  testWidgets('no frame after coming back rebuilds instead of staying black',
      (tester) async {
    await tester.pumpWidget(const SizedBox());
    var recovered = 0;
    final w = FrameWatch(onRecover: () => recovered++);
    w.didChangeAppLifecycleState(AppLifecycleState.resumed);
    // Nothing draws: three seconds asks again, six seconds recovers once.
    await tester.pump(const Duration(seconds: 7));
    expect(recovered, 1);
    await tester.pump(const Duration(seconds: 10));
    expect(recovered, 1, reason: 'recovery fires once per return');
    w.dispose();
  });
}
