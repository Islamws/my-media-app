import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app_language.dart' show tr;
import 'library.dart' show player;

/// Sound choices for the music player that go beyond the equalizer. Every one
/// starts off, so playback sounds as it always did until he turns one on.
class MusicSound extends ChangeNotifier {
  /// Quiet songs are lifted and loud ones held back, so a playlist plays at
  /// about one level (Android's dynamics processing, Android 9 and newer).
  bool evenVolume = false;

  /// Seconds the end of a song fades out and the next one fades in. 0 is off.
  int fadeSeconds = 0;

  /// Quiet stretches are skipped (good for podcasts and recorded talks).
  bool skipSilence = false;

  /// Set when the phone refused the even-volume effect.
  bool evenVolumeUnsupported = false;

  static const fadeChoices = [0, 2, 4, 6, 8];

  File? _file;

  Map<String, Object> toJson() =>
      {'evenVolume': evenVolume, 'fadeSeconds': fadeSeconds, 'skipSilence': skipSilence};

  void fromJson(Map raw) {
    evenVolume = raw['evenVolume'] == true;
    final f = raw['fadeSeconds'];
    fadeSeconds = f is int && fadeChoices.contains(f) ? f : 0;
    skipSilence = raw['skipSilence'] == true;
  }

  Future<void> load() async {
    try {
      _file = File('${(await getApplicationSupportDirectory()).path}/music_sound.json');
      if (await _file!.exists()) {
        fromJson(jsonDecode(await _file!.readAsString()) as Map);
      }
    } catch (_) {/* A bad file just means the defaults. */}
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()));
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<void> setEvenVolume(bool on) async {
    evenVolume = on;
    notifyListeners();
    await _applyLevel();
    unawaited(_save());
  }

  void setFade(int seconds) {
    fadeSeconds = seconds;
    if (seconds == 0) _restoreVolume();
    notifyListeners();
    unawaited(_save());
  }

  Future<void> setSkipSilence(bool on) async {
    skipSilence = on;
    notifyListeners();
    try {
      await player.setSkipSilenceEnabled(on);
    } catch (_) {}
    unawaited(_save());
  }

  // ---- even volume -------------------------------------------------------

  static const _channel = MethodChannel('allinone/music-equalizer');
  int? _session;

  Future<void> _applyLevel() async {
    final session = _session ?? 0;
    // Nothing is asked of Android until he has turned it on.
    if (!evenVolume && !_levelTouched) return;
    _levelTouched = true;
    try {
      final ok = await _channel.invokeMethod<bool>(
          'level', {'session': session, 'on': evenVolume});
      evenVolumeUnsupported = evenVolume && session > 0 && ok != true;
    } catch (_) {
      evenVolumeUnsupported = evenVolume && session > 0;
    }
    notifyListeners();
  }

  bool _levelTouched = false;

  // ---- fade between songs ------------------------------------------------

  bool _fading = false;
  double _lastSet = 1;

  void _onPosition(Duration position) {
    final seconds = fadeSeconds;
    if (seconds == 0) return;
    final v = fadeVolume(
      position: position,
      duration: player.duration,
      seconds: seconds,
    );
    if ((v - _lastSet).abs() < 0.03 && !(v == 1 && _lastSet != 1)) return;
    _fading = v < 1;
    _lastSet = v;
    unawaited(player.setVolume(v).catchError((_) {}));
  }

  void _restoreVolume() {
    if (!_fading && _lastSet == 1) return;
    _fading = false;
    _lastSet = 1;
    unawaited(player.setVolume(1).catchError((_) {}));
  }

  bool _started = false;

  /// Hooks the choices to the player. Called once when the app starts.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await load();
    if (skipSilence) {
      try {
        await player.setSkipSilenceEnabled(true);
      } catch (_) {}
    }
    if (Platform.isAndroid) {
      player.androidAudioSessionIdStream.listen((s) {
        _session = s;
        unawaited(_applyLevel());
      });
    }
    player
        .createPositionStream(
            minPeriod: const Duration(milliseconds: 150),
            maxPeriod: const Duration(milliseconds: 300))
        .listen(_onPosition);
  }
}

/// The volume (0..1) a song plays at [position] when its start and end fade
/// over [seconds]. Live streams, which have no length, never fade out.
double fadeVolume({
  required Duration position,
  required Duration? duration,
  required int seconds,
}) {
  if (seconds <= 0) return 1;
  final span = seconds * 1000.0;
  final total = duration?.inMilliseconds ?? 0;
  // A song shorter than both fades together plays without them.
  if (total > 0 && total < span * 3) return 1;
  final ms = position.inMilliseconds.toDouble();
  var v = 1.0;
  // Fade in only over the first half of the span, so a song is heard quickly.
  final inSpan = span / 2;
  if (ms < inSpan) v = ms / inSpan;
  if (total > 0) {
    final left = total - ms;
    if (left < span) v = v < left / span ? v : left / span;
  }
  return v.clamp(0.0, 1.0);
}

final musicSound = MusicSound();

void startMusicSound() => unawaited(musicSound.start());

/// The sound choices, shown under the equalizer.
class MusicSoundSettings extends StatelessWidget {
  const MusicSoundSettings({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: musicSound,
        builder: (context, _) {
          final s = musicSound;
          final t = Theme.of(context).textTheme;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              Text(tr('Sound'), style: t.titleMedium),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Even volume')),
                subtitle: Text(s.evenVolumeUnsupported
                    ? tr('This phone does not offer it.')
                    : tr('Quiet songs louder, loud songs softer, so they play at one level.')),
                value: s.evenVolume,
                onChanged: (x) => s.setEvenVolume(x),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Skip silence')),
                subtitle: Text(tr('Jumps over quiet stretches, good for podcasts and talks.')),
                value: s.skipSilence,
                onChanged: (x) => s.setSkipSilence(x),
              ),
              const SizedBox(height: 8),
              Text(tr('Fade between songs'), style: t.bodyLarge),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final sec in MusicSound.fadeChoices)
                  ChoiceChip(
                    label: Text(sec == 0 ? tr('Off') : '$sec ${tr('sec')}'),
                    selected: s.fadeSeconds == sec,
                    onSelected: (_) => s.setFade(sec),
                  ),
              ]),
            ],
          );
        },
      );
}
