import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'home_widget.dart';
import 'library.dart';

/// One thing the user played lately, with enough to open it again.
class RecentMedia {
  final String kind; // song, video, file
  final String title;
  final String subtitle;
  final String path;

  const RecentMedia(this.kind, this.title, this.subtitle, this.path);

  Map<String, dynamic> toJson() =>
      {'kind': kind, 'title': title, 'subtitle': subtitle, 'path': path};

  factory RecentMedia.fromJson(Map j) => RecentMedia(
        (j['kind'] ?? 'file') as String,
        (j['title'] ?? '') as String,
        (j['subtitle'] ?? '') as String,
        (j['path'] ?? '') as String,
      );
}

/// The last few things played, kept on the phone so the home-screen widget
/// still has something to show after the app is closed.
class RecentMediaStore extends ChangeNotifier {
  static const maxItems = 6;
  final List<RecentMedia> items = [];
  File? _file;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/recent_media.json');
      if (await _file!.exists()) {
        final list = jsonDecode(await _file!.readAsString()) as List;
        items
          ..clear()
          ..addAll([for (final j in list) RecentMedia.fromJson(j as Map)]);
      }
    } catch (_) {}
    notifyListeners();
    pushHomeWidget(items);
  }

  Future<void> note(RecentMedia item) async {
    if (item.path.isEmpty || item.title.isEmpty) return;
    if (item.path.startsWith('http')) return; // a stream has nothing to reopen
    await load();
    items.removeWhere((e) => e.path == item.path);
    items.insert(0, item);
    if (items.length > maxItems) items.removeRange(maxItems, items.length);
    notifyListeners();
    _save();
    pushHomeWidget(items);
  }

  void _save() {
    try {
      _file?.writeAsString(jsonEncode([for (final e in items) e.toJson()]));
    } catch (_) {}
  }
}

final recentMedia = RecentMediaStore();

/// Opens the item the user tapped in the widget: a song starts playing, a
/// video or a file opens in the phone's own app for it.
Future<void> openRecentMedia(BuildContext context, String path) async {
  if (path.isEmpty) return;
  await recentMedia.load();
  RecentMedia? match;
  for (final item in recentMedia.items) {
    if (item.path == path) match = item;
  }
  if (match?.kind == 'song') {
    await musicLibrary.load();
    for (final track in musicLibrary.tracks) {
      if (track.path == path) {
        await playQueue([track], 0);
        return;
      }
    }
  }
  final result = await OpenFilex.open(path);
  if (!context.mounted) return;
  if (result.type != ResultType.done) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(result.type == ResultType.noAppToOpen
              ? 'No app on this phone can open this file'
              : "Couldn't open: ${result.message}")));
  }
}
