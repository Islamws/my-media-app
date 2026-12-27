import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// The Now Playing looks. The first four are the colourful designs, classic
/// is the original screen, and the last five are the calm black, white and
/// grey ones. New looks are added at the end so a saved choice keeps its name.
enum PlayerStyle {
  liquidGlass('Liquid Glass'),
  halo('Halo'),
  editorial('Editorial'),
  aurora('Aurora'),
  classic('Classic'),
  pureWhite('Pure white'),
  pureBlack('Pure black'),
  quietCentre('Quiet centre'),
  paper('Paper'),
  softGrey('Soft grey'),
  // The calm black look laid over the background he chose for the app.
  appBackground('App background'),
  // Four turntable looks in pure black with a red accent.
  dial('Dial'),
  boxy('Boxy'),
  cassette('Cassette'),
  ring('Spinning record');

  final String label;
  const PlayerStyle(this.label);

  /// The calm looks: no colour anywhere, the volume bar always on screen.
  bool get isPure => index >= PlayerStyle.pureWhite.index;

  static PlayerStyle parse(String? name) => PlayerStyle.values.firstWhere(
        (s) => s.name == name,
        orElse: () => PlayerStyle.liquidGlass,
      );
}

/// The chosen Now Playing style, saved in player_style.json so it survives
/// restarts, following the same pattern as AppLook.
class PlayerStyleStore extends ChangeNotifier {
  PlayerStyle _style = PlayerStyle.liquidGlass;
  PlayerStyle get style => _style;
  bool _greyCover = false;

  /// Shows the song's cover in black and white in the calm looks.
  bool get greyCover => _greyCover;

  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/player_style.json');
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _style = PlayerStyle.parse(j['style'] as String?);
        _greyCover = j['greyCover'] == true;
        notifyListeners();
      }
    } catch (_) {
      // A missing or damaged file just means the default look.
    }
  }

  Future<void> set(PlayerStyle style) async {
    if (style == _style) return;
    _style = style;
    notifyListeners();
    await _save();
  }

  Future<void> setGreyCover(bool on) async {
    if (on == _greyCover) return;
    _greyCover = on;
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/player_style.json').writeAsString(
          jsonEncode({'style': _style.name, 'greyCover': _greyCover}));
    } catch (_) {}
  }
}

/// The one store the Now Playing screen and the style picker share.
final playerStyleStore = PlayerStyleStore();
