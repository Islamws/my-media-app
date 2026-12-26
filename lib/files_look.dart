part of 'file_manager_page.dart';

/// How the Files tab looks. Classic is the screen as it always was; the other
/// four give the main storage page its own home with the storage, the kinds
/// of files, the tools and the latest files. Explorer is a separate switch for
/// the inside of folders: the path as steps, the sort bar, folders as cards and
/// files marked by their type.
enum FilesLook {
  classic('Classic'),
  cleanLight('Clean light'),
  pureMono('Pure mono'),
  dashboard('Dashboard'),
  softGrey('Soft grey');

  final String label;
  const FilesLook(this.label);

  static FilesLook parse(String? name) => FilesLook.values
      .firstWhere((l) => l.name == name, orElse: () => FilesLook.classic);
}

/// The chosen look and the Explorer switch, kept in files_look.json.
class FilesLookStore extends ChangeNotifier {
  FilesLook _look = FilesLook.classic;
  bool _explorer = false;
  bool _loaded = false;

  FilesLook get look => _look;
  bool get explorer => _explorer;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        _look = FilesLook.parse(j['look'] as String?);
        _explorer = j['explorer'] == true;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/files_look.json');

  Future<void> set({FilesLook? look, bool? explorer}) async {
    _look = look ?? _look;
    _explorer = explorer ?? _explorer;
    notifyListeners();
    try {
      await (await _file()).writeAsString(
          jsonEncode({'look': _look.name, 'explorer': _explorer}));
    } catch (_) {}
  }
}

final filesLookStore = FilesLookStore();

/// The colours of one look.
class FilesPalette {
  final Color bg;
  final Color card;
  final Color fg;
  final Color mute;
  final Color tile;
  final Color accent;
  final Color line;
  final bool dark;
  const FilesPalette({
    required this.bg,
    required this.card,
    required this.fg,
    required this.mute,
    required this.tile,
    required this.accent,
    required this.line,
    this.dark = false,
  });

  static FilesPalette? of(FilesLook look) => switch (look) {
        FilesLook.classic => null,
        FilesLook.cleanLight => const FilesPalette(
            bg: Color(0xFFF7F7F8),
            card: Colors.white,
            fg: Color(0xFF16161A),
            mute: Color(0xFF8B8B93),
            tile: Color(0xFFECECEF),
            accent: Color(0xFF2F6FED),
            line: Color(0xFFF0F0F2)),
        FilesLook.pureMono => const FilesPalette(
            bg: Colors.black,
            card: Colors.black,
            fg: Color(0xFFEDEDED),
            mute: Color(0xFF7A7A7A),
            tile: Color(0xFF141414),
            accent: Color(0xFFEDEDED),
            line: Color(0xFF1F1F1F),
            dark: true),
        FilesLook.dashboard => const FilesPalette(
            bg: Color(0xFFEEF1F6),
            card: Colors.white,
            fg: Color(0xFF14213D),
            mute: Color(0xFF6B7790),
            tile: Color(0xFFE7EEF8),
            accent: Color(0xFF2F80ED),
            line: Color(0xFFE3E8F0)),
        FilesLook.softGrey => const FilesPalette(
            bg: Color(0xFFE9E9E9),
            card: Colors.white,
            fg: Color(0xFF1C1C1C),
            mute: Color(0xFF8D8D8D),
            tile: Color(0xFFF4F4F4),
            accent: Color(0xFF1C1C1C),
            line: Color(0xFFECECEC)),
      };

  /// The app's theme in this look's colours, for the whole Files page.
  ThemeData theme(ThemeData base) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: dark ? Brightness.dark : Brightness.light,
    ).copyWith(
      primary: accent,
      onPrimary: dark ? Colors.black : Colors.white,
      surface: bg,
      onSurface: fg,
      onSurfaceVariant: mute,
      surfaceContainerHighest: tile,
      surfaceContainerHigh: tile,
      outlineVariant: line,
    );
    final text = base.textTheme.apply(bodyColor: fg, displayColor: fg);
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardColor: card,
      dividerColor: line,
      textTheme: text.copyWith(
          bodySmall: text.bodySmall?.copyWith(color: mute)),
      iconTheme: IconThemeData(color: fg),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: bg,
        foregroundColor: fg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle:
            dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      listTileTheme: ListTileThemeData(textColor: fg, iconColor: mute),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: fg,
        foregroundColor: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );
  }
}

