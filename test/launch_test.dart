import 'dart:io';

import 'package:all_in_one/diagnostics.dart';
import 'package:all_in_one/launch_guard.dart';
import 'package:all_in_one/startup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A launch may not end on a black screen: every step before the first frame is
/// bounded, nothing throws, and the report can say what happened even when the
/// app never drew or was killed while it was black.

void main() {
  final main = File('lib/main.dart').readAsStringSync();
  final diagnostics = File('lib/diagnostics.dart').readAsStringSync();
  final background = File('lib/app_look.dart').readAsStringSync();

  setUp(() => ErrorLog.entries.clear());

  test('a start-up step that throws is recorded, not thrown onward', () async {
    await runStartupStep('broken', () async => throw StateError('no audio service'));
    expect(ErrorLog.entries, hasLength(1));
    expect(ErrorLog.entries.single, contains('broken'));
    expect(ErrorLog.entries.single, contains('no audio service'));
  });

  test('a start-up step that never finishes gives up instead of hanging', () async {
    final watch = Stopwatch()..start();
    await runStartupStep('slow', () async {
      await Future<void>.delayed(const Duration(seconds: 30));
    }, timeout: const Duration(milliseconds: 200));
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)),
        reason: 'the app is drawn rather than waiting');
    expect(ErrorLog.entries.single, contains('slow'));
  });

  test('a start-up step that works is noted with how long it took', () async {
    await runStartupStep('look', () async {});
    expect(ErrorLog.entries, isEmpty);
    expect(RecentActions.lines.last, contains('start: look'));
  });

  test('the launch path is bounded and the app is drawn whatever happens', () {
    // A visible loading screen is drawn first; the bounded steps run
    // behind it, so their timeouts can never add up to a black screen.
    expect(main.indexOf('runApp(const _BootApp())'),
        lessThan(main.indexOf("runStartupStep('audio service'")),
        reason: 'something visible is drawn before anything slow');
    expect(main, isNot(contains('await loadReportPref()')));
    expect(main, isNot(contains('await appLook.load()')));
    expect(main, contains("runStartupStep('look'"));
    expect(main, contains("runStartupStep('report setting'"));
    expect(main, contains("runStartupStep('audio service'"));
    expect(main, contains('timeout: const Duration(seconds: 3)'),
        reason: 'the audio service is the slow one on a cold start');
    expect(main, contains('Timer(const Duration(seconds: 9), _showApp)'),
        reason: 'a watchdog shows the app even if a step misbehaves');
    expect(main, contains("Text('Mediora'"),
        reason: 'the loading screen says the app is alive, never blank');
  });

  test('tabs are built on first visit, not all on the first frame', () {
    expect(main, contains('final Set<String> _visited'));
    expect(main, contains('if (!_visited.contains(id))'));
  });

  test('the slow work runs after the first frame', () {
    expect(main, contains('void _afterFirstFrame({required bool audioReady})'));
    expect(main, contains("runStartupStep('activity profile'"));
    expect(main, contains("runStartupStep('audio service again'"),
        reason: 'the audio service gets a second, slower try once the app is up');
    expect(main, contains('FrameWatch.start(onRecover:'));
    expect(main, contains('await LaunchGuard.drawn();'));
  });

  test('a launch that never drew is reported at the next one', () {
    expect(main, contains("runStartupStep('launch mark'"));
    expect(main, contains('await LaunchGuard.begin();'));
  });

  test('the launch mark is a file that is written and then removed', () {
    final guard = File('lib/launch_guard.dart').readAsStringSync();
    expect(guard, contains('launch_in_progress'));
    expect(guard, contains('The last launch never drew its first frame'));
    expect(guard, contains('await file.delete()'));
  });

  test('a screen that throws is not a grey box with nothing to tap', () {
    expect(diagnostics, contains('ErrorWidget.builder'));
    expect(diagnostics, contains('Something went wrong on this screen'));
    expect(diagnostics, contains('appRestart.value++'));
    expect(main, contains('installErrorScreen()'));
    expect(main, contains('ValueKey(restart)'),
        reason: 'trying again builds a fresh tree instead of closing the app');
  });

  test('errors reach the saved log, so a killed session still has them', () {
    expect(diagnostics, contains("DebugLog.add('error: \$error');"));
  });

  test('a wallpaper that will not load does not paint the app black', () {
    expect(background, isNot(contains('errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black)')));
    expect(background, contains('colorScheme.surface'));
  });

  test('a launch that never drew leaves a mark, and the next one says so',
      () async {
    final dir = Directory.systemTemp.createTempSync('launch-guard-test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      LaunchGuard.debugDir = null;
    });
    LaunchGuard.debugDir = dir;

    // A launch that starts and then dies before its first frame.
    await LaunchGuard.locate();
    await LaunchGuard.begin();
    expect(File('${dir.path}/launch_in_progress').existsSync(), isTrue);

    // The next launch reads it and records it for the report.
    ErrorLog.entries.clear();
    await LaunchGuard.locate();
    await LaunchGuard.begin();
    expect(ErrorLog.entries.single,
        contains('The last launch never drew its first frame'));

    // Once a launch draws, the mark goes.
    await LaunchGuard.drawn();
    expect(File('${dir.path}/launch_in_progress').existsSync(), isFalse);

    ErrorLog.entries.clear();
    await LaunchGuard.locate();
    await LaunchGuard.begin();
    expect(ErrorLog.entries, isEmpty, reason: 'the last launch was fine');
  });

  testWidgets('a screen that throws says so and offers a way back', (tester) async {
    final original = ErrorWidget.builder;
    addTearDown(() => ErrorWidget.builder = original);
    installErrorScreen();
    final restarts = appRestart.value;
    final panel = ErrorWidget.builder(FlutterErrorDetails(
        exception: StateError('build blew up'),
        stack: StackTrace.current));
    await tester.pumpWidget(MaterialApp(home: panel));
    await tester.pump();
    expect(find.text('Something went wrong on this screen'), findsOneWidget);
    expect(find.textContaining('build blew up'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(appRestart.value, restarts + 1);
  });

  test('a frozen screen leaves a note for the next report', () {
    final watch = File('lib/frame_watch.dart').readAsStringSync();
    expect(watch, contains('the '));
    expect(watch, contains('screen is frozen'));
    expect(watch, contains('drawing again after'));
    expect(watch, contains('scheduleFrame()'),
        reason: 'it asks for a frame rather than guessing from an idle screen');
  });
}
