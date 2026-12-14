import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// How the items inside a folder are ordered. One list for the whole app, so
/// the video grid, the photo grid and the file grid all offer the same words
/// and mean the same thing by them.
enum SortOrder { nameNatural, newest, oldest, largest, smallest, longest, type }

/// The order a screen starts with when nothing has been chosen yet.
const SortOrder defaultSort = SortOrder.nameNatural;

String sortLabel(SortOrder o) => switch (o) {
      SortOrder.nameNatural => 'Name',
      SortOrder.newest => 'Newest first',
      SortOrder.oldest => 'Oldest first',
      SortOrder.largest => 'Largest first',
      SortOrder.smallest => 'Smallest first',
      SortOrder.longest => 'Longest first',
      SortOrder.type => 'Type',
    };

/// Numbers inside names compare as numbers, so 2 comes before 10. Everything
/// else compares the way a person reads it, ignoring case.
int naturalCompare(String a, String b) {
  final x = a.toLowerCase();
  final y = b.toLowerCase();
  var i = 0, j = 0;
  while (i < x.length && j < y.length) {
    final cx = x.codeUnitAt(i);
    final cy = y.codeUnitAt(j);
    final dx = cx >= 0x30 && cx <= 0x39;
    final dy = cy >= 0x30 && cy <= 0x39;
    if (dx && dy) {
      var si = i, sj = j;
      while (si < x.length && x.codeUnitAt(si) >= 0x30 && x.codeUnitAt(si) <= 0x39) {
        si++;
      }
      while (sj < y.length && y.codeUnitAt(sj) >= 0x30 && y.codeUnitAt(sj) <= 0x39) {
        sj++;
      }
      final nx = int.parse(x.substring(i, si));
      final ny = int.parse(y.substring(j, sj));
      if (nx != ny) return nx.compareTo(ny);
      i = si;
      j = sj;
      continue;
    }
    if (cx != cy) return cx.compareTo(cy);
    i++;
    j++;
  }
  final rest = (x.length - i).compareTo(y.length - j);
  if (rest != 0) return rest;
  // Same name apart from case: keep the order stable and predictable.
  return a.compareTo(b);
}

/// Sorts names the natural way, so "1, 2, 10" rather than "1, 10, 2".
List<T> sortedNaturally<T>(List<T> items, String Function(T) name) {
  final out = [...items];
  out.sort((a, b) => naturalCompare(name(a), name(b)));
  return out;
}

/// One remembered order per screen: videos, photos and files each keep their
/// own, across restarts and across leaving a folder and coming back.
class SortPrefs {
  static final Map<String, SortOrder> _memory = {};
  static File? _file;
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      _file = File('${(await getApplicationSupportDirectory()).path}/sort.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        for (final e in j.entries) {
          final v = SortOrder.values.where((o) => o.name == e.value).firstOrNull;
          if (v != null) _memory[e.key.toString()] = v;
        }
      }
    } catch (_) {}
  }

  static SortOrder of(String screen) => _memory[screen] ?? defaultSort;

  static Future<void> set(String screen, SortOrder order) async {
    _memory[screen] = order;
    try {
      _file ??= File('${(await getApplicationSupportDirectory()).path}/sort.json');
      await _file!.writeAsString(jsonEncode({
        for (final e in _memory.entries) e.key: e.value.name,
      }));
    } catch (_) {}
  }

  /// For tests: forget everything that was remembered.
  static void resetForTest() {
    _memory.clear();
    _file = null;
    _loaded = false;
  }
}
