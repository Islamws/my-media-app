import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'tab_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'library.dart' show player, revealMiniPlayerForMusic;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:path_provider/path_provider.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'music_page.dart';
import 'package:media_kit/media_kit.dart';
import 'video_page.dart';
import 'photos_page.dart';
import 'selection_bar.dart';
import 'nav_bar.dart';
import 'file_manager_page.dart';
import 'music_hub_page.dart';
import 'app_look.dart';
import 'background_play.dart';
import 'open_with.dart';
import 'share_target.dart';
import 'tab_request.dart';
import 'media_refresh.dart';
import 'storage_migration.dart';
import 'perf_panel.dart';
import 'activity_profile.dart';
import 'home_widget.dart';
import 'diagnostics.dart';
import 'updater.dart';
import 'launch_guard.dart';
import 'startup.dart';
import 'frame_watch.dart';
import 'recent_media.dart';
import 'music_equalizer.dart' show startMusicEqualizer;
import 'glass_sheet.dart';
import 'app_strings.dart';

// The app has no window of its own until the first frame is drawn: what he
// sees before that is the system's black launch background. So nothing here may
// be allowed to stop runApp from being reached, and nothing may wait forever.
// Every step goes through runStartupStep, which is bounded and records what
// went wrong for the Report sheet.

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // Keeps the last errors and steps for the Report sheet in the File Manager.
  ErrorLog.install();
  // A build that throws leaves a grey box with nothing to tap; this makes it
  // say so and offers a way back.
  installErrorScreen();
  RecentActions.note('launch');

  await runStartupStep('launch mark', () async {
    await LaunchGuard.locate();
    await LaunchGuard.begin();
  });

  // A photo grid scrolls through more pictures than the default cache holds,
  // and every evicted tile is decoded again on the way back.
  PaintingBinding.instance.imageCache
    ..maximumSize = 800
    ..maximumSizeBytes = 256 << 20;

  await runStartupStep('look', appLook.load);
  await runStartupStep('report setting', loadReportPref);
  // Music needs this before any player exists, so it stays ahead of the app,
  // but on a leash: a cold start where the audio service is slow used to be a
  // launch that never drew.
  final audioReady = await runStartupStep('audio service', () => JustAudioBackground.init(
        // Channel made in MainActivity: normal importance (Honor hides "low"
        // ones from the status bar and lock screen) but silent.
        androidNotificationChannelId: 'com.islamws.all_in_one.music',
        androidNotificationChannelName: 'Music playback',
        androidNotificationIcon: 'drawable/ic_stat_music',
        androidNotificationOngoing: true,
      ), timeout: const Duration(seconds: 3));

  // Whatever did not finish above is already recorded, and the app is drawn
  // now rather than after it.
  runApp(const AllInOneApp());
  _afterFirstFrame(audioReady: audioReady);
}

/// The work that is not needed for the first frame. It runs after the app is
/// on screen, so it can be as slow as it likes.
void _afterFirstFrame({required bool audioReady}) {
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    RecentActions.note('first frame drawn');
    await LaunchGuard.drawn();
    // From here on, a screen that stops drawing leaves a note in the saved log
    // for the next report.
    FrameWatch.start();
    await runStartupStep('activity profile', activityProfile.load);
    if (!audioReady) {
      // It was too slow to hold up the launch. Try once more now that the app
      // is up, with room to take its time, so music still gets its service.
      await runStartupStep('audio service again',
          () => JustAudioBackground.init(
                androidNotificationChannelId: 'com.islamws.all_in_one.music',
                androidNotificationChannelName: 'Music playback',
                androidNotificationIcon: 'drawable/ic_stat_music',
                androidNotificationOngoing: true,
              ),
          timeout: const Duration(seconds: 10));
    }
    try {
      startMusicEqualizer();
    } catch (e) {
      ErrorLog.add('Could not start the equaliser: $e');
    }
  });
}

class AllInOneApp extends StatelessWidget {
  const AllInOneApp({super.key});

