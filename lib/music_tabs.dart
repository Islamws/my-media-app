import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

/// One section of the Music screen. The user picks which ones appear from the
/// ⋮ menu in the top bar; one alone means no tab bar at all.
enum MusicTab { songs, albums, artists, playlists, folders }

extension MusicTabInfo on MusicTab {
  String get label => switch (this) {
        MusicTab.songs => 'Songs',
        MusicTab.albums => 'Albums',
        MusicTab.artists => 'Artists',
        MusicTab.playlists => 'Playlists',
        MusicTab.folders => 'Folders',
      };

  IconData get icon => switch (this) {
        MusicTab.songs => Icons.music_note_outlined,
        MusicTab.albums => Icons.album_outlined,
        MusicTab.artists => Icons.person_outline,
        MusicTab.playlists => Icons.queue_music,
        MusicTab.folders => Icons.folder_outlined,
      };
}

/// Which Music tabs are on, and which one is showing. Saved on the phone.
///
/// Starts as Folders only, so the Music screen opens exactly as it always
/// has: no tab bar, just the folders.
class MusicTabs extends ChangeNotifier {
  static const MusicTab fallback = MusicTab.folders;

  final Set<MusicTab> _on = {fallback};
  MusicTab _current = fallback;
  File? _file;
  bool _loaded = false;

  /// The tabs to show, in the fixed order of [MusicTab].
  List<MusicTab> get enabled =>
      [for (final t in MusicTab.values) if (_on.contains(t)) t];

  bool isOn(MusicTab t) => _on.contains(t);

  /// A tab bar only earns its space when there is more than one tab.
  bool get showsBar => enabled.length > 1;

  MusicTab get current => _on.contains(_current) ? _current : enabled.first;

  /// Shows [t]. Does nothing when it is not one of the chosen tabs.
  void select(MusicTab t) {
    if (!_on.contains(t) || _current == t) return;
    _current = t;
    _save();
    notifyListeners();
  }

  /// Turns a tab on or off. The last one stays on: the screen always shows
  /// something.
  void toggle(MusicTab t) {
    if (_on.contains(t)) {
      if (_on.length == 1) return;
      _on.remove(t);
    } else {
      _on.add(t);
    }
    _current = current;
    _save();
    notifyListeners();
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/music_tabs.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        final saved = [
          for (final x in (j['on'] as List? ?? const []))
            MusicTab.values.byName(x as String)
        ];
        if (saved.isNotEmpty) {
          _on
            ..clear()
            ..addAll(saved);
        }
        final cur = j['current'] as String?;
        if (cur != null) _current = MusicTab.values.byName(cur);
      }
    } catch (_) {}
    notifyListeners();
  }

  void _save() {
    try {
      _file?.writeAsString(jsonEncode({
        'on': [for (final t in enabled) t.name],
        'current': _current.name,
      }));
    } catch (_) {}
  }
}

final MusicTabs musicTabs = MusicTabs();

/// What is open inside a Music tab: an album, an artist or a playlist.
/// Null everywhere means the tab shows its list.
class MusicDetail extends ChangeNotifier {
  MusicTab? owner;
  String? album;
  String? artist;
  String? playlist;

  bool get isOpen => album != null || artist != null || playlist != null;

  bool showsIn(MusicTab tab) => isOpen && owner == tab;

  void openAlbum(String name) => _open(MusicTab.albums, album: name);
  void openArtist(String name) => _open(MusicTab.artists, artist: name);
  void openPlaylist(String name) => _open(MusicTab.playlists, playlist: name);

  void _open(MusicTab tab,
      {String? album, String? artist, String? playlist}) {
    owner = tab;
    this.album = album;
    this.artist = artist;
    this.playlist = playlist;
    notifyListeners();
  }

  void close() {
    if (!isOpen) return;
    owner = null;
    album = null;
    artist = null;
    playlist = null;
    notifyListeners();
  }
}

final MusicDetail musicDetail = MusicDetail();

/// The bar with the chosen tabs. Only built when two or more are on.
class MusicTabBar extends StatelessWidget {
  const MusicTabBar({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: musicTabs,
      builder: (context, _) {
        final tabs = musicTabs.enabled;
        final cur = musicTabs.current;
        return SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final t in tabs)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _TabChip(
                    label: t.label,
                    selected: t == cur,
                    onTap: () => musicTabs.select(t),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _TabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.16)
            : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected
                ? Colors.transparent
                : scheme.onSurface.withValues(alpha: 0.12),
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? scheme.primary
                    : scheme.onSurface.withValues(alpha: 0.82),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The ⋮ sheet: which tabs show inside Music.
void showMusicTabsSheet(BuildContext context) {
  showGlassSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) => ListenableBuilder(
      listenable: musicTabs,
      builder: (ctx, _) {
        final t = Theme.of(ctx).textTheme;
        final only = musicTabs.enabled.length == 1;
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text(tr('Music tabs'), style: t.titleLarge),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(tr('Pick what shows inside Music. With one tab only, the bar '
                    'stays hidden and the screen looks as it does now.'),
                    style: t.bodySmall,
                  ),
                ),
                for (final tab in MusicTab.values)
                  CheckboxListTile(
                    value: musicTabs.isOn(tab),
                    // The last one stays on: the screen always shows something.
                    onChanged: only && musicTabs.isOn(tab)
                        ? null
                        : (_) => musicTabs.toggle(tab),
                    secondary: Icon(tab.icon),
                    title: Text(tr(tab.label)),
                    subtitle: only && musicTabs.isOn(tab)
                        ? Text(tr('At least one tab stays on'))
                        : null,
                    controlAffinity: ListTileControlAffinity.trailing,
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    ),
  );
}
