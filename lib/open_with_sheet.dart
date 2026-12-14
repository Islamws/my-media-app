import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'library.dart' show baseName;

/// One app on the phone that says it can open this kind of file.
class OpenWithApp {
  final String package;
  final String label;
  final Uint8List? icon;
  const OpenWithApp(this.package, this.label, this.icon);
}

const _channel = MethodChannel('allinone/open-with');

/// The mime type of a file, by its extension. Android needs it to know which
/// apps to offer, and the wrong one hides the app he wants.
String mimeForPath(String path) {
  final p = path.toLowerCase();
  const map = {
    '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    '.xls': 'application/vnd.ms-excel',
    '.csv': 'text/csv',
    '.ods': 'application/vnd.oasis.opendocument.spreadsheet',
    '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.doc': 'application/msword',
    '.odt': 'application/vnd.oasis.opendocument.text',
    '.pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    '.ppt': 'application/vnd.ms-powerpoint',
    '.pdf': 'application/pdf',
    '.txt': 'text/plain',
    '.zip': 'application/zip',
    '.rar': 'application/vnd.rar',
    '.7z': 'application/x-7z-compressed',
    '.apk': 'application/vnd.android.package-archive',
  };
  for (final e in map.entries) {
    if (p.endsWith(e.key)) return e.value;
  }
  return '*/*';
}

/// The apps Android would offer for [mime], each with its own icon.
Future<List<OpenWithApp>> appsForMime(String mime) async {
  try {
    final rows = await _channel
        .invokeListMethod<Map<dynamic, dynamic>>('appsForMime', {'mime': mime});
    if (rows == null) return const [];
    return [
      for (final r in rows)
        if (r['package'] is String)
          OpenWithApp(
            r['package'] as String,
            (r['label'] as String?) ?? (r['package'] as String),
            r['icon'] is Uint8List ? r['icon'] as Uint8List : null,
          )
    ];
  } on MissingPluginException {
    return const [];
  } on PlatformException {
    return const [];
  }
}

/// Hands [path] to one named app. Returns null on success, or what to tell him.
Future<String?> openWithPackage(String path, String package, String mime) async {
  try {
    await _channel.invokeMethod<void>(
        'openWith', {'path': path, 'package': package, 'mime': mime});
    return null;
  } on PlatformException catch (e) {
    return e.code == 'missing'
        ? 'That app is not installed any more'
        : (e.message ?? "Couldn't open it there");
  } on MissingPluginException {
    return 'This build cannot hand files to another app';
  }
}

/// The chooser: the app's own viewer first, then every app on the phone that
/// handles this file, each with its icon and name.
Future<void> showOpenWithSheet(
  BuildContext context, {
  required String path,
  VoidCallback? openHere,
  String hereLabel = 'Open in Mediora',
}) async {
  final mime = mimeForPath(path);
  final apps = await appsForMime(mime);
  if (!context.mounted) return;
  final scheme = Theme.of(context).colorScheme;

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(baseName(path),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: const Text('Open with'),
            ),
            const Divider(height: 1),
            if (openHere != null)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: scheme.primary.withValues(alpha: 0.18),
                  child: Icon(Icons.apps, color: scheme.primary, size: 22),
                ),
                title: Text(hereLabel),
                subtitle: const Text('This app'),
                onTap: () {
                  Navigator.pop(ctx);
                  openHere();
                },
              ),
            for (final app in apps)
              ListTile(
                leading: app.icon == null
                    ? const CircleAvatar(child: Icon(Icons.android, size: 20))
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(app.icon!,
                            width: 32, height: 32, fit: BoxFit.contain),
                      ),
                title: Text(app.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () async {
                  Navigator.pop(ctx);
                  final problem = await openWithPackage(path, app.package, mime);
                  if (problem != null && context.mounted) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text(problem)));
                  }
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
