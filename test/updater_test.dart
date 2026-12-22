import 'dart:io';

import 'package:all_in_one/updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('picks highest numbered Mediora APK and ignores legacy names', () {
    const json = '''
    {
      "assets": [
        {"name": "All-in-One.apk", "browser_download_url": "https://example.com/All-in-One.apk"},
        {"name": "Mediora.apk", "browser_download_url": "https://example.com/Mediora.apk"},
        {"name": "Mediora-301.apk", "browser_download_url": "https://example.com/Mediora-301.apk"},
        {"name": "mediora-301.zip", "browser_download_url": "https://example.com/mediora-301.zip"},
        {"name": "Mediora-302.apk", "browser_download_url": "https://example.com/Mediora-302.apk"},
        {"name": "mediora-302.zip", "browser_download_url": "https://example.com/mediora-302.zip"}
      ]
    }
    ''';
    final release = AppUpdater.parseReleaseJson(json);
    expect(release, isNotNull);
    expect(release!.build, 302);
    expect(release.url, 'https://example.com/Mediora-302.apk');
    expect(release.versionLabel, '2.0.0');
  });

  test('falls back to Mediora.apk when only numbered zip exists', () {
    const json = '''
    {
      "assets": [
        {"name": "Mediora.apk", "browser_download_url": "https://example.com/Mediora.apk"},
        {"name": "mediora-299.zip", "browser_download_url": "https://example.com/mediora-299.zip"}
      ]
    }
    ''';
    final release = AppUpdater.parseReleaseJson(json);
    expect(release, isNotNull);
    expect(release!.build, 299);
    expect(release.url, 'https://example.com/Mediora.apk');
    expect(release.versionLabel, '1.0.0');
  });

  test('rejects non-https URLs and malformed JSON', () {
    const insecure = '''
    {
      "assets": [
        {"name": "Mediora-305.apk", "browser_download_url": "http://example.com/Mediora-305.apk"}
      ]
    }
    ''';
    expect(AppUpdater.parseReleaseJson(insecure), isNull);
    expect(AppUpdater.parseReleaseJson('{not valid'), isNull);
    expect(AppUpdater.parseReleaseJson('{"assets": []}'), isNull);
  });

  test('isNewer only returns true for strictly higher build numbers', () {
    const release = MedioraRelease(build: 303, url: 'https://example.com/Mediora-303.apk');
    expect(AppUpdater.isNewer(302, release), isTrue);
    expect(AppUpdater.isNewer(303, release), isFalse);
    expect(AppUpdater.isNewer(304, release), isFalse);
    expect(AppUpdater.isNewer(302, null), isFalse);
  });

  test('isDue respects the 12 hour throttle and clock rollbacks', () {
    final now = DateTime.utc(2026, 12, 22, 12, 0);
    expect(AppUpdater.isDue(null, now), isTrue);
    expect(AppUpdater.isDue(now.subtract(const Duration(hours: 6)), now), isFalse);
    expect(AppUpdater.isDue(now.subtract(const Duration(hours: 12)), now), isTrue);
    expect(AppUpdater.isDue(now.add(const Duration(minutes: 5)), now), isTrue);
  });

  test('the label follows the version rule CI builds with', () {
    final workflow = File('.github/workflows/build.yml').readAsStringSync();
    final rule = RegExp(r'if \[ "\$n" -ge (\d+) \]; then v=([\d.]+); else v=([\d.]+); fi')
        .firstMatch(workflow);
    expect(rule, isNotNull, reason: 'the "Set the release version" rule');
    final from = int.parse(rule!.group(1)!);
    expect(MedioraRelease(build: from, url: 'https://x').versionLabel, rule.group(2));
    expect(MedioraRelease(build: from - 1, url: 'https://x').versionLabel, rule.group(3));
  });

  test('the app looks for an update by itself, and clears old downloads', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('AppUpdater.checkInBackground(context)'));
    final updater = File('lib/updater.dart').readAsStringSync();
    final check = updater.substring(updater.indexOf('static Future<void> checkInBackground('));
    expect(check, contains('isDue('));
    expect(check, contains('await clearDownloads()'));
    expect(updater, contains('await clearDownloads(keep: outFile.path)'));
  });
}
