import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Faster copies to and from a USB drive or memory card.
///
/// Android puts a slow layer between apps and a drive. Once he lets Mediora
/// into the drive through Android's own folder picker, copies open the
/// drive's files directly instead (see tools/drive_access.kt). Asked once per
/// drive and app run; saying no just copies the usual way.
const _channel = MethodChannel('allinone/drive-access');

final Set<String> _askedThisRun = {};

/// "1A2B-3C4D" for a path on a drive, null for the phone's own storage.
String? driveOf(String path) {
  if (!path.startsWith('/storage/') || path.startsWith('/storage/emulated/')) return null;
  final rest = path.substring('/storage/'.length);
  final id = rest.split('/').first;
  return id.isEmpty || id == 'self' ? null : id;
}

Future<bool> hasDirectAccess(String path) async {
  try {
    return await _channel.invokeMethod<bool>('has', {'path': path}) ?? false;
  } catch (_) {
    return false;
  }
}

/// Before a copy touching a drive: offers the faster way once per drive.
Future<void> offerDirectDriveAccess(BuildContext context, Iterable<String> paths) async {
  final drives = {for (final p in paths) driveOf(p)}.whereType<String>().toList();
  for (final id in drives) {
    if (_askedThisRun.contains(id)) continue;
    _askedThisRun.add(id);
    final root = '/storage/$id';
    if (await hasDirectAccess(root)) continue;
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.usb),
        title: const Text('Copy faster with this drive'),
        content: const Text(
            'Android can let Mediora write straight to the drive, skipping a slow '
            'layer in between. On the next screen choose the drive itself and tap '
            '"Use this folder", then "Allow". You only do this once per drive.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
        ],
      ),
    );
    if (yes != true) {
      // Declined for now, not forever: offer again on the next paste
      // instead of silently copying the slow way for the rest of the run.
      _askedThisRun.remove(id);
      continue;
    }
    try {
      final granted =
          await _channel.invokeMethod<bool>('ask', {'path': root}) ?? false;
      if (!granted) _askedThisRun.remove(id);
    } catch (_) {
      _askedThisRun.remove(id);
    }
  }
}
