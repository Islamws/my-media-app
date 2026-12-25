import 'dart:io';

import 'package:all_in_one/storage_roots.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A flash drive plugged in while the app is open shows up at once, without
/// restarting the app.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a drive that appears or goes tells the screens', () async {
    final drive = await Directory.systemTemp.createTemp('usb');
    var reported = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('allinone/photo'), (call) async {
      if (call.method == 'volumes') return reported;
      return null;
    });
    final before = storageRootsChanged.value;
    await volumeWatcher.check(force: true);
    expect(storageRootsChanged.value, before, reason: 'nothing new yet');

    reported = [drive.path];
    await volumeWatcher.check(force: true);
    expect(sdRoots, [drive.path]);
    expect(storageRootsChanged.value, before + 1, reason: 'plugged in');

    await volumeWatcher.check(force: true);
    expect(storageRootsChanged.value, before + 1, reason: 'same drives, no news');

    drive.deleteSync();
    await volumeWatcher.check(force: true);
    expect(sdRoots, isEmpty);
    expect(storageRootsChanged.value, before + 2, reason: 'pulled out');
  });

  test('the cheap look at /storage sees a new folder', () async {
    final dir = await Directory.systemTemp.createTemp('storage');
    final a = storageListing(dir.path);
    Directory('${dir.path}/1A2B-3C4D').createSync();
    expect(storageListing(dir.path), isNot(a));
    dir.deleteSync(recursive: true);
    expect(storageListing(dir.path), '');
  });

  test('Android tells the app when a drive is mounted or removed', () {
    final patch = File('tools/patch_android.py').readAsStringSync();
    for (final action in ['ACTION_MEDIA_MOUNTED', 'ACTION_MEDIA_UNMOUNTED', 'ACTION_MEDIA_REMOVED', 'ACTION_MEDIA_EJECT']) {
      expect(patch, contains('Intent.$action'));
    }
    expect(patch, contains('addDataScheme("file")'));
    expect(patch, contains('"allinone/volumes"'));
    expect(patch, contains('watchVolumes(flutterEngine)'));
    expect(patch, contains('unregisterReceiver'));
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('volumeWatcher.start()'));
    final files = File('lib/file_manager_page.dart').readAsStringSync();
    expect(files, contains('storageRootsChanged.addListener(_drivesChanged)'));
    expect(files, contains('storageRootsChanged.removeListener(_drivesChanged)'));
  });
}