/// What the home page's buttons do; the page owns all of it.
class FilesHomeActions {
  final VoidCallback search;
  final void Function(String root) openRoot;
  final void Function(String path) openFile;
  final VoidCallback photos;
  final VoidCallback videos;
  final VoidCallback music;
  final VoidCallback documents;
  final VoidCallback downloads;
  final VoidCallback camera;
  final VoidCallback apps;
  final VoidCallback converter;
  final VoidCallback favourites;
  final VoidCallback private;
  final VoidCallback bin;
  final VoidCallback analyzer;
  final VoidCallback backup;
  const FilesHomeActions({
    required this.search,
    required this.openRoot,
    required this.openFile,
    required this.photos,
    required this.videos,
    required this.music,
    required this.documents,
    required this.downloads,
    required this.camera,
    required this.apps,
    required this.converter,
    required this.favourites,
    required this.private,
    required this.bin,
    required this.analyzer,
    required this.backup,
  });
}

const _storageInfo = MethodChannel('allinone/storage-info');

/// Total and free bytes of a drive, or null where the phone does not say.
Future<(int, int)?> driveSpace(String root) async {
  try {
    final v = await _storageInfo.invokeListMethod<int>('space', {'root': root});
    if (v != null && v.length == 2 && v[0] > 0) return (v[0], v[1]);
  } catch (_) {}
  return null;
}

/// The newest files in the folders people save things to, for "Recent".
Future<List<Entry>> recentFiles(String internal, {int count = 4}) async {
  final out = <Entry>[];
  for (final sub in const [
    'Download',
    'DCIM/Camera',
    'Documents',
    'Pictures/Screenshots',
    'Movies',
    'Music',
  ]) {
    final dir = Directory('$internal/$sub');
    try {
      if (!await dir.exists()) continue;
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || baseName(e.path).startsWith('.')) continue;
        try {
          final s = await e.stat();
          out.add(Entry(e.path, false, s.size, s.modified));
        } catch (_) {}
      }
    } catch (_) {}
  }
  out.sort((a, b) => b.modified.compareTo(a.modified));
  return out.take(count).toList();
}

/// One kind of file on the home page.
class _Cat {
  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;
  final Color tint;
  const _Cat(this.icon, this.label, this.detail, this.onTap, this.tint);
}

