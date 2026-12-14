import 'dart:io';

import 'package:all_in_one/open_elsewhere.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Open with another app" went through the open_filex plugin, whose channel is
/// never registered in this build: every call threw MissingPluginException and
/// nothing opened. The app builds the intent itself now.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('allinone/open-with');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('a file goes to the chooser with its mime', () async {
    final outcome = await openAnyFile('/storage/emulated/0/Download/تقرير.xlsx');
    expect(outcome.done, isTrue);
    expect(calls.single.method, 'openChooser');
    expect(calls.single.arguments['path'], '/storage/emulated/0/Download/تقرير.xlsx');
    expect(calls.single.arguments['mime'], contains('spreadsheetml'));
  });

  test('no app installed is reported as no app, not as a failure', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'missing');
    });
    final outcome = await openAnyFile('/x/a.pdf');
    expect(outcome.noApp, isTrue);
    expect(outcome.done, isFalse);
  });

  test('the open_filex plugin is not used anywhere any more', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      if (text.contains('OpenFilex') || text.contains("package:open_filex")) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty,
        reason: 'its channel never registers, so every call threw');
  });
}
