import 'dart:io';

import 'package:flutter/material.dart';

import 'about_page.dart';
import 'app_language.dart' show tr;
import 'app_look.dart';
import 'backup.dart';
import 'diagnostics.dart';
import 'drive_access.dart' show showDriveSpeedTest;
import 'send_page.dart' show openSendPage;
import 'storage_analyzer_page.dart';
import 'storage_roots.dart';
import 'file_manager_page.dart' show FmPrefs, showFilesLookPicker, filesLookStore;
import 'glass_sheet.dart';
import 'language_picker.dart';
import 'library.dart';
import 'media_view.dart';
import 'music_page.dart' show showMusicViewSettings;
import 'music_tabs.dart';
import 'photos_model.dart';
import 'photos_page.dart' show photoView, photosShowHidden, TrashPage;
import 'favourites.dart' show FavKind;
import 'favourites_page.dart' show openFavourites;
import 'private_files.dart' show openPrivateFolder;
import 'sort_order.dart';
import 'similar_photos.dart' show SimilarPhotosPage;
import 'sort_sheet.dart';
import 'video_page.dart' show videoView, videoLibrary, openVideoLink;
import 'editor/editor_home.dart' show openVideoEditor;

/// One line of Settings: a coloured sign, a name, what is inside, an arrow.
class SettingsEntry {
  final IconData icon;
  final Color color;
  final String title;
  final String detail;
  final Future<void> Function(BuildContext) open;

  /// What it is set to now, shown at the end of the line ("On", "Arabic").
  final String Function()? value;

  /// Does its work on the spot rather than opening something, so no arrow.
  final bool action;
  const SettingsEntry(this.icon, this.color, this.title, this.detail, this.open,
      {this.value, this.action = false});
}

class SettingsGroup {
  final String title;
  final List<SettingsEntry> entries;
  const SettingsGroup(this.title, this.entries);
}

const _violet = Color(0xFF7B66F5);
const _blue = Color(0xFF4C8DFF);
const _teal = Color(0xFF22B8A7);
const _amber = Color(0xFFF2A93B);
const _red = Color(0xFFF0605D);
const _pink = Color(0xFFE45BB5);
const _green = Color(0xFF5DBB63);
const _grey = Color(0xFF8E8E99);

void _say(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(persist: false, content: Text(tr(text))));
}

Future<void> _now(void Function() job) async => job();

Future<void> _backup(BuildContext context) async {
  try {
    final file = await exportBackup();
    if (!context.mounted) return;
    final name = file.path.substring(file.path.lastIndexOf('/') + 1);
    final folder = file.parent.path.substring(file.parent.path.lastIndexOf('/') + 1);
    _say(context, 'Backup saved to $folder/$name');
  } catch (e) {
    if (context.mounted) _say(context, "Couldn't write the backup: $e");
  }
}

String _dateText(DateTime d) =>
    '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

Future<void> _restore(BuildContext context) async {
  List<BackupFile> backups;
  try {
    backups = await findBackups();
  } catch (_) {
    backups = const [];
  }
  if (!context.mounted) return;
  if (backups.isEmpty) {
    _say(context, 'No backup files found. Backups are saved in the Download folder.');
    return;
  }
  final picked = await showGlassSheet<BackupFile>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(tr('Restore from a backup')),
            subtitle: Text(tr('Playlists and favourites are merged with what is on the phone. '
                'Everything else is replaced.')),
          ),
          for (final backup in backups.take(20))
            ListTile(
              leading: const Icon(Icons.settings_backup_restore),
              title: Text(backup.name),
              subtitle: Text(backup.error ??
                  '${backup.playlists} playlists · ${backup.stars} favourites · ${_dateText(backup.modified)}'),
              enabled: backup.error == null,
              onTap: () => Navigator.of(sheet).pop(backup),
            ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  final result = await importBackup(File(picked.path));
  if (!context.mounted) return;
  if (result.error != null) {
    _say(context, result.error!);
    return;
  }
  final parts = [
    if (result.playlists > 0) '${result.playlists} new playlists',
    if (result.stars > 0) '${result.stars} new favourites',
  ];
  _say(
      context,
      parts.isEmpty
          ? 'Restored. Everything was already on the phone.'
          : 'Restored ${parts.join(' and ')}. Reopen the app to see the restored look settings.');
}

/// The groups of Settings, in order: what is the same everywhere first, then
/// each part of the app.
/// What only the Files screen can do, for the folder it has open: handed in
/// when Settings is opened from there.
class FilesHere {
  final Future<void> Function() view;
  final Future<void> Function() newFolder;
  final Future<void> Function() analyzer;
  const FilesHere({required this.view, required this.newFolder, required this.analyzer});
}

