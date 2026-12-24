import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'resume_store.dart' show DebugLog;

/// Notices when the app is on screen but has stopped drawing.
///
/// A black screen is not a crash: nothing throws, the process stays alive, and
/// the Report sheet on the next launch has no way of knowing it happened. This
/// writes the moment into the saved log - how long the screen was frozen and
/// when it came back - so the next report can name it.
///
/// It asks for one frame every [tick] and only complains when that frame never
/// arrives. A screen that is simply sitting still still answers a frame
/// request, so an idle page is never called frozen.
class FrameWatch with WidgetsBindingObserver {
  final Duration quiet;
  final Duration tick;
  Timer? _timer;
  DateTime? _asked;
  bool _stuck = false;
  DateTime? _stuckAt;
  bool _foreground = true;
  DateTime? _resumedAt;
  Timer? _resumeCheck;
  Timer? _recoverCheck;
  bool _recovered = false;

  /// Last resort when no frame arrives after coming back: rebuild the app
  /// tree (wired to the same restart the error screen offers), so a black
  /// surface is escaped without closing the app.
  final void Function()? onRecover;

  FrameWatch({
    this.quiet = const Duration(seconds: 10),
    this.tick = const Duration(seconds: 15),
    this.onRecover,
  });

  static FrameWatch? _instance;

  /// Starts watching. Calling it twice does nothing.
  static void start({void Function()? onRecover}) {
    if (_instance != null) return;
    final w = _instance = FrameWatch(onRecover: onRecover);
    WidgetsBinding.instance.addObserver(w);
    SchedulerBinding.instance.addPersistentFrameCallback((_) => w._drew());
    w._timer = Timer.periodic(w.tick, (_) => w._check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _cameBack();
    if (!_foreground) {
      // The screen is off or another app is in front: not a frozen screen.
      _stuck = false;
      _stuckAt = null;
      _asked = null;
      _resumeCheck?.cancel();
      _recoverCheck?.cancel();
    }
  }

  /// Back in front: a frame is forced at once, since a surface Android gave
  /// back can stay black until something asks for one. If none has come
  /// after three seconds it is asked for again, and the log says so.
  void _cameBack() {
    _resumedAt = DateTime.now();
    _recovered = false;
    SchedulerBinding.instance.scheduleForcedFrame();
    _resumeCheck?.cancel();
    _resumeCheck = Timer(const Duration(seconds: 3), () {
      if (_resumedAt == null || !_foreground) return;
      DebugLog.add('screen: nothing drawn 3s after coming back '
          '(${_clock(_resumedAt!)}), asking again');
      SchedulerBinding.instance.scheduleForcedFrame();
    });
    // Still nothing after six seconds is the black screen he could only
    // escape by closing the app. Rebuild the tree once instead: the same
    // fresh start the error screen's Try again gives, without the close.
    _recoverCheck?.cancel();
    _recoverCheck = Timer(const Duration(seconds: 6), () {
      if (_resumedAt == null || !_foreground || _recovered) return;
      _recovered = true;
      DebugLog.add('screen: nothing drawn 6s after coming back, '
          'rebuilding the app instead of staying black');
      SchedulerBinding.instance.scheduleForcedFrame();
      onRecover?.call();
    });
  }

  void _drew() {
    if (_resumedAt != null) {
      _resumedAt = null;
      _resumeCheck?.cancel();
      _recoverCheck?.cancel();
    }
    final asked = _asked;
    if (asked == null) return;
    _asked = null;
    if (_stuck) {
      final forSeconds = DateTime.now().difference(_stuckAt!).inSeconds;
      DebugLog.add('screen: drawing again after ${forSeconds}s');
      _stuck = false;
      _stuckAt = null;
    }
  }

  void _check() {
    if (!_foreground) return;
    final asked = _asked;
    if (asked != null && !_stuck) {
      final waited = DateTime.now().difference(asked);
      if (waited >= quiet) {
        _stuck = true;
        _stuckAt = DateTime.now();
        DebugLog.add('screen: nothing drawn for ${waited.inSeconds}s - the '
            'screen is frozen (${_clock(_stuckAt!)})');
        SchedulerBinding.instance.scheduleForcedFrame();
      }
    }
    if (_stuck) return; // still frozen; keep the first note only
    _asked = DateTime.now();
    SchedulerBinding.instance.scheduleFrame();
  }

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  void dispose() {
    _timer?.cancel();
    _resumeCheck?.cancel();
    _recoverCheck?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (identical(_instance, this)) _instance = null;
  }
}
