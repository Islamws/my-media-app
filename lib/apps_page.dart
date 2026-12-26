import 'diagnostics.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'selection_bar.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'share_sheet.dart';
import 'file_manager_page.dart' show fmSize, fmDate;
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

/// Talks to MainActivity.kt (see tools/patch_android.py).
const _channel = MethodChannel('allinone/apps');

/// Where "Backup" saves APK files.
const appBackupDir = '/storage/emulated/0/AllInOne/Apps Backup';

class AppInfo {
  final String name, package, version, apk;
  final List<String> splits; // extra APK parts (Play Store "split" apps)
  final int size;
  final DateTime installed, updated;
  final bool system;

  AppInfo.fromMap(Map m)
      : name = m['name'] as String,
        package = m['package'] as String,
        version = m['version'] as String,
        apk = m['apk'] as String,
        splits = [for (final s in m['splits'] as List) s as String],
        size = (m['size'] as num).toInt(),
        installed = DateTime.fromMillisecondsSinceEpoch((m['installed'] as num).toInt()),
        updated = DateTime.fromMillisecondsSinceEpoch((m['updated'] as num).toInt()),
        system = m['system'] as bool;

  bool get isSplit => splits.isNotEmpty;

  /// File-system friendly "Name_1.2.3".
  String get fileStem {
    final clean = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final v = version.replaceAll(RegExp(r'[\\/:*?"<>|\s]'), '_');
    return v.isEmpty ? clean : '${clean}_$v';
  }
}

final Map<String, Future<Uint8List?>> _icons = {};
Future<Uint8List?> appIcon(String package) => _icons.putIfAbsent(
    package,
    () => _channel
        .invokeMethod<Uint8List>('icon', {'package': package})
        .catchError((_) => null));

Future<List<AppInfo>> loadApps() async {
  final raw = await _channel.invokeListMethod<Map>('list') ?? [];
  return [for (final m in raw) AppInfo.fromMap(m)];
}

/// Copies the app's APK(s) into [appBackupDir]. A normal app becomes one
/// "Name_version.apk"; a split app becomes a folder with all its parts.
Future<String> backupApp(AppInfo a) async {
  await Directory(appBackupDir).create(recursive: true);
  if (!a.isSplit) {
    final dest = '$appBackupDir/${a.fileStem}.apk';
    await File(a.apk).copy(dest);
    return dest;
  }
  final dir = Directory('$appBackupDir/${a.fileStem}');
  await dir.create(recursive: true);
  await File(a.apk).copy('${dir.path}/base.apk');
  for (final s in a.splits) {
    await File(s).copy('${dir.path}/${s.split('/').last}');
  }
  return dir.path;
}

enum _AppSort { name, size, newest }