  @override
  Widget build(BuildContext context) {
    // A broken screen can ask for a fresh tree without the app being closed.
    return ValueListenableBuilder<int>(
      valueListenable: appRestart,
      builder: (context, restart, _) => ListenableBuilder(
      listenable: appLook,
      builder: (context, _) {
        final custom = appLook.hasBackground;
        return MaterialApp(
          key: ValueKey(restart),
          title: 'Mediora',
          debugShowCheckedModeBanner: false,
          navigatorObservers: [recentActionsObserver],
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorSchemeSeed: Colors.deepPurple,
            // Messages ("Moved to Recycle Bin"...) float as a rounded pill,
            // like the bottom bar.
            snackBarTheme: SnackBarThemeData(
              behavior: SnackBarBehavior.floating,
              backgroundColor: const Color(0xFF2B2930).withValues(alpha: 0.96),
              contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
              actionTextColor: const Color(0xFFD0BCFF),
              elevation: 4,
              insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
              ),
            ),
            // With a chosen background the pages are see-through so the
            // picture or colour shows behind everything.
            scaffoldBackgroundColor: custom ? Colors.transparent : null,
            // One header everywhere: no colour of its own, no tint, no lift
            // when content scrolls under it. The screen is one colour from the
            // status bar down, the way Now Playing already was. The few
            // full-screen editors that paint their own dark bar keep it on
            // purpose: they are not sitting on his background.
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              // Light icons and clock, so the status bar stays readable.
              systemOverlayStyle: SystemUiOverlayStyle.light,
            ),
          ),
          builder: (context, child) => PerfWatcher(
            child: AppBackground(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  child ?? const SizedBox(),
                  const PerfPanel(),
                ],
              ),
            ),
          ),
          home: const ShareTarget(child: OpenWith(child: HomeShell())),
        );
      },
      ),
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
  _TabSpec('profile', NavItem(Icons.person_outline, Icons.person, 'Profile'), 'Profile'),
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
  final _follower = ScrollBarFollower();
  final _mediaRefresh = MediaRefresh();
  Timer? _listenTimer;
  String? _lastMusic;
  void _trackMusic({int seconds = 0}) {
    if (!player.playing || player.processingState.name != 'ready') return;
    final tag = player.sequenceState?.currentSource?.tag;
    if (tag is! MediaItem) return;
    final changed = _lastMusic != tag.id;
    if (changed || seconds > 0) activityProfile.record('Music', tag.title, seconds: changed ? 0 : seconds, opened: changed);
    if (changed) {
      // The home-screen widget shows what was played last.
      recentMedia.note(RecentMedia(
          'song', tag.title, tag.artist ?? '', tag.id));
    }
    _lastMusic = tag.id;
  }

  void _nameSurface() {
    for (final t in _allTabs) {
      if (t.id == _current) {
        perfSurface.value = t.title;
        return;
      }
    }
  }

  void _applyTabRequest() {
    final wanted = tabRequest.value;
    if (wanted == null || !mounted) return;
    tabRequest.value = null;
    if (!_order.contains(wanted) || _current == wanted) return;
    setState(() => _current = wanted);
    _nameSurface();
  }

  @override
  void initState() {
    super.initState();
    tabRequest.addListener(_applyTabRequest);
    musicNav.addListener(_refresh);
    musicSelection.addListener(_refresh);
    startKeepAwake();
    // Before anything looks at storage: the three visible folders still named
    // after the app's old name are merged into their Mediora names once.
    StorageMigration.runOnce();
    _mediaRefresh.start();
    recentMedia.load();
    listenHomeWidget((path) => openRecentMedia(context, path));
    _playing = player.playingStream.listen((on) {
      if (on) _askNotificationPermissionOnce();
    });
    _listenTimer = Timer.periodic(const Duration(seconds: 5), (_) => _trackMusic(seconds: 5));
    // A newer build is looked for once the app has settled, never during launch.
    _updateTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) AppUpdater.checkInBackground(context);
    });
    TabOrder.load().then((order) {
      if (!mounted) return;
      setState(() {
        _order = order;
        if (!_restored) _current = order.firstWhere((id) => id != 'profile' || activityProfile.showTab); // open on the first tab
        _restored = true;
      });
    });
  }

  StreamSubscription<bool>? _playing;
  Timer? _updateTimer;
  bool _notificationPermissionChecked = false;

  /// Ask for music notifications once on first playback, without opening Help.
  Future<void> _askNotificationPermissionOnce() async {
    if (_notificationPermissionChecked) return;
    _notificationPermissionChecked = true;
    if (!await notificationsOn()) await Permission.notification.request();
  }

  @override
  void dispose() {
    tabRequest.removeListener(_applyTabRequest);
    _playing?.cancel();
    _listenTimer?.cancel();
    _updateTimer?.cancel();
    _mediaRefresh.dispose();
    musicNav.removeListener(_refresh);
    musicSelection.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  _TabSpec _spec(String id) => _allTabs.firstWhere((t) => t.id == id);

  /// Sheet where the user drags the tabs into the order they like.
  void _customizeBar() {
    showGlassSheet(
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
                leading: const Icon(Icons.music_note_outlined),
                title: const Text('Keep music playing'),
                subtitle: const Text('If the music stops when you leave the app'),
                onTap: () {
                  Navigator.pop(ctx);
                  openBackgroundHelp(context);
                },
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
              SwitchListTile(
                title: const Text('Show Profile tab'),
                value: activityProfile.showTab,
                onChanged: (show) {
                  activityProfile.setVisible(show);
                  setState(() { if (!show && _current == 'profile') _current = 'music'; });
                  setSheet(() {});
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
    final visibleOrder = [for (final id in _order) if (id != 'profile' || activityProfile.showTab) id];
    final ids = [for (final t in _allTabs) t.id]; // fixed page order in the stack
    final body = IndexedStack(
      index: ids.indexOf(cur),
      children: [
        MusicPage(isActive: cur == 'music'),
        VideoPage(isActive: cur == 'video'),
        PhotosPage(isActive: cur == 'photos'),
        FileManagerPage(isActive: cur == 'files'),
        MusicHubPage(isActive: cur == 'yt'),
        const ActivityProfilePage(),
      ],
    );
    return Scaffold(
      // Only Music uses this bar; the other tabs draw their own.
      appBar: cur != 'music'
          ? null
          : AppBar(
              // On the Music tab the bar shows where you are (main/Music/...)
              // and the music controls, so the page below gets the whole screen.
              // While songs are ticked the X takes the back arrow's place.
              leading: musicSelection.selecting
                  ? IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Stop selecting',
                      onPressed: musicSelection.clear,
                    )
                  : !musicNav.atRoot
                      ? IconButton(
                          icon: const Icon(Icons.arrow_back),
                          onPressed: musicNav.back,
                        )
                      : null,
              title: const MusicBarTitle(),
              actions: musicBarActions(context),
            ),
      // The bar follows the scroll, not the touch: it slides away as he scrolls
      // down and comes back as he scrolls up. Nothing here takes a touch, so
      // the list scrolls from the first one.
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.axis != Axis.vertical) return false;
          bool? want;
          if (n is ScrollStartNotification) {
            want = _follower.start(n.metrics.pixels);
          } else if (n is ScrollUpdateNotification) {
            want = _follower.update(n.metrics.pixels);
          }
          if (want != null && want != _collapsed) {
            setState(() => _collapsed = want!);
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
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          // Hidden means fully out of the way, never half way, and it cannot
          // be tapped while it is out.
          offset: _collapsed ? const Offset(0, 1.4) : Offset.zero,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 160),
            opacity: _collapsed ? 0 : 1,
            child: IgnorePointer(
              ignoring: _collapsed,
              child: ListenableBuilder(
          listenable: selectionBars,
          builder: (context, _) {
            // While something is selected, its buttons take the song bar's place.
            final sel = selectionBars.of(cur);
            return FloatingNavBar(
              selected: visibleOrder.indexOf(cur),
              // Tapping a tab also takes it back to its start screen.
              onSelect: (i) {
                final next = visibleOrder[i];
                if (next == 'music' && (cur == 'video' || cur == 'files')) {
                  revealMiniPlayerForMusic();
                }
                setState(() {
                  _current = next;
                  _nameSurface();
                  if (next == 'music' && (cur == 'video' || cur == 'files')) {
                    _collapsed = false;
                  }
                });
                tabHome.go(next);
              },
              // The bar speaks the phone's language: Arabic on an Arabic
              // phone, English everywhere else. Only the labels change;
              // the layout stays as it is until the screens follow.
              items: [
                for (final id in visibleOrder)
                  NavItem(
                    _spec(id).item.icon,
                    _spec(id).item.selectedIcon,
                    AppStrings.resolve(WidgetsBinding
                                .instance.platformDispatcher.locale.languageCode)
                            .tabLabel(id) ??
                        _spec(id).item.label,
                  )
              ],
              // The bar slides out of the way; it is never replaced by a
              // button, so nothing about the page moves under his finger.
              collapsed: false,
              onExpand: () => setState(() => _collapsed = false),
              // The song bar shows on the Music tab only.
              player: sel != null
                  ? SelectionPill(actions: sel)
                  : (cur == 'music' || cur == 'yt')
                      ? const MiniPlayer()
                      : const SizedBox.shrink(),
              onLongPress: _customizeBar,
            );
          },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
