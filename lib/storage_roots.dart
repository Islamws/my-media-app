import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

/// The phone's own storage.
const internalRoot = '/storage/emulated/0';

/// Memory cards / USB drives found on the phone, e.g. /storage/1A2B-3C4D.
/// Filled by [findStorageRoots]; empty until then.
List<String> sdRoots = [];

Future<List<String>>? _finding;

/// Internal storage first, then every memory card and USB drive.
///
/// The list used to be looked up once and kept for the whole run, so a flash
/// drive plugged in while the app was open never appeared, and one pulled out
/// stayed in the list. It is refreshed when the app comes back to the front and
/// whenever a folder cannot be read.
Future<List<String>> findStorageRoots() => _finding ??= _find();

/// Looks for volumes again. Returns the new list.
Future<List<String>> refreshStorageRoots() {
  _finding = _find();
  return _finding!;
}

Future<List<String>> _find() async {
  final reported = <String>{};
  try {
    final list = await const MethodChannel('allinone/photo').invokeListMethod<String>('volumes');
    reported.addAll(list ?? const []);
  } catch (_) {}
  try {
    for (final e in Directory('/storage').listSync(followLinks: false)) {
      final n = e.path.substring(e.path.lastIndexOf('/') + 1);
      if (n != 'emulated' && n != 'self') reported.add(e.path);
    }
  } catch (_) {}
  final roots = rootsFromVolumes(internal: internalRoot, reported: reported);
  unreadableVolumes = [
    for (final p in reported)
      if (p != internalRoot && !p.startsWith('$internalRoot/') && !Directory(p).existsSync()) p
  ];
  sdRoots = roots.skip(1).toList();
  return roots;
}

/// Which volumes become roots: the phone's own storage first, then every
/// other volume the system reports that is really there and can be listed.
/// Kept apart from the platform call so it can be checked on its own.
List<String> rootsFromVolumes({
  required String internal,
  required Iterable<String> reported,
  bool Function(String path)? isThere,
}) {
  final exists = isThere ?? (String p) => Directory(p).existsSync();
  final others = <String>{
    for (final p in reported)
      if (p.isNotEmpty && p != internal && !p.startsWith('$internal/')) p,
  }.where(exists).toList()
    ..sort();
  return [internal, ...others];
}

/// Volumes the system says are mounted but this app cannot see: usually a
/// drive that needs the storage permission.
List<String> unreadableVolumes = [];

/// Asks for the storage permission when a mounted volume cannot be read, then
/// looks again. Android needs "all files access" before an app may browse a
/// flash drive.
Future<void> ensureVolumeAccess() async {
  if (unreadableVolumes.isEmpty) return;
  try {
    final granted = await Permission.manageExternalStorage.isGranted;
    if (!granted) await Permission.manageExternalStorage.request();
  } catch (_) {}
  await refreshStorageRoots();
}

/// A volume is present but this app cannot read it: the drive needs the
/// storage permission, or it was just pulled out.
bool volumeNeedsPermission(String path) {
  if (Directory(path).existsSync()) return false;
  try {
    return Directory(path).parent.existsSync();
  } catch (_) {
    return false;
  }
}

/// True for /storage/emulated/0 and for a memory card's top folder.
bool isStorageRoot(String path) => path == internalRoot || sdRoots.contains(path);

/// The memory card [path] is on, or null when it's on the phone itself.
String? sdRootOf(String path) {
  for (final r in sdRoots) {
    if (path == r || path.startsWith('$r/')) return r;
  }
  return null;
}

/// Folders that are skipped when looking for media (app data).
bool isAppDataDir(String path) =>
    path == '$internalRoot/Android' || sdRoots.any((r) => path == '$r/Android');

/// A folder's name for lists; folders on a memory card get "(SD)".
String folderLabel(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  return sdRootOf(path) == null ? name : '$name (SD)';
}

/// Goes up by one every time a flash drive or memory card comes or goes, so
/// screens showing the drives can look again.
final ValueNotifier<int> storageRootsChanged = ValueNotifier(0);

/// Watches for drives while the app is open: Android's "mounted / removed"
/// message, plus a light look at /storage every few seconds as a fallback
/// (some phones mount a flash drive without sending the message to apps).
class VolumeWatcher with WidgetsBindingObserver {
  static const _channel = MethodChannel('allinone/volumes');
  Timer? _poll;
  String _seen = '';
  bool _resumed = true;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        // The path is readable a moment after the message, so look twice.
        await check(force: true);
        Future<void>.delayed(const Duration(milliseconds: 1500), () => check(force: true));
      }
    });
    _seen = storageListing();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_resumed) check();
    });
  }

  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
  }

  /// Looks again when /storage changed (or always, with [force]) and tells
  /// the screens when the list of drives is not what it was.
  Future<void> check({bool force = false}) async {
    final now = storageListing();
    if (!force && now == _seen) return;
    _seen = now;
    final before = sdRoots.join('|');
    await refreshStorageRoots();
    if (sdRoots.join('|') != before) storageRootsChanged.value++;
  }
}

/// The folders under /storage, as one string to compare: cheap enough to
/// read every few seconds.
@visibleForTesting
String storageListing([String dir = '/storage']) {
  try {
    final names = [
      for (final e in Directory(dir).listSync(followLinks: false))
        if (Directory(e.path).existsSync()) e.path,
    ]..sort();
    return names.join('|');
  } catch (_) {
    return '';
  }
}

final volumeWatcher = VolumeWatcher();
