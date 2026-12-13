import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:audio_metadata_reader/audio_metadata_reader.dart' as meta;
import 'storage_roots.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'audio_tools.dart' show saveMp3Cover;
import 'tag_text.dart';

final AudioPlayer player = AudioPlayer();

const _audioExts = {'.mp3', '.m4a', '.aac', '.flac', '.wav', '.ogg', '.opus', '.wma'};

bool isAudio(String path) {
  final i = path.lastIndexOf('.');
  return i != -1 && _audioExts.contains(path.substring(i).toLowerCase());
}

String baseName(String path) {
  final parts = path.split('/').where((e) => e.isNotEmpty).toList();
  return parts.isEmpty ? '' : parts.last;
}

String titleOf(String path) {
  final name = baseName(path);
  final i = name.lastIndexOf('.');
  return i > 0 ? name.substring(0, i) : name;
}

String fmtDuration(int ms) {
  if (ms <= 0) return '';
  final d = Duration(milliseconds: ms);
  return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

class Track {
  final String path;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final int size;
  final int modified;
  final String? cover;

  const Track({
    required this.path,
    required this.title,
    this.artist = '',
    this.album = '',
    this.durationMs = 0,
    this.size = 0,
    this.modified = 0,
    this.cover,
  });

  Map<String, dynamic> toJson() => {
        'p': path,
        't': title,
        'ar': artist,
        'al': album,
        'd': durationMs,
        's': size,
        'm': modified,
        'c': cover,
      };

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        path: j['p'] as String,
        title: j['t'] as String,
        artist: (j['ar'] ?? '') as String,
        album: (j['al'] ?? '') as String,
        durationMs: (j['d'] ?? 0) as int,
        size: (j['s'] ?? 0) as int,
        modified: (j['m'] ?? 0) as int,
        cover: j['c'] as String?,
      );

  MediaItem toMediaItem() => MediaItem(
        id: path,
        title: title,
        artist: artist.isEmpty ? null : artist,
        album: album.isEmpty ? null : album,
        duration: durationMs > 0 ? Duration(milliseconds: durationMs) : null,
        artUri: cover != null ? Uri.file(cover!) : null,
      );
}

/// The picture file behind a [MediaItem]'s artwork, when it is a file on the
/// phone. A stream's artwork is a web address, and asking a web address for a
/// file path throws, which used to leave the player with a broken panel.
String? artworkFileOf(MediaItem? item) {
  final uri = item?.artUri;
  if (uri == null || uri.scheme != 'file') return null;
  try {
    return uri.toFilePath();
  } catch (_) {
    return null;
  }
}

/// A picture on the web for a [MediaItem] (a station logo), when there is one.
String? artworkUrlOf(MediaItem? item) {
  final uri = item?.artUri;
  if (uri == null) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  return uri.toString();
}

/// True when what is playing is a stream (radio, a podcast episode) rather
/// than a file on the phone.
bool isStreamItem(MediaItem? item) {
  final id = item?.id;
  return id != null && !id.startsWith('/');
}

/// True only for live radio: it has no length, so it gets a LIVE marker
/// instead of a seek bar. A podcast episode is a stream too, but it has a
/// length and behaves like a song.
bool isLiveItem(MediaItem? item) => item?.extras?['live'] == true;

/// The order used by both the folder list and the Now playing sheet.
int compareFolderSongs(Track a, Track b) {
  final title = a.title.toLowerCase().compareTo(b.title.toLowerCase());
  return title == 0 ? a.path.compareTo(b.path) : title;
}

class MusicLibrary extends ChangeNotifier {
  List<Track> tracks = [];
  Map<String, Track> _byPath = {};
  bool scanning = false;
  int total = 0;
  final ValueNotifier<int> scanned = ValueNotifier<int>(0);

  bool _loaded = false;
  late Directory _dir;

  /// Covers the user picked (song path → image file); they win over the
  /// picture inside the file.
  Map<String, String> _custom = {};
  File get _customFile => File('${_dir.path}/custom_covers.json');

  bool hasCustomCover(String path) => _custom.containsKey(path);

  void _saveCustom() {
    try {
      _customFile.writeAsStringSync(jsonEncode(_custom));
    } catch (_) {}
  }

