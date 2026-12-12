import 'dart:io';

const storageCategories = [
  'Video',
  'Audio',
  'Images',
  'Documents',
  'Archives',
  'Apps',
  'Other'
];
const _extensions = {
  'Video': 'mp4 mkv avi mov webm 3gp flv ts m4v wmv mpg mpeg m2ts hevc',
  'Audio': 'mp3 m4a aac flac wav ogg opus wma amr aiff alac m4b',
  'Images': 'jpg jpeg png webp gif bmp heic heif avif tif tiff svg dng',
  'Documents':
      'pdf doc docx odt rtf xls xlsx ods csv ppt pptx odp txt md json xml log html srt epub',
  'Archives': 'zip rar 7z tar gz tgz bz2 xz tbz txz zst',
  'Apps': 'apk apks xapk apkm aab',
};
final _categoryOf = {
  for (final e in _extensions.entries)
    for (final ext in e.value.split(' ')) ext: e.key
};

String storageCategory(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0
      ? _categoryOf[name.substring(dot + 1).toLowerCase()] ?? 'Other'
      : 'Other';
}

typedef StorageItem = ({String path, int bytes, bool folder});
typedef StorageScan = ({
  Map<String, int> categories,
  List<StorageItem> files,
  List<StorageItem> folders,
  int skipped,
  int fileCount,
  int timestamp
});

/// Run on a worker isolate. Keep only the biggest entries, not a list of every
/// file. Folder totals include descendants; the breakdown counts each file once.
StorageScan scanStorage(String root, {int limit = 30}) {
  final categories = {for (final c in storageCategories) c: 0};
  final files = <StorageItem>[];
  final folders = <StorageItem>[];
  var skipped = 0;
  var fileCount = 0;
  void top(List<StorageItem> list, StorageItem item) {
    if (limit <= 0 || item.bytes <= 0) return;
    if (list.length == limit && item.bytes < list.last.bytes) return;
    final at = list.indexWhere((e) =>
        item.bytes > e.bytes ||
        (item.bytes == e.bytes && item.path.compareTo(e.path) < 0));
    if (at < 0) {
      if (list.length < limit) list.add(item);
    } else {
      list.insert(at, item);
      if (list.length > limit) list.removeLast();
    }
  }

  int walk(Directory directory) {
    List<FileSystemEntity> entries;
    try {
      entries = directory.listSync(followLinks: false);
    } on FileSystemException {
      if (directory.path == root) rethrow;
      skipped++;
      return 0;
    }
    var total = 0;
    for (final entity in entries) {
      if (entity is Directory) {
        final bytes = walk(entity);
        top(folders, (path: entity.path, bytes: bytes, folder: true));
        total += bytes;
      } else if (entity is File) {
        try {
          final stat = entity.statSync();
          if (stat.type != FileSystemEntityType.file) {
            skipped++;
            continue;
          }
          final name = entity.path
              .substring(entity.path.lastIndexOf(Platform.pathSeparator) + 1);
          final category = storageCategory(name);
          categories[category] = categories[category]! + stat.size;
          fileCount++;
          total += stat.size;
          top(files, (path: entity.path, bytes: stat.size, folder: false));
        } on FileSystemException {
          skipped++;
        }
      } else {
        skipped++;
      }
    }
    return total;
  }

  walk(Directory(root));
  return (
    categories: categories,
    files: files,
    folders: folders,
    skipped: skipped,
    fileCount: fileCount,
    timestamp: DateTime.now().millisecondsSinceEpoch
  );
}