List<SettingsGroup> settingsGroups({FilesHere? files}) => [
      SettingsGroup('General', [
        SettingsEntry(Icons.palette_outlined, _pink, 'Appearance',
            'Theme, colour, glass, background', (c) async => openAppearance(c)),
        SettingsEntry(Icons.translate_rounded, _blue, 'Language', 'The words in the app',
            (c) async => showLanguagePicker(c),
            value: languageChoiceLabel),
        SettingsEntry(Icons.refresh_rounded, _teal, 'Rescan',
            'Look for new songs, photos and videos on the phone',
            (c) => _now(() {
                  musicLibrary.scan();
                  photoLibrary.scan();
                  videoLibrary.scan();
                  _say(c, 'Looking for new songs, photos and videos…');
                }),
            action: true),
      ]),
      SettingsGroup('Music', [
        SettingsEntry(Icons.tab_rounded, _violet, 'Tabs', 'Which tabs show, and their order',
            (c) async => showMusicTabsSheet(c)),
        SettingsEntry(Icons.tune_rounded, _blue, 'View', 'Sort, list or grid, what each song shows',
            (c) async => showMusicViewSettings(c)),
      ]),
      SettingsGroup('Photos', [
        SettingsEntry(Icons.tune_rounded, _amber, 'View', 'List or grid, icon size, order',
            (c) async => showMediaViewSettings(c, photoView),
            value: () =>
                '${photoView.layout == MediaLayout.grid ? tr('Grid') : tr('List')} · ${(photoView.size * 100).round()}%'),
        SettingsEntry(Icons.sort_rounded, _blue, 'Sort', 'The order of the albums', (c) async {
          final picked = await showSortSheet(c, current: SortPrefs.of('photosAlbums'), options: const [
            SortOrder.nameNatural,
            SortOrder.newest,
            SortOrder.oldest,
            SortOrder.largest,
            SortOrder.smallest,
          ]);
          if (picked != null) await SortPrefs.set('photosAlbums', picked);
        }, value: () => tr(sortLabel(SortPrefs.of('photosAlbums')))),
        SettingsEntry(Icons.burst_mode_outlined, _pink, 'Similar photos',
            'Near copies you can clear away', (c) =>
                Navigator.of(c).push(MaterialPageRoute(builder: (_) => const SimilarPhotosPage()))),
        SettingsEntry(Icons.delete_sweep_outlined, _red, 'Bin', 'Deleted photos, kept for a while',
            (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const TrashPage()))),
        SettingsEntry(Icons.visibility_outlined, _teal, 'Show', 'Hidden albums on the Photos page',
            (c) => _now(() => photosShowHidden.value = !photosShowHidden.value),
            value: () => photosShowHidden.value ? tr('On') : tr('Off'), action: true),
        SettingsEntry(Icons.star_border_rounded, _amber, 'Favorites', 'The photos you starred',
            (c) => openFavourites(c, kind: FavKind.photo)),
        SettingsEntry(Icons.lock_outline_rounded, _violet, 'Private', 'Pictures behind your fingerprint',
            (c) => openPrivateFolder(c, photosOnly: true)),
      ]),
      SettingsGroup('Video', [
        SettingsEntry(Icons.tune_rounded, _red, 'View', 'List or grid, icon size, order',
            (c) async => showMediaViewSettings(c, videoView),
            value: () => videoView.layout == MediaLayout.grid ? tr('Grid') : tr('List')),
        SettingsEntry(Icons.link_rounded, _blue, 'Play from a link', 'A video from a web address',
            (c) => openVideoLink(c)),
        SettingsEntry(Icons.movie_edit, _violet, 'Editor', 'Cut, join and change videos',
            (c) async => openVideoEditor(c)),
      ]),
      if (files != null)
        SettingsGroup('This folder', [
          SettingsEntry(Icons.create_new_folder_outlined, _teal, 'New',
              'A new folder in the one that is open', (c) => files.newFolder()),
          SettingsEntry(Icons.grid_view_rounded, _blue, 'View', 'List or grid, icon size',
              (c) => files.view()),
        ]),
      SettingsGroup('Files', [
        SettingsEntry(Icons.speed_rounded, _amber, 'Test drive speed',
            'How fast a USB drive really writes', (c) => showDriveSpeedTest(c, sdRoots)),
        SettingsEntry(Icons.wifi_tethering_rounded, _teal, 'Mediora Send',
            'Files to and from phones and computers nearby', (c) => openSendPage(c)),
        SettingsEntry(Icons.sort_rounded, _blue, 'Sort', 'The order of files and folders',
            (c) async {
          final picked = await showSortSheet(c, current: SortPrefs.of('files'), options: const [
            SortOrder.nameNatural,
            SortOrder.newest,
            SortOrder.oldest,
            SortOrder.largest,
            SortOrder.smallest,
            SortOrder.type,
          ]);
          if (picked != null) await SortPrefs.set('files', picked);
        }, value: () => tr(sortLabel(SortPrefs.of('files')))),
        SettingsEntry(Icons.delete_sweep_outlined, _red, 'Bin', 'Deleted files, kept for a while',
            (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const TrashPage()))),
        SettingsEntry(Icons.visibility_outlined, _teal, 'Show', 'Hidden files and folders',
            (c) => _now(() {
                  FmPrefs.showHidden = !FmPrefs.showHidden;
                  FmPrefs.save();
                }),
            value: () => FmPrefs.showHidden ? tr('On') : tr('Off'), action: true),
        SettingsEntry(Icons.star_border_rounded, _amber, 'Favorites', 'Everything you starred',
            (c) => openFavourites(c)),
        SettingsEntry(Icons.storage_rounded, _violet, 'Analyzer', 'What takes space on the phone',
            (c) async {
          if (files != null) return files.analyzer();
          final roots = await findStorageRoots();
          if (roots.isEmpty || !c.mounted) return;
          await Navigator.of(c).push(MaterialPageRoute(
              builder: (_) => StorageAnalyzerPage(roots: roots, initialRoot: roots.first)));
        }),
        SettingsEntry(Icons.lock_outline_rounded, _pink, 'Private', 'Files behind your fingerprint',
            (c) => openPrivateFolder(c)),
        SettingsEntry(Icons.dashboard_customize_outlined, _violet, 'Files look',
            'How folders and files are drawn', showFilesLookPicker,
            value: () => tr(filesLookStore.look.label)),
        SettingsEntry(Icons.bug_report_outlined, _grey, 'Report button',
            'A button in the top bar to send a problem report', (c) async {
          FmPrefs.reportButton = !FmPrefs.reportButton;
          FmPrefs.save();
          await saveReportPref(FmPrefs.reportButton);
        }, value: () => FmPrefs.reportButton ? tr('On') : tr('Off'), action: true),
      ]),
      SettingsGroup('Data & help', [
        SettingsEntry(Icons.save_alt_rounded, _green, 'Backup',
            'Playlists, favourites and settings to a file', _backup,
            action: true),
        SettingsEntry(Icons.settings_backup_restore_rounded, _amber, 'Restore',
            'From a backup file in Download', _restore),
        SettingsEntry(Icons.info_outline_rounded, _blue, 'About', 'Version, updates, thanks',
            (c) async => openAbout(c)),
      ]),
    ];

