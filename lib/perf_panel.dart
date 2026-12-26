import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'photo_display.dart';
import 'app_language.dart' show tr;

/// Whether the hidden performance panel is showing. Nothing on screen changes
/// while this is false.
final ValueNotifier<bool> perfPanelOpen = ValueNotifier<bool>(false);

/// The screen being scrolled right now, for the panel to name.
final ValueNotifier<String> perfSurface = ValueNotifier<String>('—');

/// What the panel knows about the last few seconds of frames.
class PerfStats extends ChangeNotifier {
  static const window = Duration(seconds: 4);

  final List<FrameTiming> _frames = [];
  int jankCount = 0; // frames over 16.7 ms of build or raster
  int worstBuildUs = 0;
  int worstRasterUs = 0;
  int decodes = 0;
  String _appVersion = '';
  String _androidSdk = '';
  ({double width, double height, double dpr})? _screenSize;

  void setEnvironment({
    required String appVersion,
    required String androidSdk,
    required ({double width, double height, double dpr})? screen,
  }) {
    _appVersion = appVersion;
    _androidSdk = androidSdk;
    _screenSize = screen;
  }


  void addFrame(FrameTiming timing) {
    _frames.add(timing);
    // Roughly the last few seconds of frames at 60 per second.
    if (_frames.length > 240) _frames.removeRange(0, _frames.length - 240);
    final build = timing.buildDuration.inMicroseconds;
    final raster = timing.rasterDuration.inMicroseconds;
    worstBuildUs = math.max(worstBuildUs, build);
    worstRasterUs = math.max(worstRasterUs, raster);
    if (build > 16700 || raster > 16700) jankCount++;
    notifyListeners();
  }

  double get averageBuildMs {
    if (_frames.isEmpty) return 0;
    final total = _frames.fold<int>(
        0, (sum, f) => sum + f.buildDuration.inMicroseconds);
    return total / _frames.length / 1000;
  }

  double get averageRasterMs {
    if (_frames.isEmpty) return 0;
    final total = _frames.fold<int>(
        0, (sum, f) => sum + f.rasterDuration.inMicroseconds);
    return total / _frames.length / 1000;
  }

  double get worstBuildMs => worstBuildUs / 1000;
  double get worstRasterMs => worstRasterUs / 1000;
  int get frameCount => _frames.length;

  /// Repaints the panel (the image cache numbers change without a frame).
  void refresh() => notifyListeners();

  void reset() {
    _frames.clear();
    jankCount = 0;
    worstBuildUs = 0;
    worstRasterUs = 0;
    decodes = 0;
    notifyListeners();
  }

  /// The exact text the Copy button puts on the clipboard: the build, the
  /// Android version and a coarse device class, aggregate frame timings, and
  /// the picture cache numbers. No file names, paths, titles, addresses or
  /// device identifiers ever go in here.
  String report() {
    final cache = PaintingBinding.instance.imageCache;
    final builds = [for (final f in _frames) f.buildDuration.inMicroseconds]
      ..sort();
    final rasters = [for (final f in _frames) f.rasterDuration.inMicroseconds]
      ..sort();
    int p95(List<int> values) => values.isEmpty
        ? 0
        : values[math.min(values.length - 1, (values.length * 0.95).floor())];
    final missed = _frames.isEmpty
        ? 0
        : (jankCount * 100 / _frames.length).round();
    final slow = jankCount;
    return [
      'Mediora scroll report',
      'build: ${_appVersion.isEmpty ? 'unknown' : _appVersion}',
      'Android: SDK ${_androidSdk.isEmpty ? 'unknown' : _androidSdk}'
          ' · ${_deviceClass()}',
      'frames: ${_frames.length} · slow frames: $slow ($missed%)',
      'build p95: ${(p95(builds) / 1000).toStringAsFixed(1)} ms',
      'raster p95: ${(p95(rasters) / 1000).toStringAsFixed(1)} ms',
      'worst build: ${(worstBuildUs / 1000).toStringAsFixed(1)} ms · '
          'worst raster: ${(worstRasterUs / 1000).toStringAsFixed(1)} ms',
      'picture decodes: $decodes · cache hits: $photoCacheHits',
      'image cache: ${cache.currentSize} of ${cache.maximumSize} pictures, '
          '${(cache.currentSizeBytes / (1024 * 1024)).round()} of '
          '${(cache.maximumSizeBytes / (1024 * 1024)).round()} MB',
    ].join('\n');
  }

  /// A coarse class, never the phone's name or any identifier.
  String _deviceClass() {
    final cores = Platform.numberOfProcessors;
    final size = _screenSize;
    final bits = <String>[
      if (cores > 0) '$cores cores',
      if (size != null)
        '${size.width.round()}x${size.height.round()} @${size.dpr.toStringAsFixed(1)}x',
    ];
    return bits.isEmpty ? 'device class unknown' : bits.join(' · ');
  }

}