  /// Uses [image] as the cover of the song at [path]. For MP3 it's also
  /// written into the file, so other apps show it too.
  Future<void> setCustomCover(String path, Uint8List image) async {
    if (!_loaded) await load();
    final ext = image.length > 4 && image[0] == 0x89 && image[1] == 0x50 ? 'png' : 'jpg';
    final f = File('${_dir.path}/covers/custom_${path.hashCode.toUnsigned(32).toRadixString(16)}'
        '_${DateTime.now().millisecondsSinceEpoch}.$ext');
    await f.writeAsBytes(image);
    final old = _custom[path];
    _custom[path] = f.path;
    _saveCustom();
    _deleteIfUnused(old);
    if (path.toLowerCase().endsWith('.mp3')) {
      try {
        await saveMp3Cover(path, image);
      } catch (_) {}
    }
    await refreshFile(path);
  }

  Future<void> removeCustomCover(String path) async {
    final old = _custom.remove(path);
    _saveCustom();
    _deleteIfUnused(old);
    await refreshFile(path);
  }

  /// A cover file can be shared by a whole folder: delete it only when no
  /// song uses it any more.
  void _deleteIfUnused(String? file) {
    if (file == null || _custom.containsValue(file)) return;
    try {
      File(file).deleteSync();
    } catch (_) {}
  }

  /// One cover for many songs (a whole folder). MP3s also get it inside
  /// the file. [onProgress] gets how many are done.
  Future<void> setCoverForAll(List<String> paths, Uint8List image,
      {void Function(int done)? onProgress}) async {
    if (!_loaded) await load();
    final ext = image.length > 4 && image[0] == 0x89 && image[1] == 0x50 ? 'png' : 'jpg';
    final f = File('${_dir.path}/covers/folder_${DateTime.now().millisecondsSinceEpoch}.$ext');
    await f.writeAsBytes(image);
    final olds = <String>[];
    for (final p in paths) {
      final old = _custom[p];
      if (old != null) olds.add(old);
      _custom[p] = f.path;
    }
    _saveCustom();
    for (final o in olds.toSet()) {
      _deleteIfUnused(o);
    }
    var n = 0;
    for (final p in paths) {
      if (p.toLowerCase().endsWith('.mp3')) {
        try {
          await saveMp3Cover(p, image);
        } catch (_) {}
      }
      onProgress?.call(++n);
    }
    await refreshFiles([for (final p in paths) (p, null)]);
  }

  /// Removes the covers added from this app for these songs.
  Future<void> removeCoversForAll(List<String> paths) async {
    final olds = <String>[];
    for (final p in paths) {
      final o = _custom.remove(p);
      if (o != null) olds.add(o);
    }
    _saveCustom();
    for (final o in olds.toSet()) {
      _deleteIfUnused(o);
    }
    await refreshFiles([for (final p in paths) (p, null)]);
  }

  Track trackFor(String path) =>
      _byPath[path] ?? Track(path: path, title: titleOf(path));

  Future<void>? _loadTask;

  Future<void> load() => _loaded ? Future<void>.value() : (_loadTask ??= _load());

