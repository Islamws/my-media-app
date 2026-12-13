import 'dart:async';

import 'package:flutter/material.dart';

import 'trash.dart';

/// Deletes straight away, with no question. Everything goes to the Recycle
/// Bin, and the message that follows offers Undo.
///
/// [afterDelete] runs for each file that really moved, so a page can drop it
/// from what it is showing; [afterUndo] gets the files that came back, so the
/// same page can put them back.
Future<int> binPaths(
  BuildContext context,
  List<String> paths, {
  FutureOr<void> Function(String path)? afterDelete,
  FutureOr<void> Function(List<String> restored)? afterUndo,
}) async {
  if (paths.isEmpty) return 0;
  final moved = <TrashEntry>[];
  for (final path in paths) {
    try {
      moved.add(await Trash.moveToTrash(path));
      await afterDelete?.call(path);
    } catch (_) {}
  }
  if (!context.mounted) return moved.length;
  final failed = paths.length - moved.length;
  final text = moved.isEmpty
      ? "Couldn't delete"
      : failed > 0
          ? '${moved.length} moved to the Recycle Bin, $failed failed'
          : paths.length > 1
              ? '${moved.length} moved to the Recycle Bin'
              : 'Moved to the Recycle Bin';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 6),
      action: moved.isEmpty
          ? null
          : SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                final back = <String>[];
                for (final entry in moved) {
                  try {
                    back.add(await Trash.restore(entry));
                  } catch (_) {}
                }
                if (afterUndo != null) await afterUndo(back);
              },
            ),
    ));
  return moved.length;
}
