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

    test('hub sections cover Radio, Podcasts, YouTube (Library left the hub)', () {
      expect(ytHubSections.map((e) => e.$1), [1, 2, 3]);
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
    expect(ytHomeTapRescueJs.contains('YTMUSIC-TWO-ROW-ITEM-RENDERER'),
        isTrue);
    expect(ytHomeTapRescueJs.contains('YTMUSIC-MENU-RENDERER'), isTrue);
    expect(ytHomeTapRescueJs.contains('location.href !== before'), isTrue);
    expect(ytHomeTapRescueJs.contains('yt home tap rescue'), isTrue);
    final src = File('lib/yt_music_page.dart').readAsStringSync();
    expect(src, contains('ytHomeTapRescueJs'));
    // Ad guard and background playback are still injected as before.
    expect(src, contains('ytAdGuardJs'));
    expect(src, contains('_visibleJs'));
    expect(src, contains('ytResumeJs'));
  });

  test('home rescue sees taps the site never turns into clicks', () {
    // Build 408 listened for click only and logged nothing on the
    // device: shelf taps are handled by the site's gesture layer and
    // may never become clicks, items may have no anchor (endpoint data
    // only), and shadow DOM retargets event.target. All three are
    // covered, and every stage logs so the report can tell them apart.
    expect(ytHomeTapRescueJs.contains("'pointerup'"), isTrue);
    expect(ytHomeTapRescueJs.contains("'touchend'"), isTrue);
    expect(ytHomeTapRescueJs.contains('composedPath'), isTrue);
    expect(ytHomeTapRescueJs.contains('watchEndpoint'), isTrue);
    expect(ytHomeTapRescueJs.contains('browseEndpoint'), isTrue);
    expect(ytHomeTapRescueJs.contains('shadowRoot'), isTrue);
    expect(ytHomeTapRescueJs.contains('listener installed'), isTrue);
    expect(ytHomeTapRescueJs.contains('yt home tap: seen'), isTrue);
    expect(ytHomeTapRescueJs.contains('no link or endpoint'), isTrue);
    // A scroll is not a tap, and a song already playing must not cancel
    // the rescue (only a different song starting does).
    expect(ytHomeTapRescueJs.contains('moved('), isTrue);
    expect(ytHomeTapRescueJs.contains('src !== src0'), isTrue);
    // Re-offered on SPA navigation and on return to the foreground.
    final src = File('lib/yt_music_page.dart').readAsStringSync();
    expect(src, contains('onUrlChange'));
    expect('ytHomeTapRescueJs'.allMatches(src).length,
        greaterThanOrEqualTo(4));
  });

  test('glass injection cannot throw before the page has a head', () {
    // The device report showed an uncaught appendChild TypeError at
    // page start; the style host is null-checked and the retry interval
    // is armed before the first attempt, so it cannot die with it.
    expect(ytGlassJs.contains('if (!host) return'), isTrue);
    expect(ytGlassJs.indexOf('setInterval(apply'),
        lessThan(ytGlassJs.lastIndexOf('apply();')));
  });

  test('home rescue logs raw taps and needs no known item tag', () {
    // Build 410: listener installed on `/`, home tap still dead, and
    // no 'seen' line — every early return was silent and only two
    // item tags were recognised. Capture on window is the earliest a
    // page script can see a tap; raw taps log their tag path; any
    // element carrying an endpoint is a target; moved taps log too.
    expect(ytHomeTapRescueJs.contains("window.addEventListener('pointerup'"),
        isTrue);
    expect(ytHomeTapRescueJs.contains("window.addEventListener('touchend'"),
        isTrue);
    expect(ytHomeTapRescueJs.contains("window.addEventListener('click'"),
        isTrue);
    expect(ytHomeTapRescueJs.contains('yt home tap: raw'), isTrue);
    expect(ytHomeTapRescueJs.contains('no item in path'), isTrue);
    expect(ytHomeTapRescueJs.contains('ignored moved'), isTrue);
    expect(ytHomeTapRescueJs.contains('path-endpoint'), isTrue);
    expect(ytHomeTapRescueJs.contains('preventDefault'), isFalse);
    expect(ytHomeTapRescueJs.contains('stopPropagation'), isFalse);
    // Flutter-side tap logging distinguishes an overlay absorbing the
    // tap from the page swallowing it; it claims no gesture itself.
    final src = File('lib/yt_music_page.dart').readAsStringSync();
    expect(src, contains('yt flutter tap at'));
    expect(src, contains('HitTestBehavior.translucent'));
    expect(src, contains('EagerGestureRecognizer'));
    // Ad guard and background playback stay injected.
    expect(src, contains('ytAdGuardJs'));
    expect(src, contains('ytResumeJs'));
  });

  test('the page is not a hybrid-composition view: that stopped background play', () {
    final src = File('lib/yt_music_page.dart').readAsStringSync();
    expect(src, isNot(contains('displayWithHybridComposition: true')));
    expect(ytHomeTapRescueJs, contains('window.devicePixelRatio'));
  });

  test('a home tap that lands on the bare page finds the song by its box', () {
    expect(ytHomeTapRescueJs, contains('function byBox(x, y)'));
    expect(ytHomeTapRescueJs, contains('found by box'));
    expect(ytHomeTapRescueJs, contains('getBoundingClientRect'));
  });

  test('the page tells the shell its scroll, so the bottom bar follows it', () {
    final src = File('lib/yt_music_page.dart').readAsStringSync();
    expect(src, contains('const _scrollJs'));
    expect(src, contains('ScrollUpdateNotification(metrics: metrics'));
    expect(src, contains('c.runJavaScript(_scrollJs)'));
  });
}