Future<void> openSettings(BuildContext context, {FilesHere? files}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsPage(files: files)));

/// Settings, laid out like Prism's: a search field, then rounded groups of
/// lines, each with a coloured sign, a name, what is inside and an arrow.
class SettingsPage extends StatefulWidget {
  /// Set when opened from Files: the open folder's own lines show too.
  final FilesHere? files;
  const SettingsPage({super.key, this.files});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final q = _query.trim().toLowerCase();
    bool hit(SettingsGroup g, SettingsEntry e) =>
        q.isEmpty ||
        [g.title, e.title, e.detail]
            .any((s) => s.toLowerCase().contains(q) || tr(s).toLowerCase().contains(q));
    final groups = [
      for (final g in settingsGroups(files: widget.files)) (g, g.entries.where((e) => hit(g, e)).toList()),
    ].where((x) => x.$2.isNotEmpty).toList();
    return Scaffold(
      appBar: AppBar(
        title:
            Text(tr('Settings'), style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        actions: const [ReportAction()],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: tr('Search settings'),
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: scheme.outlineVariant),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: scheme.outlineVariant),
              ),
            ),
          ),
          for (final (g, entries) in groups) ...[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(6, 22, 6, 8),
              child: Text(tr(g.title),
                  style: text.titleSmall
                      ?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w700)),
            ),
            _Card(entries: entries, onChanged: () => setState(() {})),
          ],
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Text(tr('Nothing matches'),
                  textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final List<SettingsEntry> entries;
  final VoidCallback onChanged;
  const _Card({required this.entries, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0)
              Divider(
                  height: 1,
                  indent: 76,
                  endIndent: 16,
                  color: scheme.outlineVariant.withValues(alpha: 0.5)),
            InkWell(
              onTap: () async {
                await entries[i].open(context);
                onChanged();
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: entries[i].color.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(entries[i].icon, color: entries[i].color, size: 24),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr(entries[i].title),
                          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(tr(entries[i].detail),
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ]),
                  ),
                  if (entries[i].value != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8),
                      child: Text(entries[i].value!(),
                          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ),
                  if (!entries[i].action)
                    Icon(Icons.chevron_right, color: scheme.onSurfaceVariant)
                  else
                    const SizedBox(width: 24),
                ]),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
