import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'delete_flow.dart';
import 'diagnostics.dart';
import 'duplicate_finder.dart';
import 'duplicate_scan.dart';
import 'similar_photos_page.dart';
import 'app_language.dart' show tr;

List<DuplicateGroup> _scan(String root) => scanDuplicates(root);

/// The files on this storage that are exact copies of each other. Every copy
/// but one is ticked; what is ticked goes to the Recycle Bin, where it can be
/// brought back, so nothing here deletes for good.
class DuplicatesPage extends StatefulWidget {
  final String root;
  const DuplicatesPage({super.key, required this.root});

  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<DuplicatesPage> {
  List<DuplicateGroup>? _groups;
  final _ticked = <String>{};
  bool _failed = false;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _groups = null;
      _failed = false;
    });
    try {
      final groups =
          await compute(_scan, widget.root, debugLabel: 'duplicate scan');
      if (!mounted) return;
      _ticked
        ..clear()
        ..addAll([
          for (final g in groups)
            for (final p in g.paths)
              if (p != keeperOf(g.paths)) p
        ]);
      setState(() => _groups = groups);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  int get _tickedBytes {
    var total = 0;
    for (final g in _groups ?? const <DuplicateGroup>[]) {
      for (final p in g.paths) {
        if (_ticked.contains(p)) total += g.bytesEach;
      }
    }
    return total;
  }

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

  String _name(String path) => path.substring(path.lastIndexOf('/') + 1);

  String _folder(String path) {
    final rel = path.startsWith('${widget.root}/')
        ? path.substring(widget.root.length + 1)
        : path;
    final slash = rel.lastIndexOf('/');
    return slash < 0 ? 'Main folder' : rel.substring(0, slash);
  }

  Future<void> _moveTicked() async {
    final paths = _ticked.toList();
    if (paths.isEmpty) return;
    setState(() => _moving = true);
    final moved = await binPaths(context, paths);
    if (!mounted) return;
    setState(() => _moving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(moved == paths.length
            ? '$moved moved to the Recycle Bin'
            : '$moved moved, ${paths.length - moved} could not be moved')));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Duplicate files')), actions: [
        IconButton(
            onPressed: _moving
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => SimilarPhotosPage(root: widget.root))),
            icon: const Icon(Icons.compare),
            tooltip: tr('Similar photos')),
        const ReportAction(),
        IconButton(
            onPressed: groups == null || _moving ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: tr('Scan again')),
      ]),
      bottomNavigationBar: groups == null || groups.isEmpty
          ? null
          : SafeArea(
              child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: _ticked.isEmpty || _moving ? null : _moveTicked,
                icon: _moving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.delete_outline),
                label: Text(_ticked.isEmpty
                    ? 'Tick the copies to remove'
                    : 'Move ${_ticked.length} to the Recycle Bin · frees ${_size(_tickedBytes)}'),
              ),
            )),
      body: SafeArea(child: () {
        if (_failed) {
          return Center(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(tr('Could not scan this storage. Check access and try again.'),
                      textAlign: TextAlign.center)));
        }
        if (groups == null) {
          return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text(tr('Comparing your files…')),
            SizedBox(height: 4),
            Text(tr('Big folders take a minute'), style: TextStyle(fontSize: 12)),
          ]));
        }
        if (groups.isEmpty) {
          return Center(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(tr('No duplicate files here. Every file is one of a kind.'),
                      textAlign: TextAlign.center)));
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
              child: Text(
                  '${groups.length} files have copies. Removing the extra copies frees '
                  '${_size(totalReclaimableBytes(groups))}. One copy of each stays; '
                  'everything removed goes to the Recycle Bin.',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted)),
            ),
            for (final g in groups)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                          child: Text(_name(keeperOf(g.paths)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                          child: Text(
                              tr('${g.copies} copies · ${_size(g.bytesEach)} each · same content'),
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: muted)),
                        ),
                        for (final p in g.paths)
                          CheckboxListTile(
                            dense: true,
                            value: _ticked.contains(p),
                            onChanged: (on) => setState(() {
                              if (on == true) {
                                // One copy always stays.
                                final others = g.paths.where((x) => x != p);
                                if (others.every(_ticked.contains)) return;
                                _ticked.add(p);
                              } else {
                                _ticked.remove(p);
                              }
                            }),
                            title: Text(_name(p),
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                                _folder(p) + (_ticked.contains(p) ? '' : '  ·  kept'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                      ]),
                ),
              ),
          ],
        );
      }()),
    );
  }
}
