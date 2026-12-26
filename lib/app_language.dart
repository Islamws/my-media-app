import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'arabic_words.dart';

/// The language Mediora speaks: the phone's (the default, as before),
/// English, or Arabic. Chosen in About › Language and kept in a small file.
///
/// The screens write their words in English and pass them through [tr];
/// in Arabic, [tr] looks the sentence up in [arabicWords] and, failing
/// that, in [arabicPatterns] for sentences with a number or a name in
/// them. A sentence with no Arabic yet stays English rather than showing
/// anything broken.
class AppLanguage extends ChangeNotifier {
  static const system = 'system';
  static const english = 'en';
  static const arabic = 'ar';

  String _choice = system;
  String? _deviceOverride;

  String get choice => _choice;

  /// 'ar' or 'en': what the screens actually use now.
  String get code {
    if (_choice == arabic || _choice == english) return _choice;
    final device = (_deviceOverride ?? PlatformDispatcher.instance.locale.languageCode).toLowerCase();
    return device.startsWith('ar') ? arabic : english;
  }

  bool get isArabic => code == arabic;

  /// For tests: what the phone's language would be.
  @visibleForTesting
  set deviceLanguageForTest(String? value) => _deviceOverride = value;

  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/language.json');

  Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final saved = (jsonDecode(await f.readAsString()) as Map)['choice'];
      if (saved == english || saved == arabic || saved == system) _choice = saved as String;
    } catch (_) {
      // A file that will not read leaves the phone's language.
    }
  }

  Future<void> choose(String value) async {
    if (value != english && value != arabic && value != system) return;
    if (value == _choice) return;
    _choice = value;
    notifyListeners();
    try {
      await (await _file()).writeAsString(jsonEncode({'choice': value}));
    } catch (_) {}
  }

  /// Sets the choice without saving, for tests.
  @visibleForTesting
  void setForTest(String value) {
    _choice = value;
    notifyListeners();
  }
}

final appLanguage = AppLanguage();

/// [english] in the app's language. Only for words the app wrote itself,
/// never for a file name, a song title or anything else from the phone.
String tr(String english) => appLanguage.isArabic ? translateToArabic(english) : english;

/// The lookup behind [tr], apart from the chosen language so it can be tested.
String translateToArabic(String english) {
  final hit = arabicWords[english];
  if (hit != null) return hit;
  final trimmed = english.trim();
  if (trimmed != english) {
    final t = arabicWords[trimmed];
    if (t != null) return english.replaceFirst(trimmed, t);
  }
  for (final p in arabicPatterns) {
    final m = p.$1.firstMatch(english);
    if (m == null || m.start != 0 || m.end != english.length) continue;
    var out = p.$2;
    for (var i = m.groupCount; i >= 1; i--) {
      out = out.replaceAll('\$$i', m.group(i) ?? '');
    }
    return out;
  }
  return english;
}
