import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Music page is a widget over a model: the folder tree, the view settings
/// and the selection live in the model, the page draws them.

void main() {
  final model = File('lib/music_model.dart');
  final page = File('lib/music_page.dart').readAsStringSync();

  test('the model is its own file', () {
    expect(model.existsSync(), isTrue);
    final m = model.readAsStringSync();
    for (final symbol in [
      'class FolderLook',
      'class MusicView',
      'class MusicTree',
      'class MusicNode',
      'class MusicNav',
      'class MusicSelection',
      'final musicSelection',
      'enum ViewLayout',
      'enum CoverShape',
    ]) {
      expect(m, contains(symbol), reason: '$symbol belongs to the model');
    }
  });

  test('the model holds no widgets', () {
    final m = model.readAsStringSync();
    expect(m, isNot(contains("import 'package:flutter/material.dart'")));
    expect(m, isNot(contains('Widget build(')));
  });

  test('the page draws from the model', () {
    expect(page, contains("import 'music_model.dart';"));
    expect(page, contains("export 'music_model.dart';"));
    expect(page, isNot(contains('class MusicTree')));
    expect(page, isNot(contains('class MusicSelection')));
  });
}
