import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Photos page is a widget over a model. The model owns the data, the
/// storage access, the ordering and the settings; the page only draws.

void main() {
  final model = File('lib/photos_model.dart');
  final page = File('lib/photos_page.dart').readAsStringSync();

  test('the model is its own file', () {
    expect(model.existsSync(), isTrue);
    final m = model.readAsStringSync();
    for (final symbol in [
      'class PhotoLibrary',
      'class PhotoFile',
      'class PhotoFolder',
      'class AlbumPrefs',
      'class ViewerPrefs',
      'int? systemRank(',
      'List<PhotoFolder> sortedAlbums(',
      'List<PhotoFile> orderedPhotos(',
      'final PhotoLibrary photoLibrary',
    ]) {
      expect(m, contains(symbol), reason: '$symbol belongs to the model');
    }
  });

  test('the model is not a widget file', () {
    final m = model.readAsStringSync();
    expect(m, isNot(contains("import 'package:flutter/material.dart'")),
        reason: 'no widgets in the model');
    expect(m, isNot(contains('Widget build(')));
  });

  test('the page draws from the model and does not read files itself', () {
    expect(page, contains("import 'photos_model.dart';"));
    expect(page, contains("export 'photos_model.dart';"),
        reason: 'the names the rest of the app imports still resolve');
    expect(page, contains('photoLibrary.orderedIn(folder, _sort)'));
    expect(page, isNot(contains('class PhotoLibrary')));
    expect(page, isNot(contains('class AlbumPrefs')));
    expect(page, isNot(contains('Future<void> scan() async {')),
        reason: 'the scan belongs to the model');
  });
}
