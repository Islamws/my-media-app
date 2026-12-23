import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Builds 310 failed ten times in a row on Maven Central's HTTP 429. Google's
/// copy of Maven Central is installed as a Gradle init script before the APK
/// is built, and asked ahead of every other repository.

void main() {
  final workflow = File('.github/workflows/build.yml').readAsStringSync();
  final script = File('tools/maven_mirror.gradle').readAsStringSync();

  test('the mirror is installed before the APK is built', () {
    final install = workflow.indexOf('cp tools/maven_mirror.gradle ~/.gradle/init.d/');
    final build = workflow.indexOf('name: Build APK (with retries)');
    expect(install, greaterThan(-1));
    expect(build, greaterThan(install));
  });

  test('plugins and libraries both look in the mirror first', () {
    expect(script, contains('https://maven-central.storage-download.googleapis.com/maven2/'));
    expect(script, contains('beforeSettings'));
    final settings = script.substring(script.indexOf('beforeSettings'));
    final mirror = settings.indexOf('pluginManagement.repositories.maven');
    expect(mirror, greaterThan(-1));
    expect(settings.indexOf('pluginManagement.repositories.google()'), greaterThan(mirror));
    expect(settings.indexOf('pluginManagement.repositories.gradlePluginPortal()'),
        greaterThan(settings.indexOf('pluginManagement.repositories.google()')),
        reason: 'the Android plugin must be found in Google before the portal');
    expect(script, contains('dependencyResolutionManagement.repositories.maven'));
  });

  test("Flutter's engine repository comes before Maven Central", () {
    expect(script, contains('https://storage.googleapis.com/download.flutter.io'));
    final projects = script.substring(script.indexOf('if (gradle.parent == null)'));
    expect(projects.indexOf('url = flutterRepo'),
        greaterThan(projects.indexOf('url = mirror')));
  });

  test('included builds are not given project repositories', () {
    expect(script, contains('if (gradle.parent == null)'));
  });
}
