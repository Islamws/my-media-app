import 'dart:io';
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
        'yt.search',
        'yt.account',
        'yt.openApp',
        for (final section in ytHubSections) section.$2,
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
    test('hides only the site top bar and promo banners', () {
      // The site top bar and "open app" promo are hidden so content gets
      // the full height; the player bar is never hidden, and there are no
      // pointer tricks that could trap taps.
      expect(ytGlassCss.contains('ytmusic-nav-bar'), isTrue);
      expect(ytGlassCss.contains('display: none'), isTrue);
      expect(ytGlassCss.contains('pointer-events'), isFalse);
      expect(ytGlassCss.contains('border-radius'), isTrue);
      final playerRule = ytGlassCss.split('ytmusic-player-bar {')[1]
          .split('}')[0];
      expect(playerRule.contains('display: none'), isFalse);
    });

    test('the hidden bar can be revealed again for search/account', () {
      expect(
          ytGlassCss
              .contains('html.mediora-nav-visible ytmusic-nav-bar'),
          isTrue);
      final js = ytRevealNavJs(60);
      expect(js.contains("classList.add('mediora-nav-visible')"), isTrue);
      expect(js.contains("classList.remove('mediora-nav-visible')"),
          isTrue);
      expect(js.contains('60000'), isTrue);
    });

    test('ad slots are hidden, player bar is not', () {
      expect(ytGlassCss.contains('ytmusic-ad-renderer'), isTrue);
      expect(ytGlassCss.contains('.ytp-ad-module'), isTrue);
      final playerRule = ytGlassCss.split('ytmusic-player-bar {')[1]
          .split('}')[0];
      expect(playerRule.contains('display: none'), isFalse);
    });

    test('ad guard strips placements and skips/mutes fallback ads', () {
      expect(ytAdGuardJs.contains('adPlacements'), isTrue);
      expect(ytAdGuardJs.contains('playerAds'), isTrue);
      expect(ytAdGuardJs.contains('ytp-ad-skip-button'), isTrue);
      // Sound and speed are restored for the song after an ad.
      expect(ytAdGuardJs.contains('wasMuted'), isTrue);
      expect(ytAdGuardJs.contains('playbackRate = 1'), isTrue);
      // Guarded so a YouTube markup change cannot break playback.
      expect(ytAdGuardJs.contains('__medioraAdGuard'), isTrue);
    });

    test('resume script presses play on media and the site button', () {
      expect(ytResumeJs.contains("querySelector('video')"), isTrue);
      expect(ytResumeJs.contains('#play-pause-button'), isTrue);
    });

    test('hub sections cover Library, Radio, Podcasts, YouTube', () {
      expect(ytHubSections.map((e) => e.$1), [0, 1, 2, 3]);
    });

    test('JS embeds the CSS as a valid quoted literal', () {
      expect(ytGlassJs.contains('mediora-glass'), isTrue);
      expect(ytGlassCssJson.startsWith('"'), isTrue);
      expect(ytGlassCssJson.endsWith('"'), isTrue);
      expect(ytGlassCssJson.contains('\n'), isFalse);
    });
  });

  test('search goes straight to the results page', () {
    expect(ytSearchUrl('  '), isNull);
    expect(ytSearchUrl('عمرو دياب')!.toString(),
        'https://music.youtube.com/search?q=%D8%B9%D9%85%D8%B1%D9%88+%D8%AF%D9%8A%D8%A7%D8%A8');
    expect(ytSearchUrl('a&b')!.queryParameters['q'], 'a&b');
  });

  test('the page gets every touch, and back goes back inside it', () {
    final src = File('lib/yt_music_page.dart').readAsStringSync();
    expect(src, contains('EagerGestureRecognizer'));
    expect(src, contains('canPop: !(widget.isActive && _canGoBack)'));
    // Background and screen-off playback stay.
    expect(src, contains("prop('visibilityState', 'visible')"));
    expect(src, contains('setMediaPlaybackRequiresUserGesture(false)'));
  });

  test('a song handed to the YouTube Music app plays here instead', () {
    expect(ytIntentToHttps('intent://music.youtube.com/watch?v=abc&list=RD1#Intent;scheme=https;package=com.google.android.apps.youtube.music;end').toString(),
        'https://music.youtube.com/watch?v=abc&list=RD1');
    expect(ytIntentToHttps('intent://www.youtube.com/watch?v=xyz#Intent;end')!.host, 'music.youtube.com');
    expect(ytIntentToHttps('vnd.youtube:xyz')!.queryParameters['v'], 'xyz');
    expect(ytIntentToHttps('intent://evil.example/x#Intent;end'), isNull);
    expect(ytIntentToHttps('market://details?id=x'), isNull);
  });

  test('every app hand-off shape from the home shelves stays inside', () {
    // intent:// whose real scheme lives in the fragment, bare page body.
    expect(
        ytIntentToHttps('intent://watch?v=abc&list=RD1#Intent;scheme=youtubemusic;package=com.google.android.apps.youtube.music;end')
            .toString(),
        'https://music.youtube.com/watch?v=abc&list=RD1');
    // intent:// carrying the exact page as its browser fallback.
    expect(
        ytIntentToHttps('intent://watch?v=abc#Intent;scheme=youtubemusic;S.browser_fallback_url=https%3A%2F%2Fmusic.youtube.com%2Fwatch%3Fv%3Dabc%26list%3DRD9;end')
            .toString(),
        'https://music.youtube.com/watch?v=abc&list=RD9');
    // App-scheme links, with a page or with a host.
    expect(ytIntentToHttps('youtubemusic://watch?v=abc')!.queryParameters['v'],
        'abc');
    expect(
        ytIntentToHttps('youtubemusic://music.youtube.com/browse/MPRE1')!.path,
        '/browse/MPRE1');
    expect(ytIntentToHttps('youtube://watch?v=abc')!.host,
        'music.youtube.com');
    expect(ytIntentToHttps('vnd.youtube.music:abc')!.queryParameters['v'],
        'abc');
    expect(ytIntentToHttps('vnd.youtube.music://watch?v=abc')!
        .queryParameters['v'], 'abc');
    expect(ytIntentToHttps('http://music.youtube.com/watch?v=abc')!.scheme,
        'https');
    // Look-alike hosts and other apps stay refused.
    expect(ytIntentToHttps('intent://fakeyoutube.com/watch?v=abc#Intent;scheme=https;end'),
        isNull);
    expect(ytIntentToHttps('youtubemusic://evil.example/watch?v=abc'), isNull);
  });

  test('a dead home tap is rescued, a working one is left alone', () {
    // Watches only: no interception that could break the site, menus and
    // chips untouched, and only when the site did nothing with the tap.
    expect(ytHomeTapRescueJs.contains('__medioraHomeTap'), isTrue);
    expect(ytHomeTapRescueJs.contains('preventDefault'), isFalse);
    expect(ytHomeTapRescueJs.contains('stopPropagation'), isFalse);
    expect(ytHomeTapRescueJs.contains('ytmusic-two-row-item-renderer'),
        isTrue);
    expect(ytHomeTapRescueJs.contains('ytmusic-menu-renderer'), isTrue);
    expect(ytHomeTapRescueJs.contains('location.href !== before'), isTrue);
    expect(ytHomeTapRescueJs.contains('yt home tap rescue'), isTrue);
    final src = File('lib/yt_music_page.dart').readAsStringSync();
    expect(src, contains('ytHomeTapRescueJs'));
    // Ad guard and background playback are still injected as before.
    expect(src, contains('ytAdGuardJs'));
    expect(src, contains('_visibleJs'));
    expect(src, contains('ytResumeJs'));
  });
}
