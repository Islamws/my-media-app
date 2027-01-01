import 'package:flutter/material.dart';

import 'app_language.dart' show tr;
import 'app_look.dart';
import 'diagnostics.dart';
import 'library.dart';
import 'music_page.dart' show showMusicViewSettings;
import 'music_tabs.dart';

/// One line of Settings: a coloured sign, a name, what is inside, an arrow.
class SettingsEntry {
  final IconData icon;
  final Color color;
  final String title;
  final String detail;
  final void Function(BuildContext) open;

  /// Opens something on the same screen (a sheet) rather than a page, so no
  /// arrow is drawn.
  final bool action;
  const SettingsEntry(this.icon, this.color, this.title, this.detail, this.open,
      {this.action = false});
}

class SettingsGroup {
  final String title;
  final List<SettingsEntry> entries;
  const SettingsGroup(this.title, this.entries);
}

/// The groups of Settings, in order. Each part of the app gets its own group.
List<SettingsGroup> settingsGroups() => [
      SettingsGroup('Music', [
        SettingsEntry(Icons.tab_rounded, const Color(0xFF7B66F5), 'Tabs',
            'Which tabs show, and their order', showMusicTabsSheet),
        SettingsEntry(Icons.palette_outlined, const Color(0xFFE45BB5), 'Appearance',
            'Theme, colour, glass, background', openAppearance),
        SettingsEntry(Icons.tune_rounded, const Color(0xFF4C8DFF), 'View',
            'Sort, list or grid, what each song shows', showMusicViewSettings),
        SettingsEntry(Icons.refresh_rounded, const Color(0xFF22B8A7), 'Rescan',
            'Look for new songs on the phone', (context) {
          musicLibrary.scan();
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(persist: false, content: Text(tr('Looking for new songs…'))));
        }, action: true),
      ]),
    ];

Future<void> openSettings(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage()));

/// Settings, laid out like Prism's: a search field, then rounded groups of
/// lines, each with a coloured sign, a name, what is inside and an arrow.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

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
      for (final g in settingsGroups()) (g, g.entries.where((e) => hit(g, e)).toList()),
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
            _Card(entries: entries),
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
  const _Card({required this.entries});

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
              onTap: () => entries[i].open(context),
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
