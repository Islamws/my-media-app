import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Video top bar has no menu behind dots: Search, Folder (inside a
/// folder) and Settings are buttons; the rest lives in Settings.

void main() {
  final video = File('lib/video_page.dart').readAsStringSync();

  test('no three-dot menu in the bar', () {
    expect(video, isNot(contains('GlassMenuButton<String>(')));
  });

  test('search, folder and settings are buttons', () {
    expect(video, contains("tooltip: tr('Search')"));
    expect(video, contains("tooltip: tr('Settings')"));
    expect(video, contains("tooltip: tr('Folder')"));
    expect(video, contains('openSettings(context)'));
  });

  test('search keeps the scope it had: the folder he is in', () {
    expect(video, contains('openGlobalSearch(context, folder: inFolder ? openFolder : null)'));
  });

  test('the folder actions are still there, only inside a folder', () {
    expect(video, contains('showVideoFolderActions(context, openFolder!'));
  });

  test('link and editor live in Settings', () {
    final settings = File('lib/settings_page.dart').readAsStringSync();
    expect(settings, contains('openVideoLink(c)'));
    expect(settings, contains('openVideoEditor(c)'));
  });
}
