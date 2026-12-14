import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'library.dart' show baseName;

/// Google Sheets can open a local workbook straight from another app, but only
/// if the app hands it a content URI and names it. Android's own "Open with"
/// chooser buries it behind every other app that claims .xlsx, which is why he
/// could not find it.
const sheetsPackage = 'com.google.android.apps.docs.editors.sheets';

const _channel = MethodChannel('allinone/open-with');

bool isSpreadsheet(String path) {
  final p = path.toLowerCase();
  return p.endsWith('.xlsx') || p.endsWith('.xls') || p.endsWith('.csv');
}

const _sheetMime = {
  '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  '.xls': 'application/vnd.ms-excel',
  '.csv': 'text/csv',
};

String sheetMimeFor(String path) {
  final p = path.toLowerCase();
  for (final e in _sheetMime.entries) {
    if (p.endsWith(e.key)) return e.value;
  }
  return 'application/octet-stream';
}

/// Hands [path] to Google Sheets. Returns null when it worked, or a line to
/// show him when it did not: the app is not installed, or Android refused.
Future<String?> openInSheets(String path) async {
  if (!File(path).existsSync()) return 'That file is not there any more';
  try {
    await _channel.invokeMethod<void>('openWith', {
      'path': path,
      'package': sheetsPackage,
      'mime': sheetMimeFor(path),
    });
    return null;
  } on MissingPluginException {
    return 'This build cannot hand files to another app';
  } on PlatformException catch (e) {
    if (e.code == 'missing') {
      return 'Google Sheets is not installed on this phone';
    }
    return e.message ?? "Couldn't open it in Google Sheets";
  }
}

/// The row itself, so every place that lists what he can do with a workbook
/// offers the same thing with the same words.
Future<void> openSpreadsheetInSheets(BuildContext context, String path) async {
  final problem = await openInSheets(path);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(problem ?? 'Opened ${baseName(path)} in Google Sheets'),
    ));
}
