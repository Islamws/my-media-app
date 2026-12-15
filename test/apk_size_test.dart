import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The APK carries one architecture: the phone's own. The other two copies of
/// every native library were 31 MB he could never run.

void main() {
  test('the Android project is built for arm64 only', () {
    final patch = File('tools/patch_android.py').readAsStringSync();
    expect(patch, contains('excludes += listOf("lib/x86/**", "lib/x86_64/**", "lib/armeabi-v7a/**")'));
    expect(patch, contains("if 'lib/armeabi-v7a/**' not in g"),
        reason: 'the patch stays idempotent');
    expect(patch, contains('packaging {'),
        reason: 'the filter is applied when the APK is packaged');
  });

  test('a build carrying another architecture fails before it is published', () {
    final wf = File('.github/workflows/build.yml').readAsStringSync();
    expect(wf, contains("grep -q 'lib/arm64-v8a/' /tmp/apk-list.txt"));
    expect(wf, contains("grep -qE 'lib/(x86|x86_64|armeabi-v7a)/' /tmp/apk-list.txt"));
    expect(wf, isNot(contains("unzip -l Mediora.apk | grep")),
        reason: 'a piped grep -q trips pipefail and fails a good build');
    expect(wf.indexOf('lib/arm64-v8a/'), lessThan(wf.indexOf('gh release upload')),
        reason: 'the check runs before anything is published');
  });
}