String _count(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// The Files home in one of the four new looks.
class FilesHome extends StatefulWidget {
  final FilesLook look;
  final FilesPalette palette;
  final List<String> roots;
  final String internal;
  final String Function(String root) rootName;
  final FilesHomeActions actions;
  const FilesHome({
    super.key,
    required this.look,
    required this.palette,
    required this.roots,
    required this.internal,
    required this.rootName,
    required this.actions,
  });

  @override
  State<FilesHome> createState() => _FilesHomeState();
}

class _FilesHomeState extends State<FilesHome> {
  final Map<String, (int, int)> _space = {};
  List<Entry> _recent = const [];

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(FilesHome old) {
    super.didUpdateWidget(old);
    if (old.roots.join() != widget.roots.join()) _read();
  }

  Future<void> _read() async {
    for (final r in widget.roots) {
      final s = await driveSpace(r);
      if (s != null && mounted) setState(() => _space[r] = s);
    }
    final recent = await recentFiles(widget.internal);
    if (mounted) setState(() => _recent = recent);
  }

  FilesPalette get p => widget.palette;
  FilesHomeActions get a => widget.actions;

  int _sum(Iterable<int> sizes) => sizes.fold(0, (x, y) => x + y);

  (int, int) get _photos {
    var n = 0, bytes = 0;
    for (final f in photoLibrary.folders) {
      n += f.photos.length;
      bytes += _sum(f.photos.map((e) => e.size));
    }
    return (n, bytes);
  }

  (int, int) get _videos => (
        videoLibrary.files.length,
        _sum(videoLibrary.files.map((v) => v.size))
      );

  (int, int) get _music => (
        musicLibrary.tracks.length,
        _sum(musicLibrary.tracks.map((t) => t.size))
      );

  List<_Cat> _cats() {
    final (pn, pb) = _photos;
    final (vn, vb) = _videos;
    final (mn, mb) = _music;
    String d(int n, int b) => n == 0 ? '' : '${_count(n)} · ${fmSize(b)}';
    return [
      _Cat(Icons.image_outlined, 'Images', d(pn, pb), a.photos,
          const Color(0xFF2F80ED)),
      _Cat(Icons.videocam_outlined, 'Videos', d(vn, vb), a.videos,
          const Color(0xFFE5486B)),
      _Cat(Icons.music_note_outlined, 'Music', d(mn, mb), a.music,
          const Color(0xFFC99300)),
      _Cat(Icons.description_outlined, 'Documents', '', a.documents,
          const Color(0xFF2B9A4B)),
      _Cat(Icons.download_outlined, 'Downloads', '', a.downloads,
          const Color(0xFF7A5AF8)),
      _Cat(Icons.android_outlined, 'Apps', '', a.apps,
          const Color(0xFF4A5568)),
      _Cat(Icons.photo_camera_outlined, 'Camera', '', a.camera,
          const Color(0xFFF76B15)),
      _Cat(Icons.transform, 'Converter', '', a.converter,
          const Color(0xFF0891B2)),
    ];
  }

  List<(IconData, String, VoidCallback)> get _tools => [
        (Icons.star_border, 'Favorites', a.favourites),
        (Icons.lock_outline, 'Private', a.private),
        (Icons.delete_outline, 'Bin', a.bin),
        (Icons.bar_chart, 'Analyzer', a.analyzer),
        (Icons.cloud_upload_outlined, 'Backup', a.backup),
      ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([photoLibrary, videoLibrary, musicLibrary]),
      builder: (context, _) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: switch (widget.look) {
          FilesLook.cleanLight => _clean(),
          FilesLook.pureMono => _mono(),
          FilesLook.dashboard => _dash(),
          FilesLook.softGrey => _grey(),
          FilesLook.classic => const SizedBox.shrink(),
        },
      ),
    );
  }

  // ------------------------------------------------------------ pieces

  TextStyle get _small => TextStyle(color: p.mute, fontSize: 12);

  Widget _searchField({double radius = 12, Color? color}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Material(
          color: color ?? p.tile,
          borderRadius: BorderRadius.circular(radius),
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: a.search,
            child: SizedBox(
              height: 46,
              child: Row(children: [
                const SizedBox(width: 14),
                Icon(Icons.search, size: 20, color: p.mute),
                const SizedBox(width: 8),
                Text(tr('Search files'), style: TextStyle(color: p.mute, fontSize: 15)),
              ]),
            ),
          ),
        ),
      );

  Widget _card(Widget child,
          {EdgeInsets padding = const EdgeInsets.all(14),
          double radius = 18,
          EdgeInsets margin = const EdgeInsets.fromLTRB(16, 12, 16, 0)}) =>
      Container(
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(radius),
          border: p.dark ? Border.all(color: p.line) : null,
          boxShadow: p.dark
              ? null
              : const [BoxShadow(color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: child,
      );

  Widget _section(String title, {VoidCallback? more}) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
        child: Row(children: [
          Expanded(
            child: Text(tr(title),
                style: TextStyle(
                    color: p.mute,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8)),
          ),
          if (more != null)
            GestureDetector(
              onTap: more,
              child: Text(tr('See all'), style: TextStyle(color: p.accent, fontSize: 13)),
            ),
        ]),
      );

  String _spaceLine(String root) {
    final s = _space[root];
    if (s == null) return widget.rootName(root);
    final (total, free) = s;
    return '${fmSize(total - free)} of ${fmSize(total)} used';
  }

  double? _usedShare(String root) {
    final s = _space[root];
    if (s == null) return null;
    return ((s.$1 - s.$2) / s.$1).clamp(0.0, 1.0);
  }

  /// The used part of the main drive, split into photos, videos, music and
  /// the rest, in their colours.
  Widget _splitBar({double height = 8}) {
    final s = _space[widget.internal];
    final total = s?.$1 ?? 0;
    final used = s == null ? 0 : s.$1 - s.$2;
    final parts = <(int, Color)>[
      (_photos.$2, const Color(0xFF2F6FED)),
      (_videos.$2, const Color(0xFFE2483D)),
      (_music.$2, const Color(0xFFF2A33A)),
    ];
    final known = _sum(parts.map((e) => e.$1));
    parts.add(((used - known).clamp(0, used), const Color(0xFF9AA0AD)));
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: total <= 0
            ? ColoredBox(color: p.tile)
            : Row(children: [
                for (final (bytes, color) in parts)
                  if (bytes > 0)
                    Expanded(
                        flex: (bytes * 1000 ~/ total).clamp(1, 1000),
                        child: ColoredBox(color: color)),
                Expanded(
                    flex: ((total - used) * 1000 ~/ total).clamp(1, 1000),
                    child: ColoredBox(color: p.tile)),
              ]),
      ),
    );
  }

  Widget _legend() => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(spacing: 12, runSpacing: 4, children: [
          for (final (name, color) in const [
            ('Photos', Color(0xFF2F6FED)),
            ('Videos', Color(0xFFE2483D)),
            ('Music', Color(0xFFF2A33A)),
            ('Other', Color(0xFF9AA0AD)),
          ])
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                      color: color, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 4),
              Text(name, style: _small.copyWith(fontSize: 11)),
            ]),
        ]),
      );

  Widget _recentRow(Entry e, {bool divider = true}) => InkWell(
        onTap: () => a.openFile(e.path),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
              border: divider ? Border(bottom: BorderSide(color: p.line)) : null),
          child: Row(children: [
            FileEntryIcon(entry: e, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.fg, fontSize: 14)),
                Text('${fmSize(e.size)} · ${_when(e.modified)}', style: _small),
              ]),
            ),
          ]),
        ),
      );

  String _when(DateTime d) {
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(d.year, d.month, d.day))
        .inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    if (days < 7) return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1];
    return '${d.day}/${d.month}/${d.year}';
  }

  Widget _recentSection() {
    if (_recent.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      _section(tr('RECENT')),
      _card(
        Column(children: [
          for (var i = 0; i < _recent.length; i++)
            _recentRow(_recent[i], divider: i < _recent.length - 1),
        ]),
        padding: const EdgeInsets.symmetric(vertical: 2),
        margin: const EdgeInsets.symmetric(horizontal: 16),
      ),
    ]);
  }

  Widget _foldersTitle() => _section(tr('ALL FOLDERS'));

  Widget _grid(List<Widget> children, int columns,
          {double ratio = 1, double gap = 10, EdgeInsets padding = EdgeInsets.zero}) =>
      Padding(
        padding: padding,
        child: GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          childAspectRatio: ratio,
          children: children,
        ),
      );

  // ------------------------------------------------------------ looks

  /// 1 · Clean light: search, a storage card with the split bar, the kinds
  /// as icons in four columns, and the latest files.
  Widget _clean() {
    final cats = _cats();
    return Column(children: [
      _searchField(),
      for (final r in widget.roots)
        GestureDetector(
          onTap: () => a.openRoot(r),
          child: _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.rootName(r),
                      style: TextStyle(color: p.fg, fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(_spaceLine(r), style: _small.copyWith(fontSize: 13)),
                ]),
              ),
              Icon(Icons.chevron_right, color: p.mute),
            ]),
            const SizedBox(height: 10),
            if (r == widget.internal) ...[
              _splitBar(),
              _legend(),
            ] else
              _thinBar(_usedShare(r)),
          ])),
        ),
      _grid([
        for (final c in cats)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: c.onTap,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1))],
                ),
                child: Icon(c.icon, color: const Color(0xFF3A3A44)),
              ),
              const SizedBox(height: 6),
              Text(tr(c.label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.fg, fontSize: 11.5)),
            ]),
          ),
      ], 4, ratio: 0.9, gap: 6, padding: const EdgeInsets.fromLTRB(16, 16, 16, 0)),
      _toolsRow(),
      _recentSection(),
      _foldersTitle(),
    ]);
  }

  Widget _thinBar(double? share, {double height = 4}) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: LinearProgressIndicator(
          value: share ?? 0,
          minHeight: height,
          color: p.fg,
          backgroundColor: p.tile,
        ),
      );

  Widget _toolsRow({bool boxed = false}) => Padding(
        padding: EdgeInsets.fromLTRB(16, boxed ? 10 : 14, 16, 0),
        child: Row(children: [
          for (final (icon, label, onTap) in _tools)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Material(
                  color: boxed ? Colors.transparent : p.card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: boxed ? BorderSide(color: p.line) : BorderSide.none,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Column(children: [
                        Icon(icon, size: 20, color: boxed ? p.mute : p.fg),
                        const SizedBox(height: 5),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(boxed ? label.toUpperCase() : label,
                              style: TextStyle(
                                  color: p.mute,
                                  fontSize: boxed ? 9.5 : 11,
                                  letterSpacing: boxed ? 1 : 0)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );

  /// 2 · Pure mono: a ring for the storage, the kinds as quiet rows with
  /// their numbers, and the tools in thin boxes. Black, white and grey only.
  Widget _mono() {
    final share = _usedShare(widget.internal);
    final sd = widget.roots.where((r) => r != widget.internal);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
        child: GestureDetector(
          onTap: () => a.openRoot(widget.internal),
          child: Row(children: [
            SizedBox(
              width: 84,
              height: 84,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: share ?? 0,
                    strokeWidth: 3,
                    color: p.fg,
                    backgroundColor: const Color(0xFF222222),
                  ),
                ),
                Text(share == null ? '—' : '${(share * 100).round()}%',
                    style: TextStyle(color: p.fg, fontSize: 18, fontWeight: FontWeight.w300)),
              ]),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Internal storage'), style: TextStyle(color: p.fg, fontSize: 15)),
                const SizedBox(height: 4),
                Text(_freeLine(widget.internal), style: _small.copyWith(fontSize: 13)),
                for (final r in sd)
                  GestureDetector(
                    onTap: () => a.openRoot(r),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(children: [
                        Icon(Icons.sd_card_outlined, size: 13, color: p.mute),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text('${widget.rootName(r)} · ${_freeOnly(r)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _small.copyWith(fontSize: 13)),
                        ),
                      ]),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 4),
        child: Divider(color: p.line, height: 1),
      ),
      for (final c in _cats().take(6))
        InkWell(
          onTap: c.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
            child: Row(children: [
              Icon(c.icon, size: 21, color: const Color(0xFF9A9A9A)),
              const SizedBox(width: 16),
              Expanded(child: Text(tr(c.label), style: TextStyle(color: p.fg, fontSize: 15))),
              Text(c.detail.replaceAll(' · ', '\n'),
                  textAlign: TextAlign.right,
                  style: const TextStyle(color: Color(0xFF6C6C6C), fontSize: 12)),
            ]),
          ),
        ),
      _toolsRow(boxed: true),
      _foldersTitle(),
    ]);
  }

  String _freeLine(String root) {
    final s = _space[root];
    if (s == null) return '';
    return '${fmSize(s.$1 - s.$2)} used · ${fmSize(s.$2)} free';
  }

  String _freeOnly(String root) {
    final s = _space[root];
    return s == null ? '' : '${fmSize(s.$2)} free';
  }

  /// 3 · Dashboard: a navy header with the storage ring, the tools as cards
  /// over its edge, the kinds as tinted cards and the latest files.
  Widget _dash() {
    final share = _usedShare(widget.internal);
    final s = _space[widget.internal];
    const navy = Color(0xFF1D3557);
    return Column(children: [
      Stack(clipBehavior: Clip.none, children: [
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 70),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [navy, Color(0xFF14213D)],
            ),
            borderRadius: BorderRadius.circular(26),
          ),
          child: Row(children: [
            SizedBox(
              width: 96,
              height: 96,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: share ?? 0,
                    strokeWidth: 11,
                    color: const Color(0xFF7CC4FF),
                    backgroundColor: Colors.white.withValues(alpha: 0.15),
                  ),
                ),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(share == null ? '—' : '${(share * 100).round()}%',
                      style: const TextStyle(
                          color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                  Text(tr('USED'),
                      style: TextStyle(color: Colors.white70, fontSize: 9)),
                ]),
              ]),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s == null ? 'Internal storage' : '${fmSize(s.$1 - s.$2)} of ${fmSize(s.$1)}',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                    [
                      if (s != null) '${fmSize(s.$2)} free',
                      for (final r in widget.roots.where((r) => r != widget.internal))
                        'SD ${_freeOnly(r)}',
                    ].join(' · '),
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: a.analyzer,
                  child: Text(tr('Find what takes space ›'),
                      style: TextStyle(color: Color(0xFF7CC4FF), fontSize: 13)),
                ),
              ]),
            ),
          ]),
        ),
      ]),
      Transform.translate(
        offset: const Offset(0, -52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Row(children: [
            for (final (icon, label, onTap) in _tools.where((t) => t.$2 != 'Favorites'))
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Material(
                    color: Colors.white,
                    elevation: 3,
                    shadowColor: const Color(0x2214213D),
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: onTap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(children: [
                          Icon(icon, color: navy, size: 22),
                          const SizedBox(height: 6),
                          Text(tr(label), style: const TextStyle(color: Color(0xFF14213D), fontSize: 11)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
      Transform.translate(
        offset: const Offset(0, -40),
        child: Column(children: [
          _grid([
            for (final c in _cats())
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: c.onTap,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: c.tint.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(c.icon, color: c.tint, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr(c.label),
                                maxLines: 1,
                                style: const TextStyle(
                                    color: Color(0xFF14213D),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600)),
                            if (c.detail.isNotEmpty)
                              Text(c.detail,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _small.copyWith(fontSize: 11)),
                          ],
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
          ], 2, ratio: 2.6, padding: const EdgeInsets.symmetric(horizontal: 16)),
          _recentSection(),
          _foldersTitle(),
        ]),
      ),
    ]);
  }

  /// 5 · Soft grey: a round search, every drive with a thin bar, the kinds
  /// in a card, the tools in a card and the latest files, on light grey.
  Widget _grey() {
    return Column(children: [
      _searchField(radius: 23, color: Colors.white),
      _card(
        Column(children: [
          for (final r in widget.roots)
            InkWell(
              onTap: () => a.openRoot(r),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(children: [
                  Icon(r == widget.internal ? Icons.smartphone : Icons.sd_card_outlined,
                      color: p.fg),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.rootName(r), style: TextStyle(color: p.fg, fontSize: 14)),
                      Text(_freeOf(r), style: _small),
                      const SizedBox(height: 6),
                      _thinBar(_usedShare(r)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right, color: p.mute, size: 20),
                ]),
              ),
            ),
        ]),
        radius: 22,
      ),
      _card(
        _grid([
          for (final c in _cats().take(6))
            Material(
              color: p.tile,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: c.onTap,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(c.icon, color: p.fg, size: 22),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr(c.label),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.fg, fontSize: 12.5)),
                        Text(c.detail.isEmpty ? ' ' : c.detail.split(' · ').last,
                            maxLines: 1, style: _small.copyWith(fontSize: 11)),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
        ], 3, ratio: 1.05, gap: 8),
        radius: 22,
      ),
      _card(
        Row(children: [
          for (final (icon, label, onTap) in _tools)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(children: [
                    Icon(icon, size: 21, color: const Color(0xFF444444)),
                    const SizedBox(height: 5),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(tr(label),
                          style: const TextStyle(color: Color(0xFF555555), fontSize: 11)),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
        radius: 22,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      ),
      if (_recent.isNotEmpty)
        _card(
          Column(children: [
            for (var i = 0; i < _recent.length; i++)
              _recentRow(_recent[i], divider: i < _recent.length - 1),
          ]),
          radius: 22,
          padding: const EdgeInsets.symmetric(vertical: 4),
        ),
      _foldersTitle(),
    ]);
  }

  String _freeOf(String root) {
    final s = _space[root];
    return s == null ? '' : '${fmSize(s.$2)} free of ${fmSize(s.$1)}';
  }
}

// ---------------------------------------------------------------- Explorer

/// The colour and the short name on a file's badge in Explorer.
(Color, String) badgeOf(Entry e) {
  final dot = e.name.lastIndexOf('.');
  final ext = dot < 0 ? '' : e.name.substring(dot + 1).toUpperCase();
  final short = ext.length > 4 ? ext.substring(0, 4) : ext;
  return switch (e.kind) {
    Kind.pdf => (const Color(0xFFE5484D), short),
    Kind.doc => (const Color(0xFF2F6FED), short),
    Kind.sheet => (const Color(0xFF30A46C), short),
    Kind.slides => (const Color(0xFFF76B15), short),
    Kind.text => (const Color(0xFF6E7681), short),
    Kind.archive => (const Color(0xFF8B8B93), short),
    Kind.apk => (const Color(0xFF30A46C), 'APK'),
    Kind.audio => (const Color(0xFFF76B15), short),
    Kind.video => (const Color(0xFF6E56CF), short),
    Kind.image => (const Color(0xFFE2A336), short),
    _ => (const Color(0xFF8B8B93), short),
  };
}

/// A rounded square in the file type's colour with its extension, or the
/// picture itself for photos and videos.
class FileTypeBadge extends StatelessWidget {
  final Entry entry;
  final double size;
  const FileTypeBadge({super.key, required this.entry, this.size = 44});

  @override
  Widget build(BuildContext context) {
    if (entry.kind == Kind.image || entry.kind == Kind.video) {
      return FileEntryIcon(entry: entry, size: size);
    }
    final (color, label) = badgeOf(entry);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.bottomCenter,
      padding: EdgeInsets.only(bottom: size * 0.1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.23),
      ),
      child: Text(tr(label),
          style: TextStyle(
              color: Colors.white,
              fontSize: size * 0.2,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3)),
    );
  }
}

/// The path as steps you can tap: the drive, then every folder down to here.
class FilesCrumbs extends StatelessWidget {
  final List<(String, String)> steps; // label, path
  final void Function(String path) onTap;
  const FilesCrumbs({super.key, required this.steps, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        reverse: true,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        itemCount: steps.length,
        separatorBuilder: (_, __) => Icon(Icons.chevron_right, size: 16, color: scheme.onSurfaceVariant),
        itemBuilder: (_, i) {
          final (label, path) = steps[steps.length - 1 - i];
          final last = i == 0;
          return Material(
            color: last ? scheme.onSurface : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: last ? null : () => onTap(path),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Center(
                  child: Text(tr(label),
                      style: TextStyle(
                          fontSize: 12.5,
                          color: last ? scheme.surface : scheme.onSurfaceVariant)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A folder as a card in Explorer.
class FolderCard extends StatelessWidget {
  final Entry entry;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const FolderCard({
    super.key,
    required this.entry,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.22)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(selected ? Icons.check_circle : Icons.folder_outlined,
                  size: 26, color: const Color(0xFF4A5BD4)),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurface)),
                Text(fmDate(entry.modified).split(' ').first,
                    maxLines: 1,
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Picks the Files look and turns Explorer on or off.
Future<void> showFilesLookPicker(BuildContext context) {
  return showGlassSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ListenableBuilder(
        listenable: filesLookStore,
        builder: (context, _) => SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(tr('Files look'),
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ),
            for (final look in FilesLook.values)
              ListTile(
                leading: Icon(switch (look) {
                  FilesLook.classic => Icons.folder_outlined,
                  FilesLook.cleanLight => Icons.light_mode_outlined,
                  FilesLook.pureMono => Icons.contrast,
                  FilesLook.dashboard => Icons.dashboard_outlined,
                  FilesLook.softGrey => Icons.filter_b_and_w_outlined,
                }),
                title: Text(look.label),
                trailing: filesLookStore.look == look ? const Icon(Icons.check_rounded) : null,
                onTap: () => filesLookStore.set(look: look),
              ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.account_tree_outlined),
              title: Text(tr('Explorer folders')),
              subtitle: Text(tr('The path as steps, folders as cards, files by type')),
              value: filesLookStore.explorer,
              onChanged: (on) => filesLookStore.set(explorer: on),
            ),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    ),
  );
}
