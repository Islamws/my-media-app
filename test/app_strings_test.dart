import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/app_strings.dart';

void main() {
  test('Arabic devices get Arabic, everyone else gets English', () {
    expect(AppStrings.resolve('ar').languageCode, 'ar');
    expect(AppStrings.resolve('ar-EG').isArabic, isTrue);
    expect(AppStrings.resolve('ar_EG').isArabic, isTrue);
    expect(AppStrings.resolve('AR').isArabic, isTrue);
    expect(AppStrings.resolve('en').languageCode, 'en');
    expect(AppStrings.resolve('fr').languageCode, 'en');
    expect(AppStrings.resolve('').languageCode, 'en');
    expect(AppStrings.resolve(null).languageCode, 'en');
  });

  test('every English word has an Arabic word and the other way round', () {
    expect(AppStrings.keysFor('ar'), AppStrings.keysFor('en'),
        reason: 'a key added to one map must be added to the other');
    expect(AppStrings.keys, isNotEmpty);
  });

  test('no word in either language is empty', () {
    for (final language in ['en', 'ar']) {
      final strings = AppStrings(language);
      for (final key in AppStrings.keys) {
        expect(strings.t(key).trim(), isNotEmpty, reason: '$language: $key');
        expect(strings.t(key), isNot(key),
            reason: '$language: $key fell back to its own key');
      }
    }
  });

  test('the bottom bar speaks both languages', () {
    const tabs = ['music', 'video', 'photos', 'files', 'yt', 'profile'];
    final english = AppStrings.resolve('en');
    final arabic = AppStrings.resolve('ar');
    for (final tab in tabs) {
      expect(english.tabLabel(tab), isNotNull, reason: tab);
      expect(arabic.tabLabel(tab), isNotNull, reason: tab);
      expect(arabic.tabLabel(tab), isNot(english.tabLabel(tab)),
          reason: '$tab is still English on an Arabic phone');
    }
    expect(english.tabLabel('music'), 'Music');
    expect(english.tabLabel('files'), 'Files');
  });

  test('an unknown tab or key falls back instead of crashing', () {
    expect(AppStrings.resolve('ar').tabLabel('nope'), isNull);
    expect(AppStrings.resolve('ar').t('no.such.key'), 'no.such.key');
    // A language the catalog does not carry reads as English.
    expect(const AppStrings('fr').t('settings'), 'Settings');
    expect(AppStrings.keysFor('fr'), isEmpty);
  });
}
