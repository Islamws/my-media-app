import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The release version follows the build number in CI, so a failed or skipped
/// run at 300 cannot leave a later build on version 1, and the version is read
/// back from the packaged APK before anything is published.

void main() {
  final workflow = File('.github/workflows/build.yml').readAsStringSync();

  test('the version is derived from the build number, not typed in', () {
    expect(workflow, contains('name: Set the release version'));
    expect(workflow, contains(r'if [ "$n" -ge 300 ]; then v=2.0.0; else v=1.0.0; fi'));
    expect(workflow, contains(r"version: {v}+{n}"));
  });

  test('the rule runs before the APK is built', () {
    final rule = workflow.indexOf('name: Set the release version');
    final build = workflow.indexOf('name: Build APK (with retries)');
    expect(rule, greaterThan(-1));
    expect(build, greaterThan(rule), reason: 'the version is set before building');
  });

  test('the packaged APK is checked for its version and code', () {
    expect(workflow, contains('name: Verify the version in the packaged APK'));
    expect(workflow, contains('dump badging'));
    expect(workflow, contains(r'if [ "$name" != "$want" ]'));
    expect(workflow, contains(r'if [ "$code" != "$n" ]'));
    final verify = workflow.indexOf('name: Verify the version in the packaged APK');
    final publish = workflow.indexOf('name: Publish APK and ZIP from main only');
    expect(publish, greaterThan(verify),
        reason: 'nothing is published before the version is read back');
  });

  test('the signer is still checked against the same digest', () {
    expect(workflow,
        contains('fdcd15f33d69b8574f053d70d875b1eab4384bdc9d3765d896a253bf58a8aec4'));
    final signer = workflow.indexOf('name: Verify APK signing certificate');
    final publish = workflow.indexOf('name: Publish APK and ZIP from main only');
    expect(publish, greaterThan(signer));
  });
}
