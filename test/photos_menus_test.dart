import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every menu in Photos is one family: a line is a word where a word will do,
/// and the menu floats in the middle of the screen gathered to its content
/// instead of running full width from under the row to the bottom edge.

void main() {
  final photos = File('lib/photos_page.dart').readAsStringSync();
  final sort = File('lib/sort_sheet.dart').readAsStringSync();
  final view = File('lib/media_view.dart').readAsStringSync();
  final glass = File('lib/glass_sheet.dart').readAsStringSync();

  group('one shape for every menu in Photos', () {
    test('the album menu and the photo menu float in the middle', () {
      expect(RegExp(r'showGlassMenu<').allMatches(photos).length,
          greaterThanOrEqualTo(2));
      expect(photos, isNot(contains('showDragHandle: true')),
          reason: 'nothing in Photos is a bottom sheet any more');
    });

    test('sort and view are the same centred menu', () {
      expect(photos, contains('asMenu: true'));
      expect(sort, contains('bool asMenu = false'));
      expect(sort, contains('return showGlassMenu<SortOrder>('));
      expect(view, contains('bool asMenu = false'));
      expect(view, contains('showGlassMenu<void>('));
    });

    test('the centred menu is rounded on all four corners and gathered', () {
      final body = glass.substring(glass.indexOf('Future<T?> showGlassMenu<T>('));
      expect(body, contains('allCorners: true'));
      expect(body, contains('Center('));
      expect(body, contains('IntrinsicWidth('));
      expect(glass, contains('class GlassMenuRow'),
          reason: 'one family of rows');
      expect(body, isNot(contains('showModalBottomSheet')));
    });

    test('a row is the same row the three-dot menus draw', () {
      final row = glass.substring(glass.indexOf('class GlassMenuRow'));
      expect(row.substring(0, row.indexOf('Future<T?> showGlassMenu')), contains('_MenuRow('));
      expect(row, contains('_menuRowHeight'));
    });
  });

  group('one word a line', () {
    test('the album menu lost its qualifiers', () {
      for (final gone in [
        'Pin to top (number 1)',
        'Lock with fingerprint',
        'Remove fingerprint lock',
        'Hide album',
        'Unhide album',
        'Delete album',
      ]) {
        expect(photos, isNot(contains(gone)), reason: 'still there: $gone');
      }
      for (final short in ["'Pin'", "'Rename'", "'Lock'", "'Unlock'", "'Hide'", "'Unhide'", "'Delete'", "'Bin'"]) {
        expect(photos, contains(short), reason: short);
      }
    });

    test('the photo menu lost its qualifiers too', () {
      for (final gone in [
        'Set as wallpaper',
        'Make PDF',
        'Make a PDF',
        'Add to favourites',
        'Remove from favourites',
        'Add note',
        'Edit note',
        'Swipe side to side',
        'Swipe up and down',
        'Open with another app',
        'Show hidden albums',
        'Hidden photos',
        'View & sort',
        'Sort by',
      ]) {
        expect(photos, isNot(contains(gone)), reason: 'still there: $gone');
      }
      for (final short in ["'Wallpaper'", "'PDF'", "'Favourite'", "'Note'", "'Swipe'", "'Open with'", "'Show hidden'", "'Hidden'", "'View'", "'Sort'"]) {
        expect(photos, contains(short), reason: short);
      }
    });

    test('the page menu is as complete as the Files menu', () {
      for (final entry in [
        "'Search'",
        "'Sort'",
        "'View'",
        "'Collage'",
        "'Favourites'",
        "'Private'",
        "'Hidden'",
        "'Show hidden'",
        "'Rescan'",
        "'Bin'",
        "'Storage'",
        "'Backup'",
        "'Restore'",
        "'Report'",
        "'Appearance'",
        "'About'",
      ]) {
        expect(photos, contains(entry), reason: entry);
      }
    });

    test('the shared entries do the Photos thing, not the Files one', () {
      expect(photos, contains('openFavourites(context, kind: FavKind.photo)'),
          reason: 'his photo favourites, not every kind');
      expect(photos, contains('openPrivateFolder(context, photosOnly: true)'),
          reason: 'the pictures in the private folder');
      expect(photos, contains('showDiagnostics(context)'),
          reason: 'the report sheet, not the Files switch');
    });

    test('a row that is a switch says what it is set to on its second line', () {
      expect(photos, contains("_vertical ? 'Up and down' : 'Side to side'"));
      expect(photos, contains("detail: sortLabel(_sort)"));
    });
  });
}
