import 'dart:async';

import 'package:flutter/widgets.dart';

import 'trash.dart';

/// Deletes straight away and says nothing: no question, no message, no Undo.
/// Everything still goes to the Recycle Bin, where it can be brought back.
///
/// [afterDelete] runs for each file that really moved, so a page can drop it
/// from what it is showing.
Future<int> binPaths(
  BuildContext context,
  List<String> paths, {
  FutureOr<void> Function(String path)? afterDelete,
}) async {
  if (paths.isEmpty) return 0;
  var moved = 0;
  for (final path in paths) {
    try {
      await Trash.moveToTrash(path);
      moved++;
      await afterDelete?.call(path);
    } catch (_) {}
  }
  return moved;
}
