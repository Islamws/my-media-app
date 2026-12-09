import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'music_page.dart';
import 'package:media_kit/media_kit.dart';
import 'video_page.dart';
import 'photos_page.dart';
import 'nav_bar.dart';
import 'search_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.islamws.all_in_one.audio',
    androidNotificationChannelName: 'Audio playback',
    androidNotificationOngoing: true,
  );
  runApp(const AllInOneApp());
}

class AllInOneApp extends StatelessWidget {
  const AllInOneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'All in One',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.deepPurple,
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    musicNav.addListener(_refresh);
  }

  @override
  void dispose() {
    musicNav.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  static const _titles = ['Music', 'Video', 'Photos', 'YouTube Music'];

  Widget _soon(String name) => Center(
        child: Text(
          '$name - coming soon',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // On the Music tab the bar shows where you are (main/Music/...) and
        // the music controls, so the page below gets the whole screen.
        leading: _index == 0 && !musicNav.atRoot
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: musicNav.back,
              )
            : null,
        title: _index == 0 ? const MusicBarTitle() : Text(_titles[_index]),
        actions: [
          if (_index == 0) ...musicBarActions(context),
          IconButton(
            icon: const Icon(Icons.folder_open),
            tooltip: 'File Manager',
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('File Manager - coming soon')),
              );
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: [
          MusicPage(isActive: _index == 0),
          VideoPage(isActive: _index == 1), 
          PhotosPage(isActive: _index == 2),
          _soon('YouTube Music'),
        ],
      ),
      // Let pages scroll behind the floating bar so its frosted glass
      // has something to blur.
      extendBody: true,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: const MiniPlayer(),
              ),
            ),
            FloatingNavBar(
              selected: _index,
              onSelect: (i) => setState(() => _index = i),
              items: const [
                NavItem(Icons.music_note_outlined, Icons.music_note, 'Music'),
                NavItem(Icons.movie_outlined, Icons.movie, 'Video'),
                NavItem(Icons.photo_outlined, Icons.photo, 'Photos'),
                NavItem(Icons.play_circle_outline, Icons.play_circle, 'YT Music'),
              ],
              actionIcon: Icons.search,
              actionTooltip: 'Search',
              onAction: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SearchPage()),
              ),
            ),
          ],
        ),
      ),
    );
  }
} 
