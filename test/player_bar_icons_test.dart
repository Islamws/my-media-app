import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Four of the player's menu items live on the top bar now, in his order from
/// the left: Lock the controls, Rotate, Fit to screen, Subtitles. The rest stay
/// in the menu.

void main() {
  final source = File('lib/video_player_page.dart').readAsStringSync();

  test('the four are on the bar in his order', () {
    final lock = source.indexOf("_barIcon(Icons.lock_outline, 'Lock the controls'");
    final rotate = source.indexOf("_barIcon(Icons.screen_rotation, 'Rotate'");
    final fit = source.indexOf("_barIcon(Icons.aspect_ratio, 'Fit to screen'");
    final subs = source.indexOf("_barIcon(Icons.subtitles, 'Subtitles'");
    expect(lock, greaterThan(-1));
    expect(rotate, greaterThan(lock));
    expect(fit, greaterThan(rotate));
    expect(subs, greaterThan(fit));
  });

  test('they are gone from the menu, not duplicated there', () {
    final menu = source.substring(source.indexOf('itemBuilder: (_) => ['));
    final menuBlock = menu.substring(0, menu.indexOf('],') + 2);
    expect(menuBlock, isNot(contains("'Lock the controls'")));
    expect(menuBlock, isNot(contains("'Rotate'")));
    expect(menuBlock, isNot(contains("'Fit to screen'")));
    expect(menuBlock, isNot(contains("'Subtitles'")));
  });

  test('the three he kept are still in the menu', () {
    expect(source, contains("title: Text(tr('Chapters & bookmarks'))"));
    expect(source, contains("title: Text(tr('Audio track'))"));
    expect(source, contains("title: Text(tr('Playback speed'))"));
  });

  test('the bar icons call the same actions the menu did', () {
    expect(source, contains("_barIcon(Icons.lock_outline, 'Lock the controls', _lockControls)"));
    expect(source, contains("_barIcon(Icons.screen_rotation, 'Rotate', _rotate)"));
    expect(source, contains("_barIcon(Icons.aspect_ratio, 'Fit to screen', _cycleFit)"));
    expect(source, contains("_barIcon(Icons.subtitles, 'Subtitles', _pickSubtitle)"));
    expect(source, contains('void _lockControls() {'));
  });

  test('the icons are bigger than they were, and so is the back arrow', () {
    expect(source, contains('icon: Icon(icon, color: Colors.white, size: 26)'));
    expect(source, contains('BoxConstraints.tightFor(width: 38, height: 38)'));
    expect(source, contains('icon: const Icon(Icons.arrow_back, color: white, size: 30)'));
  });

  test('the title steps aside rather than showing two letters', () {
    expect(source, contains('box.maxWidth < 70'));
  });

  test('the bar hides with the controls like the rest of it', () {
    expect(source, contains('if (_showControls)\n                _locked ? _lockOverlay() : _controlsOverlay()'),
        reason: 'the whole overlay, bar included, is what shows and hides');
  });
}
