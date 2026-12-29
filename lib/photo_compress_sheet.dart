import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'glass_sheet.dart';

import 'photo_compress.dart';
import 'photos_model.dart' show photoLibrary;

/// The batch compress question, asked once for the whole selection: how hard
/// to squeeze, and how big to keep the copy. The originals are never touched;
/// a smaller copy is written next to each one.
Future<void> startPhotoCompress(
  BuildContext context,
  List<String> paths, {
  VoidCallback? onDone,
}) async {
  if (paths.isEmpty) return;
  var quality = CompressQuality.balanced;
  var size = CompressSize.original;
  final go = await showGlassMenu<bool>(
    context: context,
    gather: false,
    maxWidth: 380,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final t = Theme.of(ctx).textTheme;
        Widget label(String s) => Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 6),
              child: Text(s, style: t.titleSmall),
            );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Compress ${paths.length == 1 ? 'this photo' : '${paths.length} photos'}',
                style: t.titleMedium),
            Text('The original stays as it is. A smaller copy is saved next to it.',
                style: t.bodySmall),
            label('Quality'),
            SegmentedButton<CompressQuality>(
              segments: const [
                ButtonSegment(value: CompressQuality.high, label: Text('High')),
                ButtonSegment(
                    value: CompressQuality.balanced, label: Text('Balanced')),
                ButtonSegment(value: CompressQuality.small, label: Text('Small')),
              ],
              selected: {quality},
              onSelectionChanged: (s) => setLocal(() => quality = s.first),
            ),
            label('Size'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (s, name) in const [
                  (CompressSize.original, 'Keep size'),
                  (CompressSize.px1920, '1920 px'),
                  (CompressSize.px1280, '1280 px'),
                  (CompressSize.px800, '800 px'),
                ])
                  ChoiceChip(
                    label: Text(name),
                    selected: size == s,
                    onSelected: (_) => setLocal(() => size = s),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Compress'),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
  if (go != true || !context.mounted) return;
  await _run(context, paths, quality: quality, size: size, onDone: onDone);
}

Future<void> _run(
  BuildContext context,
  List<String> paths, {
  required CompressQuality quality,
  required CompressSize size,
  VoidCallback? onDone,
}) async {
  final progress = ValueNotifier<(int, int)>((0, paths.length));
  var cancelled = false;
  final navigator = Navigator.of(context, rootNavigator: true);
  var closed = false;
  void close() {
    if (closed) return;
    closed = true;
    if (navigator.canPop()) navigator.pop();
  }

  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Compressing'),
        content: ValueListenableBuilder<(int, int)>(
          valueListenable: progress,
          builder: (_, value, __) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(
                  value: value.$2 == 0 ? null : value.$1 / value.$2),
              const SizedBox(height: 10),
              Text('${value.$1} of ${value.$2}'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => cancelled = true,
            child: const Text('Stop'),
          ),
        ],
      ),
    ),
  ));

  CompressOutcome? outcome;
  String? failure;
  try {
    outcome = await compressPhotos(
      paths,
      quality: quality,
      size: size,
      cancelled: () => cancelled,
      onProgress: (done, total) => progress.value = (done, total),
      yieldFrame: () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
    if (outcome.made.isNotEmpty) {
      await announcePhotos([for (final p in outcome.made) p.to.path]);
      photoLibrary.scan();
    }
  } catch (e) {
    failure = '$e';
  } finally {
    close();
    progress.dispose();
  }
  onDone?.call();
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  if (failure != null) {
    messenger.showSnackBar(SnackBar(content: Text("Couldn't compress: $failure")));
    return;
  }
  final done = outcome!;
  if (done.made.isEmpty) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Nothing was smaller, so nothing was saved')));
    return;
  }
  final skipped = done.skipped.length;
  messenger.showSnackBar(SnackBar(
    content: Text(
      '${done.count} ${done.count == 1 ? 'photo' : 'photos'} compressed · '
      '${_size(done.before)} → ${_size(done.after)}'
      '${skipped > 0 ? ' · $skipped left alone' : ''}',
    ),
  ));
}

String _size(int b) {
  if (b >= 1024 * 1024 * 1024) return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  if (b >= 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '$b B';
}

/// The folder name a compressed copy lands in — the same folder as the photo,
/// which is what [compressedTarget] already does; kept here so a caller can
/// say where it went without knowing the naming rule.
String compressPlaceOf(String path) => File(path).parent.path;