class AppsPage extends StatefulWidget {
  const AppsPage({super.key});

  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  List<AppInfo>? _apps;
  String? _error;
  bool _showSystem = false;
  _AppSort _sort = _AppSort.name;
  bool _searching = false;
  String _query = '';
  final Set<String> _selected = {};

  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final apps = await loadApps();
      if (mounted) setState(() => _apps = apps);
    } catch (e) {
      if (mounted) setState(() => _error = "Couldn't read the installed apps");
    }
  }

  List<AppInfo> get _visible {
    var list = (_apps ?? []).where((a) => _showSystem || !a.system);
    if (_query.isNotEmpty) {
      list = list.where((a) =>
          a.name.toLowerCase().contains(_query) || a.package.toLowerCase().contains(_query));
    }
    final out = list.toList();
    switch (_sort) {
      case _AppSort.name:
        out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _AppSort.size:
        out.sort((a, b) => b.size.compareTo(a.size));
      case _AppSort.newest:
        out.sort((a, b) => b.updated.compareTo(a.updated));
    }
    return out;
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  Future<void> _busy(String label, Future<void> Function() job) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(tr(label))),
          ]),
        ),
      ),
    );
    try {
      await job();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  Future<void> _backup(List<AppInfo> apps) async {
    var ok = 0;
    var split = false;
    await _busy(apps.length == 1 ? 'Saving ${apps.first.name}...' : 'Saving ${apps.length} apps...',
        () async {
      for (final a in apps) {
        try {
          await backupApp(a);
          ok++;
          split |= a.isSplit;
        } catch (_) {}
      }
    });
    if (!mounted) return;
    setState(() => _selected.clear());
    if (ok < apps.length) {
      _snack("${apps.length - ok} app(s) couldn't be saved");
    } else {
      _snack(tr('Saved to AllInOne/Apps Backup') +
          (split ? tr(' (Play Store split apps are saved as a folder of parts)') : ''));
    }
  }

  Future<void> _share(List<AppInfo> apps) async {
    final files = <XFile>[];
    await _busy(tr('Preparing...'), () async {
      // Copy with a readable name, so the other person gets "WhatsApp.apk"
      // instead of "base.apk".
      final tmp = Directory('${(await getTemporaryDirectory()).path}/share_apps');
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      tmp.createSync(recursive: true);
      for (final a in apps) {
        try {
          final dest = '${tmp.path}/${a.fileStem}.apk';
          await File(a.apk).copy(dest);
          files.add(XFile(dest));
          for (final s in a.splits) {
            final d = '${tmp.path}/${a.fileStem}_${s.split('/').last}';
            await File(s).copy(d);
            files.add(XFile(d));
          }
        } catch (_) {}
      }
    });
    if (!mounted) return;
    if (files.isEmpty) {
      _snack("Couldn't prepare the app for sharing");
      return;
    }
    setState(() => _selected.clear());
    shareFiles([for (final f in files) f.path]);
  }

  void _menu(AppInfo a) {
    showGlassSheet(
      context: context,
      builder: (ctx) {
        Widget item(IconData icon, String label, VoidCallback onTap) => ListTile(
              leading: Icon(icon),
              title: Text(tr(label)),
              onTap: () {
                Navigator.pop(ctx);
                onTap();
              },
            );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  leading: _AppIcon(a.package, size: 44),
                  title: Text(a.name),
                  subtitle: Text('${a.package}\n'
                      'Version ${a.version.isEmpty ? '-' : a.version}  ·  ${fmSize(a.size)}\n'
                      'Updated ${fmDate(a.updated)}'),
                  isThreeLine: true,
                ),
                const Divider(height: 1),
                item(Icons.open_in_new, 'Open', () async {
                  final ok = await _channel.invokeMethod<bool>('launch', {'package': a.package});
                  if (ok != true && mounted) _snack("This app can't be opened");
                }),
                item(Icons.save_alt, 'Backup APK', () => _backup([a])),
                item(Icons.share, 'Share app', () => _share([a])),
                item(Icons.info_outline, 'App info',
                    () => _channel.invokeMethod('settings', {'package': a.package})),
                if (!a.system)
                  item(Icons.delete_outline, 'Uninstall', () async {
                    await _channel.invokeMethod('uninstall', {'package': a.package});
                    // Give the system dialog time to finish, then refresh.
                    Future.delayed(const Duration(seconds: 3), _load);
                  }),
              ],
            ),
          ),
        );
      },
    );
  }

  void _toggle(String p) => setState(() {
        if (!_selected.remove(p)) _selected.add(p);
      });

  /// The buttons floating at the bottom while apps are selected.
  Widget? _selPill(List<AppInfo> list) {
    if (!_selecting) return null;
    final chosen = list.where((a) => _selected.contains(a.package)).toList();
    final all = _selected.length == list.length;
    return BottomSelectionPill(actions: [
      SelAction(all ? Icons.deselect : Icons.select_all, all ? 'None' : 'Select all', () => setState(() {
            all ? _selected.clear() : _selected.addAll(list.map((a) => a.package));
          })),
      SelAction(Icons.save_alt, 'Backup', () => _backup(chosen)),
      SelAction(Icons.share_outlined, 'Share', () => _share(chosen)),
    ]);
  }

  PreferredSizeWidget _appBar(List<AppInfo> list) {
    if (_selecting) {
      return AppBar(
        actions: [
          const ReportAction(),
        ],
        leading: IconButton(
            icon: const Icon(Icons.close), onPressed: () => setState(() => _selected.clear())),
        title: Text(tr('${_selected.length} selected')),
      );
    }
    return AppBar(
      title: _searching
          ? TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              decoration: InputDecoration(hintText: tr('Search apps'), border: InputBorder.none),
            )
          : Text(_apps == null ? 'Apps' : 'Apps (${list.length})'),
      actions: [
const ReportAction(),
        IconButton(
          icon: Icon(_searching ? Icons.close : Icons.search),
          onPressed: () => setState(() {
            _searching = !_searching;
            _query = '';
          }),
        ),
        GlassMenuButton<String>(
          onSelected: (v) => setState(() {
            switch (v) {
              case 'system':
                _showSystem = !_showSystem;
                _selected.clear();
              case final s when s.startsWith('sort:'):
                _sort = _AppSort.values.byName(s.substring(5));
            }
          }),
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
                value: 'system', checked: _showSystem, child: Text(tr('Show system apps'))),
            const PopupMenuDivider(),
            for (final (s, label) in [
              (_AppSort.name, 'Sort by name'),
              (_AppSort.size, 'Sort by size'),
              (_AppSort.newest, 'Recently updated'),
            ])
              CheckedPopupMenuItem(value: 'sort:${s.name}', checked: _sort == s, child: Text(tr(label))),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _visible;
    final scheme = Theme.of(context).colorScheme;
    Widget body;
    if (_error != null) {
      body = Center(child: Text(_error!));
    } else if (_apps == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (list.isEmpty) {
      body = Center(child: Text(tr('No apps')));
    } else {
      body = ListView.builder(
        padding: EdgeInsets.only(bottom: 16 + MediaQuery.of(context).padding.bottom),
        itemCount: list.length,
        itemBuilder: (_, i) {
          final a = list[i];
          final sel = _selected.contains(a.package);
          return ListTile(
            selected: sel,
            selectedTileColor: scheme.primary.withValues(alpha: 0.15),
            leading: _AppIcon(a.package, size: 44),
            title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${a.version.isEmpty ? '' : 'v${a.version}  ·  '}${fmSize(a.size)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: _selecting
                ? Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: sel ? scheme.primary : null)
                : IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(a)),
            onTap: () => _selecting ? _toggle(a.package) : _menu(a),
            onLongPress: () => _toggle(a.package),
          );
        },
      );
    }
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _selected.clear());
      },
      child: Scaffold(appBar: _appBar(list), body: body, bottomNavigationBar: _selPill(list)),
    );
  }
}

class _AppIcon extends StatelessWidget {
  final String package;
  final double size;
  const _AppIcon(this.package, {required this.size});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: FutureBuilder<Uint8List?>(
        future: appIcon(package),
        builder: (_, snap) => snap.data != null
            ? Image.memory(snap.data!, width: size, height: size, gaplessPlayback: true)
            : Icon(Icons.android, size: size * 0.7, color: const Color(0xFF9CCC65)),
      ),
    );
  }
}
