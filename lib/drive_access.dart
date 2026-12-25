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

/// Files ⋮ › Test drive speed: what the drive really takes, the usual way
/// and the direct way, so a slow copy can be put down to the drive or to
/// the phone with numbers instead of guesses.
Future<void> showDriveSpeedTest(BuildContext context, List<String> drives) async {
  if (drives.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Plug in a USB drive or memory card first')));
    return;
  }
  final root = drives.length == 1
      ? drives.first
      : await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('Which drive?'),
            children: [
              for (final d in drives)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, d),
                  child: Text(d.substring(d.lastIndexOf('/') + 1)),
                ),
            ],
          ),
        );
  if (root == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SpeedTestDialog(root: root),
  );
}

class _SpeedTestDialog extends StatefulWidget {
  final String root;
  const _SpeedTestDialog({required this.root});

  @override
  State<_SpeedTestDialog> createState() => _SpeedTestDialogState();
}

class _SpeedTestDialogState extends State<_SpeedTestDialog> {
  Map<String, double>? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _result = null;
      _error = null;
    });
    try {
      final r = await const MethodChannel('allinone/file-copy')
          .invokeMapMethod<String, double>('speedTest', {'root': widget.root});
      if (mounted) setState(() => _result = r ?? const {});
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  String _line(double? v) {
    if (v == null || v == -2) return 'Failed';
    if (v == -1) return 'Not allowed yet';
    return '${v.toStringAsFixed(1)} MB/s';
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final direct = r?['direct'];
    return AlertDialog(
      icon: const Icon(Icons.speed),
      title: const Text('Drive speed'),
      content: r == null && _error == null
          ? const Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(height: 8),
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Writing a 64 MB test file to the drive, twice. '
                  'On a slow drive this takes up to a minute.',
                  textAlign: TextAlign.center),
            ])
          : _error != null
              ? Text(_error!)
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Usual way'),
                    trailing: Text(_line(r!['standard']),
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Direct way'),
                    trailing: Text(_line(direct),
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  const SizedBox(height: 8),
                  Text(
                      'This is what the drive itself takes when writing. '
                      'Copies to it cannot go faster than the higher number.',
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
      actions: [
        if (direct == -1)
          TextButton(
            onPressed: () async {
              try {
                await _channel.invokeMethod<bool>('ask', {'path': widget.root});
              } catch (_) {}
              if (mounted) _run();
            },
            child: const Text('Allow direct'),
          ),
        if (r != null || _error != null)
          TextButton(onPressed: _run, child: const Text('Again')),
        if (r != null || _error != null)
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ],
    );
  }
}
