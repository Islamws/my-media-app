import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'library.dart';

/// Stops the music after a while, or at the end of the song playing now.
/// The volume goes down over a few seconds instead of cutting off.
class SleepTimer extends ChangeNotifier {
  Timer? _timer;
  DateTime? _endsAt;
  bool _atEndOfTrack = false;
  int? _startedAtIndex;
  StreamSubscription<PlayerState>? _watch;

  bool get active => _timer != null || _atEndOfTrack;
  bool get stopsAtEndOfTrack => _atEndOfTrack;
  DateTime? get endsAt => _endsAt;

  Duration get remaining {
    final end = _endsAt;
    if (end == null) return Duration.zero;
    final left = end.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  void start(Duration d) {
    _clear();
    _endsAt = DateTime.now().add(d);
    _timer = Timer(d, _fire);
    notifyListeners();
  }

  /// Stops when the song that is playing now finishes.
  void stopAtEndOfTrack() {
    _clear();
    _atEndOfTrack = true;
    _startedAtIndex = player.currentIndex;
    _watch = player.playerStateStream.listen((state) {
      if (!_atEndOfTrack) return;
      final movedOn = player.currentIndex != _startedAtIndex;
      if (state.processingState == ProcessingState.completed || movedOn) {
        unawaited(_finish());
      }
    });
    notifyListeners();
  }

  void cancel() {
    if (!active) return;
    _clear();
    notifyListeners();
  }

  void _clear() {
    _timer?.cancel();
    _timer = null;
    _endsAt = null;
    _atEndOfTrack = false;
    _startedAtIndex = null;
    _watch?.cancel();
    _watch = null;
  }

  void _fire() {
    _clear();
    notifyListeners();
    unawaited(_finish());
  }

  /// Fades the music out, then pauses it.
  Future<void> _finish() async {
    final start = player.volume;
    try {
      for (var step = 1; step <= 10; step++) {
        await player.setVolume(start * (1 - step / 10));
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } catch (_) {}
    try {
      await player.pause();
    } catch (_) {}
    try {
      await player.setVolume(start);
    } catch (_) {}
    _clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }
}

final SleepTimer sleepTimer = SleepTimer();
