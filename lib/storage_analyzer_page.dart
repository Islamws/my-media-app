import 'diagnostics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'storage_scan.dart';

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final space = _space;
    final scan = _scan;
    final shown = scan == null
        ? const <StorageItem>[]
        : _section == 0
            ? scan.files
            : scan.folders;
    final counted = scan?.categories.values.fold(0, (a, b) => a + b) ?? 0;
    final used = space == null ? 0 : (space.$1 - space.$2).clamp(0, space.$1);
    final colors = [
      Colors.redAccent,
      Colors.purpleAccent,
      Colors.lightBlueAccent,
      Colors.lightGreen,
      Colors.orangeAccent,
      Colors.tealAccent,
      Colors.blueGrey
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Storage analyzer'), actions: [
const ReportAction(),
        IconButton(
            onPressed: _loading ? null : () => _load(rescan: true),
            icon: const Icon(Icons.refresh),
            tooltip: 'Rescan storage'),
      ]),
      body: SafeArea(
          child: CustomScrollView(slivers: [
        SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            sliver: SliverList.list(children: [
              if (widget.roots.length > 1)
                DropdownButtonFormField<String>(
                  initialValue: _root,
                  decoration: const InputDecoration(labelText: 'Storage'),
                  items: [
                    for (final root in widget.roots)
                      DropdownMenuItem(value: root, child: Text(_label(root)))
                  ],
                  onChanged: (root) {
                    if (root != null && root != _root) {
                      _root = root;
                      _section = 0;
                      _load();
                    }
                  },
                )
              else
                Text(_label(_root), style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              space == null
                                  ? 'Volume capacity unavailable'
                                  : '${_size(used)} used  ·  ${_size(space.$2)} free',
                              style: theme.textTheme.titleMedium),
                          if (space != null) ...[
                            const SizedBox(height: 12),
                            LinearProgressIndicator(
                                value: space.$1 > 0 ? used / space.$1 : 0),
                            const SizedBox(height: 8),
                            Text('${_size(space.$1)} total'),
                          ],
                        ],
                      ))),
              if (_loading)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(),
                        SizedBox(height: 6),
                        Text('Scanning files…')
                      ],
                    )),
              if (_failed)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                        'Could not scan this storage. Check access and tap Rescan.')),
              if (scan != null) ...[
                const SizedBox(height: 16),
                Text('File categories', style: theme.textTheme.titleLarge),
                Text('${_size(counted)} in ${scan.fileCount} readable files'),
                Text(
                    'Last scan: ${DateTime.fromMillisecondsSinceEpoch(scan.timestamp).toLocal().toString().substring(0, 16)}'),
                const SizedBox(height: 8),
                for (final (i, category) in storageCategories.indexed)
                  ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.circle, size: 12, color: colors[i]),
                      title: Text(category == 'Apps'
                          ? 'Apps (installer files)'
                          : category),
                      trailing: Text(_size(scan.categories[category]!))),
                const SizedBox(height: 4),
                Text(
                    'File categories exclude Android system and private app data. Volume usage includes them.',
                    style: theme.textTheme.bodySmall),
                if (scan.skipped > 0)
                  Text('${scan.skipped} unreadable or linked entries skipped.',
                      style: theme.textTheme.bodySmall),
                const SizedBox(height: 18),
                SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Largest files')),
                      ButtonSegment(value: 1, label: Text('Largest folders')),
                    ],
                    selected: {
                      _section
                    },
                    onSelectionChanged: (selection) =>
                        setState(() => _section = selection.first)),
                if (_section == 1)
                  const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('Folder sizes include their subfolders.')),
                if (shown.isEmpty)
                  const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text('Nothing to show from this scan.')),
              ],
            ])),
        SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (_, i) {
              final entry = shown[i];
              return ListTile(
                leading: Icon(entry.folder
                    ? Icons.folder_outlined
                    : Icons.insert_drive_file_outlined),
                title: Text(_name(entry.path),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(entry.path.substring(_root.length + 1),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Text(_size(entry.bytes)),
                onTap: () => Navigator.pop(context, entry),
              );
            }),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ])),
    );
  }
}
