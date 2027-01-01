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

  group('the shape follows how the menu is opened', () {
    test('a three-dot button drops its menu down', () {
      expect(RegExp(r'GlassMenuButton<String>').allMatches(photos).length,
          greaterThanOrEqualTo(2),
          reason: 'the page dots and the dots inside an album');
      expect(photos, contains('glassMenuEntries(ctx, _pageMenuItems())'));
      expect(photos, contains('glassMenuEntries(ctx, _albumMenuItems(folder))'));
    });

    test('a hold brings up the centred card', () {
      expect(photos, contains('showGlassMenu<String>('),
          reason: 'the album menu on a hold');
      final files = File('lib/file_manager_page.dart').readAsStringSync();
      expect(files, contains('showGlassMenu<void>('),
          reason: 'a hold on a file is the same card in Files');
    });

    test('one list feeds both shapes, so they cannot drift apart', () {
      expect(photos, contains('List<GlassMenuItem<String>> _pageMenuItems()'));
      expect(photos, contains('List<GlassMenuItem<String>> _albumMenuItems('));
      expect(photos, contains('glassMenuRows('));
      expect(glass, contains('List<PopupMenuEntry<T>> glassMenuEntries<T>('));
      expect(glass, contains('List<Widget> glassMenuRows<T>('));
    });

    test('the centred card is rounded on all four corners and gathered', () {
      final body = glass.substring(glass.indexOf('Future<T?> showGlassMenu<T>('));
      expect(body, contains('allCorners: true'));
      expect(body, contains('Alignment alignment = Alignment.center'),
          reason: 'centred unless a caller asks for a corner');
      expect(body, contains('Align('));
      expect(body, contains('IntrinsicWidth('));
      expect(glass, contains('class GlassMenuRow'));
      expect(body, isNot(contains('showModalBottomSheet')));
    });

    test('the viewer\'s More menu opens from its corner above the bar', () {
      final more = photos.substring(photos.indexOf('Future<void> _more('));
      expect(more.substring(0, more.indexOf('builder:')),
          contains('alignment: Alignment.bottomRight'));
    });

    test('the sort and view menus still open as the centred card', () {
      expect(photos, contains('asMenu: true'));
      expect(sort, contains('return showGlassMenu<SortOrder>('));
      expect(view, contains('showGlassMenu<void>('));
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
      for (final short in ["'Wallpaper'", "'PDF'", "'Favourite'", "'Note'", "'Swipe'", "'Open with'", "'View'", "'Sort'"]) {
        expect(photos, contains(short), reason: short);
      }
    });

    test('the page menu has the entries the owner chose', () {
      final start = photos.indexOf('List<GlassMenuItem<String>> _pageMenuItems()');
      final menu = photos.substring(start, photos.indexOf('];', start));
      for (final entry in ["'Search'", "'Collage'", "'Similar photos'", "'Settings'"]) {
        expect(menu, contains(entry), reason: entry);
      }
      for (final gone in ["'Sort'", "'Bin'", "'Show'", "'Favorites'", "'Private'", "'Report'"]) {
        expect(menu, isNot(contains(gone)), reason: 'moved to Settings: $gone');
      }
      final settings = File('lib/settings_page.dart').readAsStringSync();
      for (final moved in ["'Sort'", "'Bin'", "'Show'", "'Favorites'", "'Private'"]) {
        expect(settings, contains(moved), reason: moved);
      }
      expect(RegExp("'Rescan'").allMatches(settings).length, 1, reason: 'one Rescan, in General');
    });

    test('the shared entries do the Photos thing, not the Files one', () {
      final settings = File('lib/settings_page.dart').readAsStringSync();
      expect(settings, contains('openFavourites(c, kind: FavKind.photo)'),
          reason: 'his photo favourites, not every kind');
      expect(settings, contains('openPrivateFolder(c, photosOnly: true)'),
          reason: 'the pictures in the private folder');
    });

    test('a row that is a switch says what it is set to on its second line', () {
      expect(photos, contains("_vertical ? 'Up and down' : 'Side to side'"));
      expect(photos, contains("detail: sortLabel(_sort)"));
    });
  });
}
