import 'dart:io';

import 'package:all_in_one/app_language.dart';
import 'package:all_in_one/arabic_words.dart';
import 'package:all_in_one/glass_sheet.dart' show menuOpensRight;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every sentence the screens pass through tr(), read from the source.
List<String> screenWords() {
  final lit = RegExp(r"""(?:'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")""");
  final call = RegExp(r"""\btr\(((?:\s*(?:'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"))+)\s*\)""");
  final out = <String>{};
  for (final f in Directory('lib').listSync().whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    for (final m in call.allMatches(f.readAsStringSync())) {
      final text = lit
          .allMatches(m.group(1)!)
          .map((p) => p.group(0)!.substring(1, p.group(0)!.length - 1))
          .join()
          .replaceAll(r"\'", "'")
          .replaceAll(r'\"', '"')
          .replaceAll(r'\n', '\n');
      out.add(text);
    }
  }
  return out.toList();
}

void main() {
  tearDown(() => appLanguage.setForTest(AppLanguage.system));

  test('English stays English; the phone decides unless he chose', () {
    appLanguage.deviceLanguageForTest = 'en';
    expect(tr('Cancel'), 'Cancel');
    appLanguage.deviceLanguageForTest = 'ar';
    expect(appLanguage.isArabic, isTrue);
    appLanguage.setForTest(AppLanguage.english);
    expect(tr('Cancel'), 'Cancel');
    appLanguage.setForTest(AppLanguage.arabic);
    appLanguage.deviceLanguageForTest = 'en';
    expect(tr('Cancel'), 'إلغاء');
    appLanguage.deviceLanguageForTest = null;
  });

  test('sentences with numbers and names keep them', () {
    expect(translateToArabic('12 songs'), '12 أغنية');
    expect(translateToArabic('Page 3 of 10'), 'صفحة 3 من 10');
    expect(translateToArabic('Delete "Amr Diab.mp3"?'), 'تمسح "Amr Diab.mp3"؟');
    expect(translateToArabic('Not a sentence the app has'), 'Not a sentence the app has');
  });

  test('every word on the screens has its Arabic', () {
    final interp = RegExp(r'\$\{(?:[^{}]|\{[^{}]*\})*\}|\$[A-Za-z_]\w*');
    final missing = <String>[];
    for (final w in screenWords()) {
      if (interp.hasMatch(w)) {
        // A sentence with a value in it: try it with a sample value.
        final sample = w.replaceAll(interp, '7');
        if (translateToArabic(sample) == sample && !_samePerfLine(sample)) missing.add(w);
      } else if (!arabicWords.containsKey(w) && !_sameInBoth(w)) {
        missing.add(w);
      }
    }
    expect(missing, isEmpty, reason: 'Add these to lib/arabic_words.dart');
  });

  test('a ⋮ on the left (Arabic) opens its menu to the right, on screen', () {
    expect(menuOpensRight(8, 48, 400), isTrue);
    expect(menuOpensRight(344, 48, 400), isFalse);
  });

  test('the Files screen header and shortcuts have their Arabic', () {
    for (final w in ['File Manager', 'main', 'Storage analyzer', 'Converter', 'Download',
        'Internal storage', 'Apps', 'Documents', 'Camera', 'Pictures', 'Music', 'Movies']) {
      expect(arabicWords.containsKey(w), isTrue, reason: w);
    }
  });

  testWidgets('a screen in Arabic reads right to left', (tester) async {
    appLanguage.setForTest(AppLanguage.arabic);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(builder: (context) => Text(tr('Cancel'))),
    ));
    expect(find.text('إلغاء'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('إلغاء'))), TextDirection.rtl);
  });
}

/// Words written the same in both (formats, names).
bool _sameInBoth(String w) => const {'JPG', 'PNG'}.contains(w) || !RegExp(r'[A-Za-z]{2,}').hasMatch(w);

/// The developer speed panel stays in English on purpose.
bool _samePerfLine(String w) =>
    w.startsWith('build ') || w.startsWith('raster ') || w.startsWith('decodes ') ||
    w.startsWith('slow frames') || w.contains(' dB');
