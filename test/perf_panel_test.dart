import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/perf_panel.dart';

void main() {
  setUp(() {
    perfPanelOpen.value = false;
    perfStats.reset();
  });

  testWidgets('nothing is on screen while the panel is closed', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Stack(children: [Text('app'), PerfPanel()]),
    ));
    expect(find.text('app'), findsOneWidget);
    expect(find.text('Copy report'), findsNothing);
    expect(find.text('build'), findsNothing);
  });

  testWidgets('the panel shows the numbers and can copy them', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Stack(children: [Text('app'), PerfPanel()]),
    ));
    perfSurface.value = 'Photos';
    perfPanelOpen.value = true;
    await tester.pump();

    expect(find.text('Photos'), findsOneWidget);
    expect(find.textContaining('slow frames'), findsOneWidget);
    expect(find.textContaining('decodes'), findsOneWidget);
    expect(find.textContaining('cache 0/'), findsOneWidget);

    final report = perfStats.report();
    expect(report, contains('All-in-One scroll report'));
    expect(report, contains('build:'));
    expect(report, contains('build p95:'));
    expect(report, contains('raster p95:'));
    expect(report, contains('image cache:'));
    // Nothing that could name the phone, a file or a person.
    expect(report, isNot(contains('/storage')));
    expect(report, isNot(contains('Photos')));

    // The preview comes before anything is copied.
    await tester.tap(find.text('Copy report'));
    await tester.pumpAndSettle();
    expect(find.text('This is what will be copied'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(find.text('Copied'), findsOneWidget);
  });

  testWidgets('a slow frame is counted as jank', (tester) async {
    final timing = FrameTiming(
      vsyncStart: 0,
      buildStart: 0,
      buildFinish: 20000,
      rasterStart: 20000,
      rasterFinish: 40000,
      rasterFinishWallTime: 40000,
    );
    perfStats.addFrame(timing);
    expect(perfStats.jankCount, 1);
    expect(perfStats.worstBuildMs, closeTo(20, 1));
  });
}
