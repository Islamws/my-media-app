import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'library.dart' show player;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:path_provider/path_provider.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'music_page.dart';
import 'package:media_kit/media_kit.dart';
import 'video_page.dart';
import 'photos_page.dart';
import 'nav_bar.dart';
import 'file_manager_page.dart';
import 'yt_music_page.dart';
import 'app_look.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.islamws.all_in_one.audio',
    androidNotificationChannelName: 'Audio playback',
    androidNotificationOngoing: true,
  );
  await appLook.load();
  runApp(const AllInOneApp());
}

class AllInOneApp extends StatelessWidget {
  const AllInOneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appLook,
      builder: (context, _) {
        final custom = appLook.hasBackground;
        return MaterialApp(
          title: 'All in One',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorSchemeSeed: Colors.deepPurple,
            // With a chosen background the pages are see-through so the
            // picture or colour shows behind everything.
            scaffoldBackgroundColor: custom ? Colors.transparent : null,
            appBarTheme: custom
                ? AppBarTheme(
                    backgroundColor: Colors.black.withValues(alpha: 0.28),
                    surfaceTintColor: Colors.transparent,
                    scrolledUnderElevation: 0,
                  )
                : null,
          ),
          builder: (context, child) => AppBackground(child: child ?? const SizedBox()),
          home: const HomeShell(),
        );
      },
    );
  }
}

/// One tab of the bottom bar.
class _TabSpec {
  final String id;
  final NavItem item;
  final String title;
  const _TabSpec(this.id, this.item, this.title);
}

const _allTabs = [
  _TabSpec('music', NavItem(Icons.music_note_outlined, Icons.music_note, 'Music'), 'Music'),
  _TabSpec('video', NavItem(Icons.movie_outlined, Icons.movie, 'Video'), 'Video'),
  _TabSpec('photos', NavItem(Icons.photo_outlined, Icons.photo, 'Photos'), 'Photos'),
  _TabSpec('files', NavItem(Icons.folder_outlined, Icons.folder, 'Files'), 'File Manager'),
  _TabSpec('yt', NavItem(Icons.play_circle_outline, Icons.play_circle, 'YT Music'), 'YouTube Music'),
];

/// The user's tab order, saved in nav_order.json.
class TabOrder {
  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/nav_order.json');

  static Future<List<String>> load() async {
    final defaults = [for (final t in _allTabs) t.id];
    try {
      final f = await _file();
      if (!await f.exists()) return defaults;
      final saved = [for (final x in jsonDecode(await f.readAsString()) as List) x as String];
      // Keep known ids in the saved order, then add any new tabs at the end.
      return [
        ...saved.where(defaults.contains),
        ...defaults.where((id) => !saved.contains(id)),
      ];
    } catch (_) {
      return defaults;
    }
  }

  static Future<void> save(List<String> order) async {
    try {
      await (await _file()).writeAsString(jsonEncode(order));
    } catch (_) {}
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  List<String> _order = [for (final t in _allTabs) t.id];
  String _current = _allTabs.first.id;
  bool _restored = false;
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    musicNav.addListener(_refresh);
    _playing = player.playingStream.listen((on) {
      if (on) _askBatteryOnce();
    });
    TabOrder.load().then((order) {
      if (!mounted) return;
      setState(() {
        _order = order;
        if (!_restored) _current = order.first; // open on the first tab
        _restored = true;
      });
    });
  }

  StreamSubscription<bool>? _playing;
  bool _batteryChecked = false;

