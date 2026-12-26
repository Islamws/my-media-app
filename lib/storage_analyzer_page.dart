import 'diagnostics.dart';
import 'duplicates_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'storage_ring.dart';
import 'storage_scan.dart';
import 'app_language.dart' show tr;

const _channel = MethodChannel('allinone/storage-info');
final _scans = <String, StorageScan>{};
final _pending = <String, Future<StorageScan>>{};
StorageScan _runScan(String root) => scanStorage(root);

class StorageAnalyzerPage extends StatefulWidget {
  final List<String> roots;
  final String initialRoot;
  const StorageAnalyzerPage(
      {super.key, required this.roots, required this.initialRoot});

  @override
  State<StorageAnalyzerPage> createState() => _StorageAnalyzerPageState();
}

class _StorageAnalyzerPageState extends State<StorageAnalyzerPage> {
  late String _root = widget.initialRoot;
  StorageScan? _scan;
  (int, int)? _space;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;
  int _section = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool rescan = false}) async {
    final request = ++_request;
    final root = _root;
    final old = _scans[root];
    setState(() {
      _scan = old;
      _space = null;
      _loading = rescan || old == null;
      _failed = false;
    });
    _readSpace(root, request);
    if (!rescan && old != null) return;
    try {
      final result = await _pending.putIfAbsent(root, () async {
        try {
          final data =
              await compute(_runScan, root, debugLabel: 'storage analysis');
          _scans[root] = data;
          return data;
        } finally {
          _pending.remove(root);
        }
      });
      if (mounted && request == _request) setState(() => _scan = result);
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _readSpace(String root, int request) async {
    try {
      final value =
          await _channel.invokeListMethod<int>('space', {'root': root});
      if (value != null &&
          value.length == 2 &&
          mounted &&
          request == _request) {
        setState(() => _space = (value[0], value[1]));
      }
    } on PlatformException {
      /* Keep scanned file totals visible. */
    } on MissingPluginException {/* Android provides storage capacity. */}
  }

  String _label(String path) => path == '/storage/emulated/0'
      ? 'Internal storage'
      : 'SD / USB (${_name(path)})';
  String _name(String path) => path.substring(path.lastIndexOf('/') + 1);
  String _size(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = 0;
    double n = bytes.toDouble();
    while (n >= 1024 && i < units.length - 1) {
      i++;
      n /= 1024;
    }
    return '${n.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
  }

  String _scanTime(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    final now = DateTime.now();
    final hm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return 'Scanned today $hm';
    }
    return 'Scanned ${t.toString().substring(0, 10)} $hm';
  }

  IconData _iconFor(StorageItem entry) {
    if (entry.folder) return Icons.folder_outlined;
    return switch (storageCategory(_name(entry.path))) {
      'Video' => Icons.movie_outlined,
      'Audio' => Icons.music_note_outlined,
      'Images' => Icons.image_outlined,
      'Documents' => Icons.description_outlined,
      'Archives' => Icons.inventory_2_outlined,
      'Apps' => Icons.android,
      _ => Icons.insert_drive_file_outlined,
    };
  }

  Color _colorFor(StorageItem entry) => entry.folder
      ? const Color(0xFFA08CFF)
      : storageColors[storageCategory(_name(entry.path))] ?? systemColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final space = _space;
    final scan = _scan;
    final shown = scan == null
        ? const <StorageItem>[]
        : _section == 0
            ? scan.files
            : scan.folders;
    final counted = scan?.categories.values.fold(0, (a, b) => a + b) ?? 0;
    final used = space == null ? 0 : (space.$1 - space.$2).clamp(0, space.$1);
    final pieces = scan == null
        ? const <RingPiece>[]
        : ringPieces(
            categories: scan.categories,
            order: storageCategories,
            total: space?.$1,
            used: space == null ? null : used);
    final system =
        space == null ? 0 : systemBytes(used: used, counted: counted);
    final largest = shown.isEmpty ? 1 : shown.first.bytes;
    final muted = scheme.onSurfaceVariant;
    final tiles = scan == null
        ? const <({String name, String size, String share, Color color})>[]
        : [
            for (final c in storageCategories)
              (
                name: c == 'Apps' ? 'Apps (installers)' : c,
                size: _size(scan.categories[c]!),
                share: sharePercent(scan.categories[c]!, counted),
                color: storageColors[c]!,
              ),
            if (system > 0)
              (
                name: systemLabel,
                size: _size(system),
                share: 'not in files',
                color: systemColor,
              ),
          ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Storage')), actions: [
        const ReportAction(),
        IconButton(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => DuplicatesPage(root: _root))),
            icon: const Icon(Icons.content_copy_outlined),
            tooltip: tr('Find duplicate files')),
        IconButton(
            onPressed: _loading ? null : () => _load(rescan: true),
            icon: const Icon(Icons.refresh),
            tooltip: tr('Rescan storage')),
      ]),
      body: SafeArea(
          child: CustomScrollView(slivers: [
        SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            sliver: SliverList.list(children: [
              if (widget.roots.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String>(
                    initialValue: _root,
                    decoration: InputDecoration(labelText: tr('Storage')),
                    items: [
                      for (final root in widget.roots)
                        DropdownMenuItem(
                            value: root, child: Text(_label(root)))
                    ],
                    onChanged: (root) {
                      if (root != null && root != _root) {
                        _root = root;
                        _section = 0;
                        _load();
                      }
                    },
                  ),
                ),
              // The ring: each type's share of the whole volume, the
              // system's part in grey, and free space in the middle.
              Center(
                child: SizedBox(
                  width: 248,
                  height: 248,
                  child: CustomPaint(
                    painter: StorageRingPainter(
                        pieces: pieces,
                        track: scheme.surfaceContainerHighest),
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(space == null ? 'Files' : 'Free',
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: muted)),
                        Text(
                            space == null
                                ? _size(counted)
                                : _size(space.$2),
                            style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: -1)),
                        Text(
                            space == null
                                ? (widget.roots.length > 1
                                    ? _label(_root)
                                    : 'Capacity unavailable')
                                : 'of ${_size(space.$1)}',
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: muted)),
                      ]),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                [
                  if (space != null) '${_size(used)} used',
                  if (scan != null) _scanTime(scan.timestamp),
                  if (scan == null && _loading) 'Scanning files…',
                ].join('  ·  '),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
              if (_loading)
                const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator()),
              if (_failed)
                Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(tr('Could not scan this storage. Check access and tap Rescan.'),
                        textAlign: TextAlign.center)),
              if (scan != null) ...[
                const SizedBox(height: 22),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.6,
                  children: [
                    for (final t in tiles)
                      _CategoryTile(
                          name: t.name,
                          size: t.size,
                          share: t.share,
                          color: t.color),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                    'Your files add up to ${_size(counted)} in ${scan.fileCount} files.'
                    '${system > 0 ? ' Android and app data take the other ${_size(system)}.' : ''}'
                    '${scan.skipped > 0 ? ' ${scan.skipped} unreadable or linked entries skipped.' : ''}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => DuplicatesPage(root: _root))),
                    icon: const Icon(Icons.content_copy_outlined),
                    label: Text(tr('Find duplicate files'))),
                const SizedBox(height: 22),
                SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 0, label: Text(tr('Largest files'))),
                      ButtonSegment(value: 1, label: Text(tr('Largest folders'))),
                    ],
                    selected: {
                      _section
                    },
                    onSelectionChanged: (selection) =>
                        setState(() => _section = selection.first)),
                if (_section == 1)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(tr('Folder sizes include their subfolders.'),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: muted))),
                if (shown.isEmpty)
                  Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(tr('Nothing to show from this scan.'))),
                const SizedBox(height: 6),
              ],
            ])),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverList.builder(
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final entry = shown[i];
                final color = _colorFor(entry);
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.pop(context, entry),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Row(children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12)),
                        child: Icon(_iconFor(entry), color: color, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_name(entry.path),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyLarge
                                      ?.copyWith(fontWeight: FontWeight.w500)),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: largest > 0
                                      ? entry.bytes / largest
                                      : 0,
                                  minHeight: 4,
                                  color: color,
                                  backgroundColor:
                                      scheme.surfaceContainerHighest,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(entry.path.substring(_root.length + 1),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(color: muted)),
                            ]),
                      ),
                      const SizedBox(width: 12),
                      Text(_size(entry.bytes),
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                    ]),
                  ),
                );
              }),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ])),
    );
  }
}

/// One file type: its colour, its share of the files, its name and size.
class _CategoryTile extends StatelessWidget {
  final String name;
  final String size;
  final String share;
  final Color color;
  const _CategoryTile(
      {required this.name,
      required this.size,
      required this.share,
      required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10)),
              child: Container(
                  width: 10,
                  height: 10,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle)),
            ),
            const Spacer(),
            Text(share,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
          ]),
          const Spacer(),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(size,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
