import 'diagnostics.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

final activityProfile = ActivityProfile();

class ActivityProfile extends ChangeNotifier {
  final totals = <String, int>{};
  final recent = <Map<String, dynamic>>[];
  final _lastEntry = <String, String>{};
  final days = <String>{};
  final plays = <String, int>{};
  bool showTab = true;
  bool enabled = true;
  File? _file;
  Future<void> _writes = Future<void>.value();
  Future<void>? _loadTask;

  Future<void> load() => _loadTask ??= _load();
  Future<void> _load() async {
    try {
      _file = File(
          '${(await getApplicationSupportDirectory()).path}/activity_profile.json');
      if (!await _file!.exists()) return;
      final data = jsonDecode(await _file!.readAsString()) as Map;
      showTab = data['showTab'] != false;
      enabled = data['enabled'] != false;
      totals.addAll(Map<String, int>.from(data['totals'] ?? {}));
      plays.addAll(Map<String, int>.from(data['plays'] ?? {}));
      days.addAll(List<String>.from(data['days'] ?? []));
      recent.addAll((data['recent'] as List? ?? [])
          .map((v) => Map<String, dynamic>.from(v)));
    } catch (_) {}
    notifyListeners();
  }

  void setVisible(bool visible) {
    showTab = visible;
    _save();
  }

  void setEnabled(bool on) {
    enabled = on;
    _lastEntry.clear();
    _save();
  }

  void clear() {
    totals.clear();
    recent.clear();
    days.clear();
    plays.clear();
    _lastEntry.clear();
    _save();
  }

  void record(String kind, String label,
      {int seconds = 0, bool opened = false}) {
    if (!enabled || label.isEmpty) return;
    final today = DateTime.now();
    days.add('${today.year}-${today.month}-${today.day}');
    if (seconds > 0)
      totals.update(kind, (n) => n + seconds, ifAbsent: () => seconds);
    if (opened || _lastEntry[kind] != label) {
      _lastEntry[kind] = label;
      if (kind == 'Video' || kind == 'Music') {
        final key = '$kind\n$label';
        // Bound the local history without storing paths or opening files.
        if (plays.containsKey(key) || plays.length < 4000)
          plays.update(key, (n) => n + 1, ifAbsent: () => 1);
      } else {
        totals.update('$kind opens', (n) => n + 1, ifAbsent: () => 1);
      }
      recent.insert(0,
          {'kind': kind, 'label': label, 'at': today.millisecondsSinceEpoch});
      if (recent.length > 100) recent.removeLast();
    }
    _save();
  }

  int get streak {
    final now = DateTime.now();
    var date = DateTime.utc(now.year, now.month, now.day);
    String key(DateTime t) => '${t.year}-${t.month}-${t.day}';
    if (!days.contains(key(date)))
      date = date.subtract(const Duration(days: 1));
    var count = 0;
    while (days.contains(key(date))) {
      count++;
      date = date.subtract(const Duration(days: 1));
    }
    return count;
  }

  void _save() {
    notifyListeners();
    final file = _file;
    if (file == null) return;
    _writes = _writes.then((_) async {
      try {
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode({
          'showTab': showTab,
          'enabled': enabled,
          'totals': totals,
          'recent': recent,
          'days': days.toList(),
          'plays': plays
        }));
        await temp.rename(file.path);
      } catch (_) {}
    });
  }
}

class ActivityProfilePage extends StatelessWidget {
  const ActivityProfilePage({super.key});

  String _time(int seconds) => seconds < 60
      ? '${seconds}s'
      : seconds < 3600
          ? '${seconds ~/ 60}m'
          : '${seconds ~/ 3600}h ${(seconds ~/ 60) % 60}m';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: activityProfile,
      builder: (context, _) {
        final p = activityProfile;
        final most = p.plays.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        return Scaffold(
            appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: const Text('Profile')),
            body: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 136),
                children: [
                  Text('Your activity',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const Text(
                      'Recorded on this device from this update onward.'),
                  const SizedBox(height: 12),
                  Card(
                      child: Column(children: [
                    ListTile(
                        leading: const Icon(Icons.movie),
                        title: const Text('Watch time'),
                        trailing: Text(_time(p.totals['Video'] ?? 0))),
                    ListTile(
                        leading: const Icon(Icons.music_note),
                        title: const Text('Listen time'),
                        trailing: Text(_time(p.totals['Music'] ?? 0))),
                    ListTile(
                        leading: const Icon(Icons.local_fire_department),
                        title: const Text('Activity streak'),
                        trailing: Text('${p.streak} ${p.streak == 1 ? 'day' : 'days'}')),
                    ListTile(
                        leading: const Icon(Icons.folder_open),
                        title: const Text('Video folders opened'),
                        trailing:
                            Text('${p.totals['Video folder opens'] ?? 0}')),
                    ListTile(
                        leading: const Icon(Icons.folder_outlined),
                        title: const Text('File folders opened'),
                        trailing:
                            Text('${p.totals['Files folder opens'] ?? 0}')),
                  ])),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, children: [
                    for (final (label, key) in [
                      ('Photos opened', 'Photos opens'),
                      ('Videos exported', 'Video export opens'),
                      ('Storage analyzer visits', 'Storage analyzer opens')
                    ])
                      Chip(label: Text('$label: ${p.totals[key] ?? 0}')),
                  ]),
                  const SizedBox(height: 12),
                  Text('Most played',
                      style: Theme.of(context).textTheme.titleLarge),
                  if (most.isEmpty) const Text('No plays recorded yet.'),
                  for (final item in most.take(5))
                    ListTile(
                        title: Text(item.key.split('\n').last),
                        subtitle: Text(item.key.split('\n').first),
                        trailing: Text('${item.value} ${item.value == 1 ? 'play' : 'plays'}')),
                  const SizedBox(height: 12),
                  Text('Recent activity',
                      style: Theme.of(context).textTheme.titleLarge),
                  if (p.recent.isEmpty)
                    const Text(
                        'Play media or open a folder to start your history.'),
                  for (final item in p.recent.take(30))
                    ListTile(
                        title: Text(item['label'] as String),
                        subtitle: Text(
                            '${item['kind']} · ${DateTime.fromMillisecondsSinceEpoch(item['at'] as int).toLocal().toString().substring(0, 16)}')),
                  const Divider(),
                  SwitchListTile(
                      title: const Text('Record activity on this device'),
                      value: p.enabled,
                      onChanged: p.setEnabled),
                  TextButton(
                      onPressed: () async {
                        final yes = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                                    title: const Text('Clear profile history?'),
                                    content: const Text(
                                        'This does not delete any media.'),
                                    actions: [
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, false),
                                          child: const Text('Cancel')),
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
                                          child: const Text('Clear')),
                                    ]));
                        if (yes == true) p.clear();
                      },
                      child: const Text('Clear activity history')),
                ]));
      });
}
