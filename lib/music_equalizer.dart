import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'library.dart' show player;
import 'glass_sheet.dart';
import 'music_sound.dart' show MusicSoundSettings;
import 'app_language.dart' show tr;

const _channel = MethodChannel('allinone/music-equalizer');
final _eq = _MusicEq();

void startMusicEqualizer() {
  if (!Platform.isAndroid) return;
  player.androidAudioSessionIdStream.listen(_eq.attach);
}

class _MusicEq extends ChangeNotifier {
  int? _session;
  int _generation = 0;
  double min = 0, max = 0;
  List<int> bands = [];
  bool enabled = false;
  bool unsupported = false;
  final gains = <int, double>{};
  File? _file;
  Future<void>? _loaded;
  Future<void> _writes = Future<void>.value();

  Future<void> _load() async {
    try {
      _file = File(
          '${(await getApplicationSupportDirectory()).path}/music_equalizer.json');
      if (!await _file!.exists()) return;
      final raw = jsonDecode(await _file!.readAsString()) as Map;
      enabled = raw['enabled'] == true;
      for (final e in (raw['gains'] as Map? ?? {}).entries) {
        final hz = int.tryParse(e.key.toString());
        if (hz != null && e.value is num)
          gains[hz] = (e.value as num).toDouble();
      }
    } catch (_) {}
  }

  Future<void> attach(int? session) async {
    if (_session == session && bands.isNotEmpty) return;
    _session = session;
    final generation = ++_generation;
    bands = [];
    unsupported = false;
    notifyListeners();
    try {
      await (_loaded ??= _load());
      if (generation != _generation) return;
      final info = await _channel.invokeMapMethod<String, dynamic>(
          'attach', {'session': session ?? 0});
      if (generation != _generation || session == null || session <= 0) return;
      if (info == null) throw UnsupportedError('No equalizer');
      min = (info['min'] as int) / 100;
      max = (info['max'] as int) / 100;
      final next = (info['bands'] as List).cast<int>();
      if (next.isEmpty || max <= min)
        throw UnsupportedError('No adjustable bands');
      for (final (i, hz) in next.indexed) {
        if (generation != _generation) return;
        final gain = gains[hz];
        if (gain != null)
          await _channel.invokeMethod('gain',
              {'band': i, 'gain': (gain.clamp(min, max) * 100).round()});
      }
      if (generation != _generation) return;
      await _channel.invokeMethod('enabled', {'enabled': enabled});
      if (generation == _generation) bands = next;
    } catch (_) {
      if (generation == _generation) unsupported = true;
    }
    if (generation == _generation) notifyListeners();
  }

  void _save() {
    final file = _file;
    if (file == null) return;
    _writes = _writes.then((_) async {
      try {
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode({
          'enabled': enabled,
          'gains': gains.map((k, v) => MapEntry('$k', v))
        }));
        await tmp.rename(file.path);
      } catch (_) {}
    });
  }

  Future<void> enable(bool on) async {
    await _channel.invokeMethod('enabled', {'enabled': on});
    enabled = on;
    _save();
    notifyListeners();
  }

  Future<void> gain(int band, double gain, {bool save = true}) async {
    if (band >= bands.length) return;
    final hz = bands[band];
    await _channel
        .invokeMethod('gain', {'band': band, 'gain': (gain * 100).round()});
    gains[hz] = gain;
    if (save) {
      _save();
      notifyListeners();
    }
  }

  Future<void> preset(String preset) async {
    final generation = _generation;
    for (final (i, f) in bands.indexed) {
      if (generation != _generation) return;
      final hz = f / 1000;
      final gain = switch (preset) {
        'Bass boost' => hz < 250
            ? 5.0
            : hz < 500
                ? 2.0
                : 0.0,
        'Clear vocals' => hz >= 400 && hz < 5000
            ? 3.0
            : hz < 160
                ? -2.0
                : 0.0,
        'Treble boost' => hz >= 3500 ? 4.0 : 0.0,
        _ => 0.0,
      };
      await this.gain(i, gain.clamp(min, max), save: false);
    }
    _save();
    notifyListeners();
  }
}

void openMusicEqualizer(BuildContext context) => showGlassSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _EqualizerSheet(),
    );

class _EqualizerSheet extends StatefulWidget {
  const _EqualizerSheet();
  @override
  State<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<_EqualizerSheet> {
  final _preview = <int, double>{};
  String? _error;
  String _frequency(int mhz) => mhz < 1000000
      ? '${(mhz / 1000).round()} Hz'
      : '${(mhz / 1000000).toStringAsFixed(1)} kHz';
  Future<void> _apply(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) setState(() => _error = null);
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Android could not change this audio effect.');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: _eq,
      builder: (context, _) {
        return FractionallySizedBox(
            heightFactor: 0.80,
            child: SafeArea(
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  children: [
                    Text(tr('Music equalizer'),
                        style: Theme.of(context).textTheme.titleLarge),
                    if (_eq.bands.isEmpty)
                      ListTile(
                          title: Text(_eq.unsupported
                              ? 'Equalizer unavailable for this audio session.'
                              : 'Start a song to load your device’s equalizer.')),
                    if (_eq.bands.isNotEmpty) ...[
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(tr('Equalizer enabled')),
                          value: _eq.enabled,
                          onChanged: (x) => _apply(() => _eq.enable(x))),
                      Wrap(spacing: 8, children: [
                        for (final name in [
                          'Flat',
                          'Bass boost',
                          'Clear vocals',
                          'Treble boost'
                        ])
                          ActionChip(
                              label: Text(name),
                              onPressed: () => _apply(() => _eq.preset(name)))
                      ]),
                      for (final (i, hz) in _eq.bands.indexed) ...[
                        const SizedBox(height: 8),
                        Text(
                            tr('${_frequency(hz)}  ·  ${(_preview[hz] ?? _eq.gains[hz] ?? 0).toStringAsFixed(1)} dB')),
                        Slider(
                            value: (_preview[hz] ?? _eq.gains[hz] ?? 0)
                                .clamp(_eq.min, _eq.max),
                            min: _eq.min,
                            max: _eq.max,
                            onChanged: (x) => setState(() => _preview[hz] = x),
                            onChangeEnd: (x) async {
                              await _apply(() => _eq.gain(i, x));
                              if (mounted) setState(() => _preview.remove(hz));
                            }),
                      ],
                    ],
                    if (_error != null)
                      Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    const MusicSoundSettings(),
                  ]),
            ));
      });
}
