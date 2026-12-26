import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'app_language.dart' show tr;
import 'delete_flow.dart';
import 'diagnostics.dart';
import 'photo_similarity.dart';

/// Finds visually similar photos inside a folder using perceptual dHash,
/// catching resized or recompressed copies (like WhatsApp images).
class SimilarPhotosPage extends StatefulWidget {
  final String root;
  const SimilarPhotosPage({super.key, required this.root});

  @override
  State<SimilarPhotosPage> createState() => _SimilarPhotosPageState();
}

class _SimilarPhotosPageState extends State<SimilarPhotosPage> {
  static const _extensions = {'.jpg', '.jpeg', '.png', '.webp', '.bmp'};

  List<SimilarPhotoGroup>? _groups;
  final _ticked = <String>{};
  int _scanned = 0;
  bool _failed = false;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _ext(String path) {
    final i = path.lastIndexOf('.');
    return i < 0 ? '' : path.substring(i).toLowerCase();
  }

  String _name(String path) => path.split(Platform.pathSeparator).last;

  String _size(int bytes) {
    if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
    return '$bytes B';
  }

  int _tickedBytes() {
    final groups = _groups;
    if (groups == null) return 0;
    var sum = 0;
    for (final g in groups) {
      for (final item in g.items) {
        if (_ticked.contains(item.path)) sum += item.bytes;
      }
    }
    return sum;
  }

  Future<int?> _hashImage(String path) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      final bytes = await File(path).readAsBytes();
      codec = await ui.instantiateImageCodec(bytes, targetWidth: 9, targetHeight: 8);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null || image.width != 9 || image.height != 8) return null;
      final grid = PhotoSimilarity.grayscale9x8FromRgba(
        data.buffer.asUint8List(),
        image.width,
        image.height,
      );
      if (grid.length != 72) return null;
      return PhotoSimilarity.computeDHash(grid);
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  Future<void> _load() async {
    setState(() {
      _groups = null;
      _failed = false;
      _scanned = 0;
      _ticked.clear();
    });
    try {
      final files = <File>[];
      final dir = Directory(widget.root);
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        if (!_extensions.contains(_ext(entity.path))) continue;
        if (entity.path.contains('/Android/')) continue;
        files.add(entity);
        if (files.length >= 1500) break;
      }

      final photos = <SimilarPhoto>[];
      for (var i = 0; i < files.length; i++) {
        final f = files[i];
        final hash = await _hashImage(f.path);
        if (hash != null) {
          final size = await f.length().catchError((_) => 0);
          photos.add(SimilarPhoto(path: f.path, bytes: size, dHash: hash));
        }
        if ((i + 1) % 20 == 0 && mounted) {
          setState(() => _scanned = i + 1);
        }
      }

      final groups = PhotoSimilarity.groupSimilar(photos);
      if (!mounted) return;
      for (final g in groups) {
        // Keep the first (largest) copy unticked by default.
        for (final extra in g.items.skip(1)) {
          _ticked.add(extra.path);
        }
      }
      setState(() => _groups = groups);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _moveTicked() async {
    final paths = _ticked.toList();
    if (paths.isEmpty) return;
    setState(() => _moving = true);
    final moved = await binPaths(context, paths);
    if (!mounted) return;
    setState(() => _moving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(moved == paths.length
            ? '$moved moved to the Recycle Bin'
            : '$moved moved, ${paths.length - moved} could not be moved'),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Similar photos')),
        actions: [
          const ReportAction(),
          IconButton(
            onPressed: groups == null || _moving ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: tr('Scan again'),
          ),
        ],
      ),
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
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline),
                  label: Text(_ticked.isEmpty
                      ? tr('Tick the copies to remove')
                      : 'Move ${_ticked.length} to the Recycle Bin · frees ${_size(_tickedBytes())}'),
                ),
              ),
            ),
      body: SafeArea(
        child: () {
          if (_failed) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr('Could not scan this storage. Check access and try again.'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (groups == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(tr('Comparing photo visuals…')),
                  if (_scanned > 0) ...[
                    const SizedBox(height: 4),
                    Text('$_scanned', style: const TextStyle(fontSize: 12)),
                  ],
                ],
              ),
            );
          }
          if (groups.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr('No similar photos found here.'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Text(
                  '${groups.length} groups of similar photos found. The largest copy stays unticked by default.',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
              for (final g in groups)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    children: [
                      for (var i = 0; i < g.items.length; i++)
                        CheckboxListTile(
                          value: _ticked.contains(g.items[i].path),
                          secondary: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.file(
                              File(g.items[i].path),
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              cacheWidth: 120,
                              errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined),
                            ),
                          ),
                          title: Text(
                            _name(g.items[i].path),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${_size(g.items[i].bytes)}${i == 0 ? ' · Largest' : ''}',
                          ),
                          onChanged: (checked) {
                            setState(() {
                              if (checked == true) {
                                _ticked.add(g.items[i].path);
                              } else {
                                _ticked.remove(g.items[i].path);
                              }
                            });
                          },
                        ),
                    ],
                  ),
                ),
            ],
          );
        }(),
      ),
    );
  }
}