final perfStats = PerfStats();

/// Watches frame timings for the panel. Started once, at the app root.
class PerfWatcher extends StatefulWidget {
  final Widget child;
  const PerfWatcher({super.key, required this.child});

  @override
  State<PerfWatcher> createState() => _PerfWatcherState();
}

class _PerfWatcherState extends State<PerfWatcher> {
  Timer? _tick;
  bool _envSet = false;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      _appVersion = '${info.version} (build ${info.buildNumber})';
      _applyEnv();
    }).catchError((Object _) {});
    _androidSdk = _androidVersion();
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final timing in timings) {
        perfStats.addFrame(timing);
      }
      perfStats.decodes = photoDecodeCount;
    });
    // Keeps the cache numbers fresh while the panel is open.
    _tick = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (perfPanelOpen.value) perfStats.refresh();
    });
  }

  String _appVersion = '';
  String _androidSdk = '';

  /// "Android 13 (API 33)" without anything that could name the phone.
  String _androidVersion() {
    final raw = Platform.operatingSystemVersion;
    final match = RegExp(r'Android[^,;)]*').firstMatch(raw);
    return match?.group(0)?.trim() ?? 'Android';
  }

  void _applyEnv() {
    perfStats.setEnvironment(
      appVersion: _appVersion,
      androidSdk: _androidSdk,
      screen: _screen,
    );
  }

  ({double width, double height, double dpr})? _screen;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_envSet) {
      final size = MediaQuery.sizeOf(context);
      _screen = (width: size.width, height: size.height, dpr: MediaQuery.devicePixelRatioOf(context));
      _envSet = true;
      _applyEnv();
    }
    return widget.child;
  }
}

/// The hidden panel itself. It only exists on screen when opened.
class PerfPanel extends StatelessWidget {
  const PerfPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: perfPanelOpen,
      builder: (context, open, _) {
        if (!open) return const SizedBox.shrink();
        return Positioned.fill(
          child: IgnorePointer(
            ignoring: false,
            child: Align(
              alignment: Alignment.topLeft,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(left: 8, top: 8),
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                      child: ListenableBuilder(
                        listenable: Listenable.merge([perfStats, perfSurface]),
                        builder: (context, _) {
                          final cache = PaintingBinding.instance.imageCache;
                          final style = const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              height: 1.45,
                              fontFeatures: [FontFeature.tabularFigures()]);
                          String ms(double v) => v.toStringAsFixed(1);
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(perfSurface.value,
                                  style: style.copyWith(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12)),
                              Text(
                                  tr('build  ${ms(perfStats.averageBuildMs)} ms  ·  worst ${ms(perfStats.worstBuildMs)}'),
                                  style: style),
                              Text(
                                  tr('raster ${ms(perfStats.averageRasterMs)} ms  ·  worst ${ms(perfStats.worstRasterMs)}'),
                                  style: style),
                              Text(
                                  tr('slow frames ${perfStats.jankCount} of ${perfStats.frameCount}'),
                                  style: style),
                              Text(
                                  tr('decodes ${perfStats.decodes}  ·  cache hits $photoCacheHits'),
                                  style: style),
                              Text(
                                  'cache ${cache.currentSize}/${cache.maximumSize} '
                                  '(${(cache.currentSizeBytes / (1024 * 1024)).toStringAsFixed(0)}'
                                  '/${(cache.maximumSizeBytes / (1024 * 1024)).round()} MB)',
                                  style: style),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const _CopyButton(),
                                  TextButton(
                                    onPressed: perfStats.reset,
                                    style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        minimumSize: const Size(0, 30)),
                                    child: Text(tr('Reset'),
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                  TextButton(
                                    onPressed: () => perfPanelOpen.value = false,
                                    style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        minimumSize: const Size(0, 30)),
                                    child: Text(tr('Hide'),
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Copies the report and says so on the button itself, so it works whether or
/// not the panel happens to sit under a Scaffold.
class _CopyButton extends StatefulWidget {
  const _CopyButton();

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    final report = perfStats.report();
    // Show exactly what will leave the phone first.
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('This is what will be copied')),
        content: SingleChildScrollView(
          child: SelectableText(report,
              style: const TextStyle(fontSize: 12, height: 1.45)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Copy'))),
        ],
      ),
    );
    if (go != true || !mounted) return;
    // Not awaited: the button answers straight away even if the clipboard is
    // slow, and a failure there must not lose the report the user just asked
    // for.
    unawaited(Clipboard.setData(ClipboardData(text: report))
        .catchError((Object _) {}));
    if (!mounted) return;
    setState(() => _copied = true);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: _copy,
      style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          minimumSize: const Size(0, 30)),
      child: Text(_copied ? 'Copied' : 'Copy report',
          style: const TextStyle(fontSize: 11)),
    );
  }
}
