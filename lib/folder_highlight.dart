import 'package:flutter/material.dart';

/// The folders screen marks exactly one folder: the one he played a file from
/// last. The mark is the name in the accent colour, and it is a separate thing
/// from what a folder looks like on its own (its colour, its artwork), so the
/// two are never read as the same signal.
Color? folderHighlightColor({
  required String folder,
  required String? lastPlayed,
  required Color accent,
}) =>
    lastPlayed != null && folder == lastPlayed ? accent : null;
