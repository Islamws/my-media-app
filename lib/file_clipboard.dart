import 'dart:io';

import 'package:flutter/material.dart';

import 'drive_access.dart';
import 'file_ops.dart'
    show TransferCancelled, TransferProgress, copyInto, flushDrives, isInside, moveInto, sizeOf, uniquePath;
import 'library.dart' show baseName;
import 'transfer_window.dart';
import 'app_language.dart' show tr;

/// Files taken with Cut or Copy, waiting for a folder to be pasted into. One
/// clipboard for the whole app, so a file copied in Documents can be pasted in
/// the File Manager and the other way round.
class FileClip {
  final List<String> paths;
  final bool cut;
  const FileClip(this.paths, {required this.cut});

  String get verb => cut ? 'move' : 'copy';
}

final fileClipboard = ValueNotifier<FileClip?>(null);

void clipFiles(List<String> paths, {required bool cut}) {
  final real = [
    for (final p in paths)
      if (FileSystemEntity.typeSync(p, followLinks: false) !=
          FileSystemEntityType.notFound)
        p
  ];
  fileClipboard.value = real.isEmpty ? null : FileClip(real, cut: cut);
}

void clearClipboard() => fileClipboard.value = null;

class PasteReport {
  final List<String> pasted = [];
  /// Where each pasted file came from and where it landed, so a screen that
  /// keeps its own index (the photo and video libraries) can follow a move.
  final List<MapEntry<String, String>> pairs = [];
  final List<String> notes = [];
  bool get ok => notes.isEmpty;
}

/// Pastes the clipboard into [destDir]. Never overwrites without asking, never
/// loses a file: a cut removes its original only after the copy has landed.
///
/// With [progress], the sizes are added up first and every byte is counted
/// as it goes, and a Stop there ends the paste after removing the half-done
/// item: what was pasted before it stays, its original is untouched.
Future<PasteReport> pasteClipboardInto(
    BuildContext context, String destDir, {TransferProgress? progress}) async {
  final clip = fileClipboard.value;
  final report = PasteReport();
  if (clip == null) return report;

  if (progress != null) {
    var bytes = 0, files = 0;
    for (final src in clip.paths) {
      final (b, f) = await sizeOf(src);
      bytes += b;
      files += f;
    }
    progress.start(bytes, files);
  }

  for (final src in clip.paths) {
    if (progress?.cancelled ?? false) {
      report.notes.add('Stopped before ${baseName(src)}');
      break;
    }
    if (!context.mounted) return report;
    if (FileSystemEntity.typeSync(src, followLinks: false) ==
        FileSystemEntityType.notFound) {
      report.notes.add('${baseName(src)} is no longer there');
      continue;
    }
    if (clip.cut && src.substring(0, src.lastIndexOf('/')) == destDir) {
      report.notes.add('${baseName(src)} is already in this folder');
      continue;
    }
    if (isInside(destDir, src)) {
      report.notes.add("Can't paste ${baseName(src)} inside itself");
      continue;
    }
    var target = '$destDir/${baseName(src)}';
    if (FileSystemEntity.typeSync(target, followLinks: false) !=
        FileSystemEntityType.notFound) {
      final answer = await _askAboutName(context, baseName(src), destDir);
      if (answer == null) continue; // cancelled
      if (answer == _NameAnswer.replace) {
        try {
          await FileSystemEntity.isDirectory(target)
              ? await Directory(target).delete(recursive: true)
              : await File(target).delete();
        } catch (_) {
          report.notes.add("Couldn't replace ${baseName(src)}");
          continue;
        }
      } else if (answer == _NameAnswer.keepBoth) {
        target = uniquePath(destDir, baseName(src));
      }
    }
    try {
      if (clip.cut) {
        // moveInto copies then deletes, so a failure leaves the original.
        await moveInto(src, destDir, progress: progress);
      } else {
        await copyInto(src, destDir, progress: progress);
      }
      report.pasted.add(target);
      report.pairs.add(MapEntry(src, target));
    } on TransferCancelled {
      report.notes.add('Stopped at ${baseName(src)}');
      break;
    } on FileSystemException catch (e) {
      final why = e.osError?.message;
      report.notes.add('${baseName(src)}: ${e.message}${why == null || why.isEmpty ? '' : ' ($why)'}');
    } catch (e) {
      report.notes.add('${baseName(src)}: $e');
    }
  }

  if (clip.cut) clearClipboard();
  // Onto a flash drive or card: the window stays until every byte is on it.
  if (!destDir.startsWith('/storage/emulated/') && report.pasted.isNotEmpty) {
    await flushDrives();
  }
  return report;
}

/// Pastes behind the transfer window: size, percent, speed, time left, Stop.
Future<PasteReport> pasteWithProgress(BuildContext context, String destDir) async {
  final clip = fileClipboard.value;
  // A copy to or from a USB drive goes faster once Mediora may open the
  // drive directly; offered once per drive.
  await offerDirectDriveAccess(context, [destDir, ...?clip?.paths]);
  if (!context.mounted) return PasteReport();
  final progress = TransferProgress(move: clip?.cut ?? false);
  return TransferWindow.run(
    context,
    progress,
    () => pasteClipboardInto(context, destDir, progress: progress),
    into: baseName(destDir),
  ).whenComplete(progress.dispose);
}

enum _NameAnswer { replace, keepBoth }

Future<_NameAnswer?> _askAboutName(
    BuildContext context, String name, String dir) {
  return showDialog<_NameAnswer>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('That name is taken')),
      content: Text('"$name" already exists in ${baseName(dir)}.\n'
          'Nothing has been changed yet.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, _NameAnswer.keepBoth),
            child: Text(tr('Keep both'))),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, _NameAnswer.replace),
            child: Text(tr('Replace'))),
      ],
    ),
  );
}

/// The bar that shows what is on the clipboard, with Paste and Clear. Both the
/// Documents screen and the File Manager use it, so the state is never hidden.
class ClipboardBar extends StatelessWidget {
  final String? destination; // where Paste will put things
  final Future<void> Function() onPaste;

  const ClipboardBar(
      {super.key, required this.onPaste, this.destination});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<FileClip?>(
      valueListenable: fileClipboard,
      builder: (context, clip, _) {
        if (clip == null) return const SizedBox.shrink();
        final n = clip.paths.length;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Material(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                child: Row(
                  children: [
                    Icon(clip.cut ? Icons.content_cut : Icons.copy,
                        size: 18, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$n file${n == 1 ? '' : 's'} to ${clip.verb}',
                              style: TextStyle(
                                  fontSize: 13, color: scheme.onSurface)),
                          if (destination != null)
                            Text(tr('into ${baseName(destination!)}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Clear'),
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: clearClipboard,
                    ),
                    FilledButton.icon(
                      onPressed: onPaste,
                      icon: const Icon(Icons.content_paste, size: 16),
                      label: Text(tr('Paste')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
