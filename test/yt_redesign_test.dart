import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/app_strings.dart';
import 'package:all_in_one/yt_redesign.dart';

void main() {
  group('ytGreetingKey', () {
    test('morning, afternoon and evening boundaries', () {
      expect(ytGreetingKey(5), 'yt.greetingMorning');
      expect(ytGreetingKey(11), 'yt.greetingMorning');
      expect(ytGreetingKey(12), 'yt.greetingAfternoon');
      expect(ytGreetingKey(17), 'yt.greetingAfternoon');
      expect(ytGreetingKey(18), 'yt.greetingEvening');
      expect(ytGreetingKey(0), 'yt.greetingEvening');
    });
  });

  group('moods and shortcuts', () {
    test('every mood opens an https YouTube Music search', () {
      for (final mood in ytMoods) {
        expect(mood.url.scheme, 'https');
        expect(mood.url.host, 'music.youtube.com');
        expect(mood.url.path, '/search');
        expect(mood.url.queryParameters['q'], isNotEmpty);
      }
    });

    test('every shortcut stays on YouTube Music', () {
      for (final cut in ytShortcuts) {
        expect(cut.url.scheme, 'https');
        expect(cut.url.host, 'music.youtube.com');
      }
    });

    test('every label exists in English and Arabic', () {
      final en = AppStrings.keysFor('en');
      final ar = AppStrings.keysFor('ar');
      for (final key in [
        for (final m in ytMoods) m.labelKey,
        for (final c in ytShortcuts) c.labelKey,
        'yt.greetingMorning',
        'yt.greetingAfternoon',
        'yt.greetingEvening',
        'yt.subtitle',
        'yt.loading',
        'yt.moods',
      ]) {
        expect(en, contains(key), reason: key);
        expect(ar, contains(key), reason: key);
      }
    });
  });

  group('floating pill panel', () {
    test('tapping the pill toggles the panel', () {
      expect(
          ytPillOpenAfter(open: false, action: YtPillAction.toggle), isTrue);
      expect(
          ytPillOpenAfter(open: true, action: YtPillAction.toggle), isFalse);
    });

    test('choosing a chip, tapping outside or refreshing collapses it', () {
      for (final action in [
        YtPillAction.chipChosen,
        YtPillAction.outsideTap,
        YtPillAction.refresh,
      ]) {
        expect(ytPillOpenAfter(open: true, action: action), isFalse);
        expect(ytPillOpenAfter(open: false, action: action), isFalse);
      }
    });
  });

  group('glass stylesheet', () {
    test('is cosmetic only: no display none, no pointer tricks', () {
      expect(ytGlassCss.contains('display: none'), isFalse);
      expect(ytGlassCss.contains('pointer-events'), isFalse);
      expect(ytGlassCss.contains('border-radius'), isTrue);
    });

    test('JS embeds the CSS as a valid quoted literal', () {
      expect(ytGlassJs.contains('mediora-glass'), isTrue);
      expect(ytGlassCssJson.startsWith('"'), isTrue);
      expect(ytGlassCssJson.endsWith('"'), isTrue);
      expect(ytGlassCssJson.contains('\n'), isFalse);
    });
  });
}