  /// Phones like Honor, Huawei and Xiaomi stop apps in the background to save
  /// battery, which cuts the music off. The first time music plays, ask to
  /// let this app run in the background (only asked once).
  Future<void> _askBatteryOnce() async {
    if (_batteryChecked) return;
    _batteryChecked = true;
    try {
      if (await Permission.ignoreBatteryOptimizations.isGranted) return;
      final flag = File('${(await getApplicationSupportDirectory()).path}/asked_battery');
      if (await flag.exists()) return;
      await flag.writeAsString('1');
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.battery_charging_full, size: 36),
          title: const Text('Keep music playing'),
          content: const Text(
              'Your phone may stop the music when the app is in the background or '
              'the screen is off, to save battery.\n\n'
              'Tap Allow on the next screen so the music never stops.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
          ],
        ),
      );
      if (ok == true) await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
  }

  @override
  void dispose() {
    _playing?.cancel();
    musicNav.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  _TabSpec _spec(String id) => _allTabs.firstWhere((t) => t.id == id);

  /// Sheet where the user drags the tabs into the order they like.
  void _customizeBar() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Arrange the bottom bar', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('Hold ☰ and drag. The first tab opens when the app starts.',
                  style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 8),
              ReorderableListView(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                onReorder: (from, to) {
                  if (to > from) to--;
                  final order = [..._order];
                  order.insert(to, order.removeAt(from));
                  setState(() => _order = order);
                  setSheet(() {});
                  TabOrder.save(order);
                },
                children: [
                  for (var i = 0; i < _order.length; i++)
                    ListTile(
                      key: ValueKey(_order[i]),
                      leading: Icon(_spec(_order[i]).item.selectedIcon),
                      title: Text(_spec(_order[i]).title),
                      trailing: ReorderableDragStartListener(
                        index: i,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                    ),
                ],
              ),
              ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('Appearance'),
                subtitle: const Text('Background and folder colours'),
                onTap: () {
                  Navigator.pop(ctx);
                  openAppearance(context);
                },
              ),
              TextButton(
                onPressed: () {
                  final order = [for (final t in _allTabs) t.id];
                  setState(() => _order = order);
                  setSheet(() {});
                  TabOrder.save(order);
                },
                child: const Text('Reset to default'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cur = _current;
    final ids = [for (final t in _allTabs) t.id]; // fixed page order in the stack
    final body = IndexedStack(
      index: ids.indexOf(cur),
      children: [
        MusicPage(isActive: cur == 'music'),
        VideoPage(isActive: cur == 'video'),
        PhotosPage(isActive: cur == 'photos'),
        FileManagerPage(isActive: cur == 'files'),
        YtMusicPage(isActive: cur == 'yt'),
      ],
    );
    return Scaffold(
      // Only Music uses this bar; the other tabs draw their own.
      appBar: cur != 'music'
          ? null
          : AppBar(
              // On the Music tab the bar shows where you are (main/Music/...)
              // and the music controls, so the page below gets the whole screen.
              leading: !musicNav.atRoot
                  ? IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: musicNav.back,
                    )
                  : null,
              title: const MusicBarTitle(),
              actions: musicBarActions(context),
            ),
      // Scrolling down any list folds the bar into one button; scrolling up
      // or tapping that button opens it again.
      body: NotificationListener<UserScrollNotification>(
        onNotification: (n) {
          // Scrolling down folds the bar; scrolling back up opens it.
          if (n.metrics.axis != Axis.vertical) return false;
          if (!_collapsed && n.direction == ScrollDirection.reverse) {
            setState(() => _collapsed = true);
          } else if (_collapsed && n.direction == ScrollDirection.forward) {
            setState(() => _collapsed = false);
          }
          return false;
        },
        child: body,
      ),
      // Let pages scroll behind the floating bar so its frosted glass
      // has something to blur.
      extendBody: true,
      bottomNavigationBar: SafeArea(
        top: false,
        child: FloatingNavBar(
          selected: _order.indexOf(cur),
          onSelect: (i) => setState(() => _current = _order[i]),
          items: [for (final id in _order) _spec(id).item],
          collapsed: _collapsed,
          onExpand: () => setState(() => _collapsed = false),
          player: const MiniPlayer(),
          onLongPress: _customizeBar,
        ),
      ),
    );
  }
}
