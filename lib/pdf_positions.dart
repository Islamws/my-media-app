import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where he stopped in each document, and whether he reads PDFs in night mode.
///
/// Kept in one small file, written a moment after he moves rather than on every
/// page turn, so a long read does not mean a write per swipe.
class PdfPositions {
  static final Map<String, int> _pages = {};
  static bool _night = false;
  static File? _file;
  static Future<void>? _loading;
  static Future<void> _writing = Future<void>.value();
  static bool _dirty = false;

  /// A folder to keep the file in, instead of the app's own. Only for tests.
  static Directory? debugDir;

  /// Night mode: white pages inverted, so a long read at night is not a lamp.
  static bool get night => _night;

  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final dir = debugDir ?? await getApplicationSupportDirectory();
      final file = _file = File('${dir.path}/pdf_reading.json');
      if (!await file.exists()) return;
      final json = jsonDecode(await file.readAsString()) as Map;
      _night = json['night'] == true;
      final pages = json['pages'];
      if (pages is Map) {
        pages.forEach((k, v) {
          if (k is String && v is int) _pages[k] = v;
        });
      }
    } catch (_) {
      // A damaged file means starting from the first page, not a broken reader.
    }
  }

  /// The page he was on in this document, 1-based. 1 when it is new to him.
  static int pageOf(String path) => (_pages[path] ?? 1).clamp(1, 1 << 30);

  static void remember(String path, int page) {
    if (page < 1) return;
    if (_pages[path] == page) return;
    _pages[path] = page;
    _saveSoon();
  }

  static void setNight(bool on) {
    if (_night == on) return;
    _night = on;
    _saveSoon();
  }

  static void _saveSoon() {
    _dirty = true;
    _writing = _writing.then((_) async {
      if (!_dirty) return;
      _dirty = false;
      try {
        await _file?.writeAsString(jsonEncode({
          'night': _night,
          'pages': _pages,
        }));
      } catch (_) {
        // Reading position is a convenience, never a reason to fail.
      }
    });
  }

  /// Finishes when the last change has been written.
  static Future<void> get saved => _writing;

  /// Forgets everything: used by tests and by "clear history".
  static void clearForTest() {
    _pages.clear();
    _night = false;
    _file = null;
    _loading = null;
    _dirty = false;
    _writing = Future<void>.value();
  }
}