  Future<void> _load() async {
    final base = await getApplicationSupportDirectory();
    _dir = Directory('${base.path}/library');
    Directory('${_dir.path}/covers').createSync(recursive: true);
    try {
      if (await _customFile.exists()) {
        _custom = Map<String, String>.from(jsonDecode(await _customFile.readAsString()) as Map);
      }
    } catch (_) {}
    final f = File('${_dir.path}/tracks_v2.json');
    if (await f.exists()) {
      try {
        final list = jsonDecode(await f.readAsString()) as List;
        tracks = list
            .map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        _byPath = {for (final t in tracks) t.path: t};
      } catch (_) {}
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> scan() async {
    if (scanning) return;
    if (!_loaded) await load();
    scanning = true;
    total = 0;
    scanned.value = 0;
    notifyListeners();

    final paths = <String>[];
    for (final root in await findStorageRoots()) {
      await _walk(Directory(root), paths);
    }
    total = paths.length;

    final result = <Track>[];
    var n = 0;
    for (final p in paths) {
      n++;
      try {
        final file = File(p);
        final stat = await file.stat();
        // Skip tiny system sounds, but keep short files the user already
        // has in the library (e.g. ringtones cut with Trim).
        if (stat.size < 200 * 1024 && !_byPath.containsKey(p)) continue;
        final mod = stat.modified.millisecondsSinceEpoch;
        final old = _byPath[p];
        if (old != null && old.size == stat.size && old.modified == mod) {
          result.add(old);
        } else {
          result.add(_readTrack(file, stat.size, mod));
        }
      } catch (_) {}
      if (n % 10 == 0) {
        scanned.value = n;
        await Future.delayed(Duration.zero);
      }
    }
    scanned.value = n;

    tracks = result;
    _byPath = {for (final t in tracks) t.path: t};
    try {
      await File('${_dir.path}/tracks_v2.json').writeAsString(
        jsonEncode(tracks.map((t) => t.toJson()).toList()),
      );
    } catch (_) {}
    scanning = false;
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await File('${_dir.path}/tracks_v2.json').writeAsString(
        jsonEncode(tracks.map((t) => t.toJson()).toList()),
      );
    } catch (_) {}
  }

  void _commit(List<Track> list) {
    tracks = list;
    _byPath = {for (final t in tracks) t.path: t};
    notifyListeners();
    _save();
  }

  /// Forgets songs that were deleted or moved away.
  void removePaths(Iterable<String> paths) {
    final gone = paths.toSet();
    _commit([for (final t in tracks) if (!gone.contains(t.path)) t]);
  }

  /// Reads [path] again (after a rename, tag edit, copy or trim) and puts it
  /// in the library, replacing [oldPath] when given.
  Future<void> refreshFile(String path, {String? oldPath}) =>
      refreshFiles([(path, oldPath)]);

  /// Same as [refreshFile] for many files at once (new path, old path).
  Future<void> refreshFiles(List<(String, String?)> changes) async {
    if (!_loaded) await load();
    final fresh = <String, Track?>{}; // by new path
    final replaced = <String, String>{}; // old or same path -> new path
    var customChanged = false;
    for (final (path, oldPath) in changes) {
      if (oldPath != null && oldPath != path && _custom.containsKey(oldPath)) {
        _custom[path] = _custom.remove(oldPath)!;
        customChanged = true;
      }
      Track? t;
      try {
        final f = File(path);
        final st = await f.stat();
        if (st.type == FileSystemEntityType.file && isAudio(path)) {
          t = _readTrack(f, st.size, st.modified.millisecondsSinceEpoch);
        }
      } catch (_) {}
      fresh[path] = t;
      replaced[path] = path;
      if (oldPath != null) replaced[oldPath] = path;
    }
    if (customChanged) _saveCustom();
    final list = <Track>[];
    final placed = <String>{};
    for (final t in tracks) {
      final to = replaced[t.path];
      if (to == null) {
        list.add(t);
      } else if (placed.add(to) && fresh[to] != null) {
        list.add(fresh[to]!);
      }
    }
    for (final e in fresh.entries) {
      if (!placed.contains(e.key) && e.value != null) list.add(e.value!);
    }
    _commit(list);
  }

  /// Refresh only indexed tracks whose file has changed or is new.
  Future<void> addIndexed(Iterable<String> paths) async {
    await load();
    final changes = <(String, String?)>[];
    for (final path in paths.toSet()) {
      if (!isAudio(path)) continue;
      try {
        final stat = await File(path).stat();
        if (stat.type != FileSystemEntityType.file || stat.size == 0) continue;
        final previous = _byPath[path];
        if (previous?.size == stat.size && previous?.modified == stat.modified.millisecondsSinceEpoch) continue;
        changes.add((path, null));
      } on FileSystemException { /* The file can disappear after indexing. */ }
    }
    if (changes.isNotEmpty) await refreshFiles(changes);
  }

  /// A folder was renamed or moved: point its songs at the new place.
  void folderMoved(String from, String to) {
    var customChanged = false;
    for (final k in [..._custom.keys]) {
      if (k.startsWith('$from/')) {
        _custom['$to${k.substring(from.length)}'] = _custom.remove(k)!;
        customChanged = true;
      }
    }
    if (customChanged) _saveCustom();
    _commit([
      for (final t in tracks)
        t.path.startsWith('$from/')
            ? Track(
                path: '$to${t.path.substring(from.length)}',
                title: t.title,
                artist: t.artist,
                album: t.album,
                durationMs: t.durationMs,
                size: t.size,
                modified: t.modified,
                cover: t.cover,
              )
            : t,
    ]);
  }

  /// Adds every song inside [dir] (e.g. a folder that was just copied).
  Future<void> addFolder(String dir) async {
    final paths = <String>[];
    await _walk(Directory(dir), paths);
    await refreshFiles([for (final p in paths) (p, null)]);
  }

  /// Forgets every song inside [dir] (the folder was deleted).
  void removeFolder(String dir) =>
      removePaths([for (final t in tracks) if (t.path.startsWith('$dir/')) t.path]);

  Future<void> _walk(Directory dir, List<String> out) async {
    try {
      await for (final e in dir.list(followLinks: false)) {
        final name = baseName(e.path);
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          if (isAppDataDir(e.path)) continue;
          if (name.toLowerCase().contains('whatsapp')) continue;
          await _walk(e, out);
        } else if (e is File && isAudio(e.path)) {
          out.add(e.path);
        }
      }
    } catch (_) {}
  }

