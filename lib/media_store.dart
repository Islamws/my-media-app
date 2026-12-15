import 'dart:async';

import 'package:flutter/services.dart';

/// A photo as Android's media store describes it.
class StorePhoto {
  final String path;
  final int size;
  final int modified; // milliseconds
  const StorePhoto(this.path, this.size, this.modified);
}

const _ch = MethodChannel('allinone/photo');

/// Asks the media store for every photo on the phone. Null means the store
/// could not answer (no permission, an old device, a missing channel), so the
/// caller falls back to walking storage exactly as before.
Future<List<StorePhoto>?> mediaStorePhotos() async {
  try {
    final list = await _ch.invokeListMethod<Map>('mediaPhotos');
    if (list == null) return null;
    return [
      for (final m in list)
        StorePhoto(m['path'] as String, (m['size'] as num).toInt(),
            (m['modified'] as num).toInt()),
    ];
  } catch (_) {
    return null;
  }
}

/// Whether [path] sits under one of the storage roots the app shows.
bool underRoot(String path, List<String> roots) {
  for (final r in roots) {
    if (path == r || path.startsWith(r.endsWith('/') ? r : '$r/')) return true;
  }
  return false;
}

/// A hidden folder, or one of the app's own data folders: the same paths the
/// walk has always skipped.
bool hiddenPath(String path, {required bool Function(String) appData}) {
  for (final part in path.split('/')) {
    if (part.isEmpty) continue;
    if (part.startsWith('.')) return true;
  }
  return appData(path);
}

/// One record per path, the newer one winning, so a photo the media store and
/// the walk both know is listed once.
List<StorePhoto> onePerPath(Iterable<StorePhoto> photos) {
  final byPath = <String, StorePhoto>{};
  for (final p in photos) {
    final old = byPath[p.path];
    if (old == null || p.modified > old.modified) byPath[p.path] = p;
  }
  return byPath.values.toList();
}

/// Listens for Android telling us the media store changed, and calls [onChange]
/// once after the burst of writes a single photo produces has settled.
Future<void> watchMediaStore(void Function() onChange,
    {Duration debounce = const Duration(seconds: 2)}) async {
  var waiting = false;
  _ch.setMethodCallHandler((call) async {
    if (call.method != 'mediaChanged') return null;
    if (waiting) return null;
    waiting = true;
    Timer(debounce, () {
      waiting = false;
      onChange();
    });
    return null;
  });
  try {
    await _ch.invokeMethod('watchMedia');
  } catch (_) {
    // An old build or a refused channel: the library keeps its own refresh.
  }
}
