import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// The five Now Playing looks. The first four are the new designs; classic
/// is the original screen, kept so nothing familiar is lost.
enum PlayerStyle {
  liquidGlass('Liquid Glass'),
  halo('Halo'),
  editorial('Editorial'),
  aurora('Aurora'),
  classic('Classic');

  final String label;
  const PlayerStyle(this.label);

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

  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/player_style.json');
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _style = PlayerStyle.parse(j['style'] as String?);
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
    try {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/player_style.json')
          .writeAsString(jsonEncode({'style': style.name}));
    } catch (_) {}
  }
}

/// The one store the Now Playing screen and the style picker share.
final playerStyleStore = PlayerStyleStore();