  Track _readTrack(File file, int size, int modified) {
    var title = titleOf(file.path);
    var artist = '';
    var album = '';
    var dur = 0;
    String? cover;
    try {
      final m = meta.readMetadata(file, getImage: true);
      final t = m.title?.trim() ?? '';
      if (t.isNotEmpty) title = t;
      artist = m.artist?.trim() ?? '';
      album = m.album?.trim() ?? '';
      dur = m.duration?.inMilliseconds ?? 0;
      // The metadata package mis-decodes some text (e.g. big-endian UTF-16
      // and Arabic Windows-1256), so read MP3 text tags ourselves.
      final own = file.path.toLowerCase().endsWith('.mp3') ? readTagText(file) : null;
      if (own != null) {
        if (own.title != null) title = own.title!;
        if (own.artist != null) artist = own.artist!;
        if (own.album != null) album = own.album!;
      }
      if (m.pictures.isNotEmpty) {
        final seed = album.isNotEmpty ? '$artist|$album' : file.path;
        final key = seed.hashCode.toUnsigned(32).toRadixString(16);
        final cf = File('${_dir.path}/covers/$key.jpg');
        if (!cf.existsSync()) cf.writeAsBytesSync(m.pictures.first.bytes);
        cover = cf.path;
      }
    } catch (_) {}
    cover = _custom[file.path] ?? cover;
    // Never show garbage: fall back to the file name.
    final name = baseName(file.path);
    if (looksGarbled(title, name)) title = titleOf(file.path);
    if (looksGarbled(artist, name)) artist = '';
    if (looksGarbled(album, name)) album = '';
    return Track(
      path: file.path,
      title: title,
      artist: artist,
      album: album,
      durationMs: dur,
      size: size,
      modified: modified,
      cover: cover,
    );
  }
}

final MusicLibrary musicLibrary = MusicLibrary();

/// True after the user closes the mini player with its X; playing
/// something again shows it.
final ValueNotifier<bool> miniPlayerClosed = ValueNotifier(false);

/// Returning from another media tab reveals the existing source without
/// loading it again, moving its position, or starting playback.
void revealMiniPlayerForMusic() {
  if (player.sequenceState?.currentSource?.tag is MediaItem) {
    miniPlayerClosed.value = false;
  }
}

/// Stops the music and hides the mini player and the notification.
Future<void> closePlayer() async {
  miniPlayerClosed.value = true;
  await player.stop();
}

Future<void> playQueue(List<Track> list, int index) async {
  miniPlayerClosed.value = false;
  final source = ConcatenatingAudioSource(children: [
    for (final t in list) AudioSource.file(t.path, tag: t.toMediaItem()),
  ]);
  await player.setAudioSource(source, initialIndex: index);
  player.play();
}

class Cover extends StatelessWidget {
  final String? path;
  final double size;
  final double radius;
  const Cover({super.key, this.path, this.size = 48, this.radius = 8});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: size,
      height: size,
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.music_note,
          size: size * 0.5, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: path == null
          ? placeholder
          : Image.file(
              File(path!),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * 3).round(),
              errorBuilder: (_, __, ___) => placeholder,
            ),
    );
  }
}
