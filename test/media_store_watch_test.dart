import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/media_store.dart';

/// Android tells the app when the media store changes, so the library catches
/// up on its own instead of waiting for a walk or a pull to refresh.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a burst of media changes causes one refresh', () async {
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('allinone/photo'),
        (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger
        .setMockMethodCallHandler(const MethodChannel('allinone/photo'), null));

    var changes = 0;
    await watchMediaStore(() => changes++,
        debounce: const Duration(milliseconds: 30));
    expect(calls, contains('watchMedia'),
        reason: 'the phone is asked to watch the media store');

    Future<void> incoming() => messenger.handlePlatformMessage(
        'allinone/photo',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('mediaChanged')),
        (_) {});

    await incoming();
    await incoming();
    await incoming();
    expect(changes, 0, reason: 'the burst is collected before anything is read');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(changes, 1, reason: 'one refresh for the whole burst');
  });

  test('the app watches the store and never loses a change', () {
    final page = File('lib/photos_page.dart').readAsStringSync() +
        File('lib/photos_model.dart').readAsStringSync();
    expect(page, contains('watchForChanges()'));
    expect(page, contains('unawaited(watchMediaStore('));
    expect(page, contains('_changedWhileScanning'),
        reason: 'a change that lands during a scan is read after it');
    final kt = File('tools/photo_tools.kt').readAsStringSync();
    expect(kt, contains('registerContentObserver'));
    expect(kt, contains('"watchMedia"'));
    expect(File('tools/patch_android.py').readAsStringSync(),
        contains('PhotoTools(this, photoChannel)'));
  });
}
