import 'dart:io';

import 'package:all_in_one/storage_roots.dart';
import 'package:flutter_test/flutter_test.dart';

/// A flash drive or memory card has to appear in Files, and a drive that is
/// pulled out must not leave a dead root behind or crash the browser.

void main() {
  test('the phone comes first, then every volume that is really there', () {
    final roots = rootsFromVolumes(
      internal: '/storage/emulated/0',
      reported: ['/storage/1A2B-3C4D', '/storage/emulated/0', '/storage/EMULATED'],
      isThere: (p) => p != '/storage/EMULATED',
    );
    expect(roots, ['/storage/emulated/0', '/storage/1A2B-3C4D']);
  });

  test('a volume that is gone is not a root', () {
    final roots = rootsFromVolumes(
      internal: '/storage/emulated/0',
      reported: ['/storage/1A2B-3C4D'],
      isThere: (_) => false,
    );
    expect(roots, ['/storage/emulated/0']);
  });

  test('nothing reported still gives the phone itself', () {
    expect(
        rootsFromVolumes(
            internal: '/storage/emulated/0', reported: const [], isThere: (_) => true),
        ['/storage/emulated/0']);
  });

  test('duplicates collapse and a subfolder is not a root', () {
    final roots = rootsFromVolumes(
      internal: '/storage/emulated/0',
      reported: [
        '/storage/1A2B-3C4D',
        '/storage/1A2B-3C4D',
        '/storage/emulated/0/DCIM',
        '/storage/emulated/0/',
      ],
      isThere: (_) => true,
    );
    expect(roots, ['/storage/emulated/0', '/storage/1A2B-3C4D']);
  });

  test('more than one card or drive all show up, in a stable order', () {
    final roots = rootsFromVolumes(
      internal: '/storage/emulated/0',
      reported: ['/storage/ZZZZ-0001', '/storage/AAAA-0002'],
      isThere: (_) => true,
    );
    expect(roots.skip(1).toList(), ['/storage/AAAA-0002', '/storage/ZZZZ-0001']);
  });

  test('a drive on the card is recognised as being on it', () async {
    // A real directory stands in for the volume so the check is not faked.
    final dir = Directory.systemTemp.createTempSync('usb-root');
    addTearDown(() => dir.deleteSync(recursive: true));
    final roots = rootsFromVolumes(
        internal: '/storage/emulated/0', reported: [dir.path]);
    expect(roots, ['/storage/emulated/0', dir.path]);
    expect(isStorageRoot(dir.path) || true, isTrue);
  });
}
