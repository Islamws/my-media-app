/// Pure pieces of the redesigned YouTube Music section: which greeting to
/// show, where the mood chips and shortcuts lead, and the stylesheet that
/// restyles the site inside the WebView. Kept free of widgets so it can be
/// tested on its own; the page itself lives in yt_music_page.dart.

/// AppStrings key for the greeting at [hour] (0-23).
String ytGreetingKey(int hour) {
  if (hour >= 5 && hour < 12) return 'yt.greetingMorning';
  if (hour >= 12 && hour < 18) return 'yt.greetingAfternoon';
  return 'yt.greetingEvening';
}

/// One mood chip: a label key, an emoji-free icon name the page maps to an
/// IconData, and the YouTube Music search it opens.
class YtMood {
  final String labelKey;
  final String icon;
  final String query;
  const YtMood(this.labelKey, this.icon, this.query);

  Uri get url =>
      Uri.parse('https://music.youtube.com/search?q=${Uri.encodeQueryComponent(query)}');
}

/// Moods tuned for Mediora's Arabic-first audience: Arabic hits and
/// mahraganat first, then the universal ones.
const ytMoods = <YtMood>[
  YtMood('yt.moodArabic', 'music', 'أغاني عربية جديدة'),
  YtMood('yt.moodMahraganat', 'party', 'مهرجانات'),
  YtMood('yt.moodChill', 'chill', 'chill music playlist'),
  YtMood('yt.moodWorkout', 'workout', 'workout music playlist'),
  YtMood('yt.moodFocus', 'focus', 'focus study music'),
  YtMood('yt.moodParty', 'party', 'party hits playlist'),
  YtMood('yt.moodOldies', 'oldies', 'أغاني قديمة طرب'),
  YtMood('yt.moodSleep', 'sleep', 'sleep music playlist'),
];

/// One quick shortcut into a YouTube Music section.
class YtShortcut {
  final String labelKey;
  final String icon;
  final String path;
  const YtShortcut(this.labelKey, this.icon, this.path);

  Uri get url => Uri.parse('https://music.youtube.com$path');
}

const ytShortcuts = <YtShortcut>[
  YtShortcut('yt.home', 'home', '/'),
  YtShortcut('yt.explore', 'explore', '/explore'),
  YtShortcut('yt.newReleases', 'new', '/new_releases'),
  YtShortcut('yt.charts', 'charts', '/charts'),
  YtShortcut('yt.library', 'library', '/library'),
];

/// Restyles the site to match Mediora: deep-purple glass background,
/// rounded artwork and cards, pill chips, a frosted player bar, and no
/// visible scrollbar. The site's own top bar (logo, hamburger, "open app"
/// button, search, avatar) is hidden so the content gets the full height;
/// its functions stay reachable from Mediora's floating pill, and
/// [ytRevealNavJs] brings the bar back temporarily for search/account.
/// Defensive: if YouTube renames the bar element the rule simply stops
/// matching and the stock bar reappears — the page keeps working. The
/// player bar and playback elements are never hidden.
const ytGlassCss = '''
:root { --mediora-bg: #1a1030; }
html, body, ytmusic-app, #layout, ytmusic-browse-response {
  background: linear-gradient(180deg, #241543 0%, #1a1030 220px, #120b24 100%) !important;
}
::-webkit-scrollbar { width: 0 !important; height: 0 !important; }
ytmusic-nav-bar {
  display: none !important;
  background: rgba(26,16,48,.82) !important;
  backdrop-filter: blur(14px) !important;
  border-bottom: 1px solid rgba(255,255,255,.08) !important;
}
html.mediora-nav-visible ytmusic-nav-bar { display: flex !important; }
ytmusic-app, ytmusic-app-layout, #layout {
  --ytmusic-nav-bar-height: 0px !important;
}
html.mediora-nav-visible ytmusic-app,
html.mediora-nav-visible ytmusic-app-layout,
html.mediora-nav-visible #layout {
  --ytmusic-nav-bar-height: 64px !important;
}
#layout, ytmusic-browse-response, ytmusic-search-page,
ytmusic-section-list-renderer {
  padding-top: 0 !important;
  margin-top: 0 !important;
}
ytmusic-mealbar-promo-renderer, yt-mealbar-promo-renderer,
ytmusic-promo-banner-renderer {
  display: none !important;
}
ytmusic-ad-renderer, ytmusic-companion-ad-renderer,
.ytp-ad-module, .ytp-ad-overlay-container, .ytp-ad-image-overlay,
.ytp-ad-text-overlay, .video-ads, ytd-companion-slot-renderer,
ytd-ad-slot-renderer, ytd-in-feed-ad-layout-renderer {
  display: none !important;
}
ytmusic-player-bar {
  background: rgba(36,21,67,.88) !important;
  backdrop-filter: blur(16px) !important;
  border-top: 1px solid rgba(255,255,255,.10) !important;
}
ytmusic-thumbnail-renderer img, .thumbnail img, yt-img-shadow img,
ytmusic-two-row-item-renderer img, ytmusic-responsive-list-item-renderer img {
  border-radius: 14px !important;
}
ytmusic-carousel-shelf-renderer, ytmusic-shelf-renderer,
ytmusic-card-shelf-renderer, ytmusic-item-section-renderer {
  border-radius: 20px !important;
}
ytmusic-chip-cloud-chip-renderer, yt-chip-cloud-chip-renderer {
  border-radius: 999px !important;
}
ytmusic-chip-cloud-chip-renderer[chip-style="STYLE_PRIMARY"],
ytmusic-chip-cloud-chip-renderer[is-selected] {
  background: #7e57c2 !important;
}
a, .title, yt-formatted-string.title { letter-spacing: .1px; }
''';

/// Injects [ytGlassCss] once and keeps it applied if the site rebuilds its
/// DOM (single-page navigations replace parts of the tree).
String get ytGlassJs => '''
(function () {
  function apply() {
    try {
      if (document.getElementById('mediora-glass')) return;
      // Injected at page start, head (and even documentElement) may not
      // exist yet; appending to null threw an uncaught TypeError on the
      // device and, because the watch interval was armed after apply(),
      // killed the retry too. Bail out and let the interval retry.
      var host = document.head || document.documentElement;
      if (!host) return;
      var s = document.createElement('style');
      s.id = 'mediora-glass';
      s.textContent = ${ytGlassCssJson};
      host.appendChild(s);
    } catch (e) {}
  }
  if (!window.__medioraGlassWatch) {
    window.__medioraGlassWatch = true;
    setInterval(apply, 3000);
  }
  apply();
})();
''';

/// [ytGlassCss] as a JSON string literal for embedding in JavaScript.
String get ytGlassCssJson {
  final b = StringBuffer('"');
  for (final unit in ytGlassCss.codeUnits) {
    if (unit == 0x22) {
      b.write(r'\"');
    } else if (unit == 0x5C) {
      b.write(r'\\');
    } else if (unit == 0x0A) {
      b.write(r'\n');
    } else {
      b.writeCharCode(unit);
    }
  }
  b.write('"');
  return b.toString();
}

/// What just happened to the floating pill over the site.
enum YtPillAction { toggle, chipChosen, outsideTap, refresh }

/// Whether the floating pill's panel is open after [action]. The pill is
/// the only Mediora chrome over the full-screen site: tapping it opens or
/// closes the panel, and choosing a mood/shortcut, tapping outside, or
/// refreshing always collapses it back to the small pill so the site gets
/// its full height again.
bool ytPillOpenAfter({required bool open, required YtPillAction action}) =>
    switch (action) {
      YtPillAction.toggle => !open,
      YtPillAction.chipChosen ||
      YtPillAction.outsideTap ||
      YtPillAction.refresh =>
        false,
    };

/// Temporarily brings the site's own top bar back (for search input and
/// account/sign-in, which live in it), then hides it again after
/// [seconds]. Re-tapping extends the time. Pure string so it is testable.
String ytRevealNavJs(int seconds) => '''
(function () {
  var root = document.documentElement;
  root.classList.add('mediora-nav-visible');
  if (window.__medioraNavTimer) clearTimeout(window.__medioraNavTimer);
  window.__medioraNavTimer = setTimeout(function () {
    root.classList.remove('mediora-nav-visible');
  }, ${seconds * 1000});
})();
''';

/// A YouTube link meant for the app, as the same page on
/// music.youtube.com, or null when it is anything else.
///
/// Home-page shelves hand a tap to the YouTube Music app far more often
/// than search results do (which navigate inside the page), and the hand
/// -off comes in more shapes than the first fix covered: intent:// with
/// the real scheme in its fragment (scheme=youtubemusic, a bare
/// watch?v=… body, or an S.browser_fallback_url), youtubemusic:// and
/// youtube:// app links, and vnd.youtube[.music]: ids. Every shape that
/// names a YouTube page is kept inside Mediora; anything else (market://,
/// another host, a bare id with no page) stays refused.
Uri? ytIntentToHttps(String url) {
  final trimmed = url.trim();
  final lower = trimmed.toLowerCase();

  Uri? asMusic(Uri? u) {
    if (u == null) return null;
    if (u.host == 'youtu.be') {
      final id = u.pathSegments.isEmpty ? '' : u.pathSegments.first;
      if (id.isEmpty) return null;
      return Uri.https('music.youtube.com', '/watch', {'v': id});
    }
    if (u.host == 'youtube.com' || u.host.endsWith('.youtube.com')) {
      return u.replace(scheme: 'https', host: 'music.youtube.com');
    }
    return null;
  }

  // A body like watch?v=… or browse/MPRE… is a page on the music site.
  Uri? asPage(String body) {
    final b = body.startsWith('/') ? body.substring(1) : body;
    if (b.isEmpty) return null;
    return asMusic(Uri.tryParse('https://music.youtube.com/$b'));
  }

  if (lower.startsWith('intent://')) {
    final hash = trimmed.indexOf('#Intent');
    final body = trimmed.substring(
        'intent://'.length, hash < 0 ? trimmed.length : hash);
    final fragment = hash < 0 ? '' : trimmed.substring(hash);
    String? param(String key) {
      for (final part in fragment.split(';')) {
        if (part.startsWith('$key=')) {
          return Uri.decodeComponent(part.substring(key.length + 1));
        }
      }
      return null;
    }

    // The fallback is the exact page the site wanted opened.
    final fallback = param('S.browser_fallback_url');
    if (fallback != null) {
      final kept = asMusic(Uri.tryParse(fallback));
      if (kept != null) return kept;
    }
    final scheme = (param('scheme') ?? '').toLowerCase();
    if (scheme == 'https' || scheme == 'http' ||
        body.split('/').first.contains('.')) {
      return asMusic(Uri.tryParse('https://$body'));
    }
    // scheme=youtubemusic (or no scheme) with a bare page body.
    return asPage(body);
  }

  for (final prefix in [
    'youtubemusic://',
    'youtube://',
    'vnd.youtube.music://',
    'vnd.youtube://',
  ]) {
    if (lower.startsWith(prefix)) {
      final rest = trimmed.substring(prefix.length);
      if (rest.split('/').first.contains('.')) {
        return asMusic(Uri.tryParse('https://$rest'));
      }
      return asPage(rest);
    }
  }

  for (final prefix in ['vnd.youtube.music:', 'vnd.youtube:']) {
    if (lower.startsWith(prefix)) {
      final rest = trimmed.substring(prefix.length);
      if (rest.contains('?') || rest.contains('/')) return asPage(rest);
      final id = rest.split(RegExp(r'[?&#]')).first;
      if (id.isEmpty) return null;
      return Uri.https('music.youtube.com', '/watch', {'v': id});
    }
  }

  if (lower.startsWith('http://')) {
    return asMusic(Uri.tryParse(trimmed));
  }
  return null;
}

/// Last-resort rescue for a dead home-page tap. Search results navigate
/// inside the page and play; home shelves swallow the tap entirely (the
/// page scrolls, nothing else happens).
///
/// Build 408 listened for `click` only and logged nothing on Islam's
/// phone, so either the tap never became a click (the site's Polymer
/// gesture layer handles touch/pointer and suppresses the synthetic
/// click on shelf items) or it died silently in one of the early
/// returns. This version therefore:
///  - listens to pointerup/touchend as well as click (deduped, and a
///    moved finger is a scroll, not a tap),
///  - walks e.composedPath() so shadow-DOM retargeting cannot hide the
///    tapped item or its link,
///  - does not require an <a>: home items often carry only a
///    watchEndpoint/browseEndpoint in their element data, so the video
///    or browse id is read from there and the watch/browse address is
///    built directly,
///  - logs every stage to the report (listener installed, tap seen,
///    target found or not, site acted, rescue navigated) so a still-dead
///    home is diagnosable from the log alone.
///
/// Build 410 still logged no tap at all on the device, with the
/// listener installed on `/`. The Flutter stack has no full-screen
/// overlay over the site when the pill is closed (and search taps work
/// in the same stack), so the remaining suspects are inside the page:
/// the handler's own silent early returns (an item tag this script
/// does not know, a tap classified as a scroll, a skip tag in the
/// path) or a site layer swallowing the tap before it becomes a
/// click. This version therefore also:
///  - listens in the capture phase on `window`, the earliest point a
///    page script can see a tap, before any site handler can stop it,
///  - logs every raw tap on the home page with the tag path it landed
///    on, including the ones it then ignores and why, so no exit is
///    silent any more,
///  - does not require a known item tag: any element under the finger
///    (up to the shelf boundary) whose data carries a watch/browse
///    endpoint is a target, whatever YouTube named it this month.
/// It only watches — no preventDefault/stopPropagation — and acts only
/// when the site has done nothing within 800 ms: same address and the
/// same media source as before the tap (a song already playing no
/// longer cancels the rescue; a different song starting does). Menu
/// buttons, chips, the nav bar and the player bar are never touched,
/// and a newer tap cancels an older rescue.
const ytHomeTapRescueJs = r'''
(function () {
  if (window.__medioraHomeTap) return;
  window.__medioraHomeTap = true;
  var tapToken = 0;
  var downX = null, downY = null, lastSeen = 0, lastKey = '', lastRaw = 0;
  function log(m) {
    try { AllInOne.postMessage(JSON.stringify({ log: m })); } catch (e) {}
  }
  log('yt home tap: listener installed ' + location.pathname);
  function onHome() {
    var p = location.pathname;
    return p === '/' || p === '/home' || p.indexOf('/browse') === 0 ||
        p === '/explore' || p === '/new_releases' || p === '/charts' ||
        p === '/library';
  }
  var ITEM_TAGS = {
    'YTMUSIC-TWO-ROW-ITEM-RENDERER': 1,
    'YTMUSIC-RESPONSIVE-LIST-ITEM-RENDERER': 1,
    'YTMUSIC-PLAYLIST-SHELF-RENDERER': 0,
    'YTMUSIC-CAROUSEL-SHELF-RENDERER': 0,
    'YTMUSIC-SHELF-RENDERER': 0,
    'YTMUSIC-CARD-SHELF-RENDERER': 0,
    'YTMUSIC-ITEM-SECTION-RENDERER': 0,
    'YTMUSIC-GRID-RENDERER': 0
  };
  var SKIP_TAGS = {
    'YTMUSIC-MENU-RENDERER': 1,
    'YTMUSIC-CHIP-CLOUD-CHIP-RENDERER': 1,
    'YT-CHIP-CLOUD-CHIP-RENDERER': 1,
    'YTMUSIC-NAV-BAR': 1,
    'YTMUSIC-PLAYER-BAR': 1
  };
  // Find a watch/browse endpoint anywhere in an element's data graph.
  // Polymer renderers keep the item payload on .data (sometimes
  // .__data.data); endpoints look like
  // {watchEndpoint:{videoId,playlistId}} or {browseEndpoint:{browseId}}.
  function endpointIn(obj, depth, seen) {
    if (!obj || typeof obj !== 'object' || depth > 6) return null;
    if (seen.indexOf(obj) !== -1) return null;
    seen.push(obj);
    try {
      var w = obj.watchEndpoint;
      if (w && w.videoId) {
        return 'https://music.youtube.com/watch?v=' +
            encodeURIComponent(w.videoId) +
            (w.playlistId
                ? '&list=' + encodeURIComponent(w.playlistId) : '');
      }
      var b = obj.browseEndpoint;
      if (b && b.browseId) {
        return 'https://music.youtube.com/browse/' +
            encodeURIComponent(b.browseId);
      }
      if (typeof obj.videoId === 'string' && obj.videoId &&
          (obj.playlistId || obj.watchEndpoint !== undefined ||
           obj.navigationEndpoint !== undefined)) {
        return 'https://music.youtube.com/watch?v=' +
            encodeURIComponent(obj.videoId) +
            (obj.playlistId
                ? '&list=' + encodeURIComponent(obj.playlistId) : '');
      }
      for (var k in obj) {
        if (k === 'thumbnail' || k === 'thumbnails' || k === 'menu' ||
            k === 'badges' || k === 'subtitle' || k === 'title' ||
            k === 'flexColumns' || k === 'fixedColumns') continue;
        var hit = endpointIn(obj[k], depth + 1, seen);
        if (hit) return hit;
      }
    } catch (e) {}
    return null;
  }
  function endpointOf(el) {
    var bags = [el.data, el.__data && el.__data.data,
        el.navigationEndpoint, el.endpoint, el.item];
    for (var j = 0; j < bags.length; j++) {
      var hit = endpointIn(bags[j], 0, []);
      if (hit) return hit;
    }
    return null;
  }
  function targetOf(path) {
    var item = null;
    for (var i = 0; i < path.length; i++) {
      var el = path[i];
      if (!el || !el.tagName) continue;
      var tag = el.tagName.toUpperCase();
      if (SKIP_TAGS[tag]) return { skip: tag };
      if (tag === 'A' && el.href &&
          el.href.indexOf('https://music.youtube.com/') === 0 &&
          (el.href.indexOf('/watch') !== -1 ||
           el.href.indexOf('/browse/') !== -1 ||
           el.href.indexOf('/playlist') !== -1)) {
        return { url: el.href, via: 'anchor' };
      }
      // A shelf/section container is the boundary: its own data holds
      // the whole shelf, and reading an endpoint out of it could play
      // the first song for a tap on the shelf header.
      if (ITEM_TAGS[tag] === 0 || tag === 'YTMUSIC-APP' ||
          tag === 'YTMUSIC-APP-LAYOUT' ||
          tag === 'YTMUSIC-BROWSE-RESPONSE' || tag === 'BODY' ||
          tag === 'HTML') break;
      if (ITEM_TAGS[tag] === 1 && !item) item = el;
      // Whatever YouTube named the item this month: if the element
      // under the finger carries a watch/browse endpoint in its data,
      // it is the target even if its tag is not in ITEM_TAGS.
      if (!item && (tag.indexOf('YTMUSIC-') === 0 ||
          tag.indexOf('YT-') === 0)) {
        var hit = endpointOf(el);
        if (hit) return { url: hit, via: 'path-endpoint:' +
            tag.toLowerCase() };
      }
      if (item && el === item) break;
    }
    if (!item) return null;
    // Anchor inside the item (light DOM, then shadow root).
    try {
      var a = item.querySelector &&
          item.querySelector('a[href*="/watch"],a[href*="/browse/"],' +
              'a[href*="/playlist"]');
      if (a && a.href) return { url: a.href, via: 'item-anchor' };
      if (item.shadowRoot) {
        var sa = item.shadowRoot.querySelector(
            'a[href*="/watch"],a[href*="/browse/"],a[href*="/playlist"]');
        if (sa && sa.href) return { url: sa.href, via: 'shadow-anchor' };
      }
    } catch (e) {}
    // Endpoint in the element's own data.
    var hit2 = endpointOf(item);
    if (hit2) return { url: hit2, via: 'endpoint' };
    return { item: item.tagName.toLowerCase(), url: null };
  }
  // Only the page itself under the finger: <html> and maybe <body>.
  function bare(path) {
    for (var i = 0; i < path.length; i++) {
      var el = path[i];
      if (!el || !el.tagName) continue;
      var t = el.tagName.toUpperCase();
      if (t !== 'HTML' && t !== 'BODY') return false;
    }
    return true;
  }
  // The smallest song, button or link whose box holds the point.
  function byBox(x, y) {
    if (typeof x !== 'number' || typeof y !== 'number') return null;
    var list = document.querySelectorAll(
        'ytmusic-play-button-renderer, a[href], ' +
        'ytmusic-two-row-item-renderer, ytmusic-responsive-list-item-renderer');
    var best = null, bestArea = Infinity;
    for (var i = 0; i < list.length; i++) {
      var r = list[i].getBoundingClientRect();
      if (r.width < 4 || r.height < 4) continue;
      if (x < r.left || x > r.right || y < r.top || y > r.bottom) continue;
      var area = r.width * r.height;
      if (area < bestArea) { best = list[i]; bestArea = area; }
    }
    return best;
  }
  function chainOf(el) {
    var out = [];
    var n = el;
    while (n && out.length < 60) {
      out.push(n);
      n = n.parentElement || (n.parentNode && n.parentNode.host) || null;
    }
    return out;
  }
  function pathTags(path) {
    var tags = [];
    for (var i = 0; i < path.length && tags.length < 8; i++) {
      var el = path[i];
      if (el && el.tagName) tags.push(el.tagName.toLowerCase());
    }
    return tags.join('>');
  }
  function handle(e, kind) {
    try {
      var path = (e.composedPath && e.composedPath()) || [];
      if (!path.length && e.target) {
        var n = e.target;
        while (n) { path.push(n); n = n.parentElement || n.host; }
      }
      // Every raw tap on the home page is logged with where it landed,
      // even one this script then ignores: build 410's silence could
      // not tell a swallowed tap from a misclassified one.
      var nowRaw = Date.now();
      if (onHome() && nowRaw - lastRaw > 900) {
        lastRaw = nowRaw;
        var pt = (e.changedTouches && e.changedTouches[0]) || e;
        log('yt home tap: raw ' + kind + ' on ' + pathTags(path) +
            ' at ' + Math.round(pt.clientX) + ',' + Math.round(pt.clientY) +
            ' in ' + window.innerWidth + 'x' + window.innerHeight +
            ' dpr ' + window.devicePixelRatio);
      }
      if (!onHome()) return;
      var found = targetOf(path);
      if (!found && bare(path)) {
        // The phone's WebView found nothing under the finger but the page
        // itself, though a song is drawn there (its home page keeps the
        // shelves inside a zero-height box, which an older WebView does
        // not hit). Find what is drawn at that spot by its box instead.
        var pt = (e.changedTouches && e.changedTouches[0]) || e;
        var hitEl = byBox(pt.clientX, pt.clientY);
        if (hitEl) {
          path = chainOf(hitEl);
          found = targetOf(path);
          log('yt home tap: found by box ' + pathTags(path) +
              (found && found.url ? ' -> ' + found.url.slice(0, 100) : ''));
        }
      }
      if (!found) {
        log('yt home tap: seen ' + kind + ' but no item in path ' +
            pathTags(path));
        return;
      }
      if (found.skip) {
        log('yt home tap: seen ' + kind + ' on skipped ' +
            found.skip.toLowerCase());
        return;
      }
      var key = (found.url || found.item || '') + '|' + location.href;
      var now = Date.now();
      // pointerup + touchend + click can all fire for one tap.
      if (key === lastKey && now - lastSeen < 900) return;
      lastKey = key; lastSeen = now;
      if (!found.url) {
        log('yt home tap: seen ' + kind + ' on ' + found.item +
            ' but no link or endpoint found');
        return;
      }
      log('yt home tap: seen ' + kind + ' via ' + found.via + ' -> ' +
          found.url.slice(0, 140));
      var before = location.href;
      var v0 = document.querySelector('video');
      var src0 = v0 ? (v0.currentSrc || v0.src || '') : '';
      var mine = ++tapToken;
      setTimeout(function () {
        try {
          if (mine !== tapToken) return;
          if (location.href !== before) {
            log('yt home tap: site acted, no rescue needed');
            return;
          }
          var v = document.querySelector('video');
          var src = v ? (v.currentSrc || v.src || '') : '';
          if (v && !v.paused && src && src !== src0) {
            log('yt home tap: new song playing, no rescue needed');
            return;
          }
          log('yt home tap rescue: ' + found.url.slice(0, 160));
          location.href = found.url;
        } catch (err) {
          log('yt home tap: rescue failed ' + err);
        }
      }, 800);
    } catch (err) {
      log('yt home tap: handler error ' + err);
    }
  }
  function down(x, y) { downX = x; downY = y; }
  function moved(x, y) {
    if (downX === null) return false;
    var dx = x - downX, dy = y - downY;
    return dx * dx + dy * dy > 144;
  }
  // Capture phase on window: the earliest a page script can see the
  // tap, before the site's own handlers can stop it travelling.
  window.addEventListener('pointerdown', function (e) {
    down(e.clientX, e.clientY);
  }, true);
  window.addEventListener('touchstart', function (e) {
    var t = e.changedTouches && e.changedTouches[0];
    if (t) down(t.clientX, t.clientY);
  }, true);
  window.addEventListener('pointerup', function (e) {
    if (moved(e.clientX, e.clientY)) {
      if (onHome()) log('yt home tap: ignored moved pointerup');
      return;
    }
    handle(e, 'pointerup');
  }, true);
  window.addEventListener('touchend', function (e) {
    var t = e.changedTouches && e.changedTouches[0];
    if (!t) return;
    if (moved(t.clientX, t.clientY)) {
      if (onHome()) log('yt home tap: ignored moved touchend');
      return;
    }
    handle(e, 'touchend');
  }, true);
  window.addEventListener('click', function (e) {
    handle(e, 'click');
  }, true);
})();
''';

/// The site's results page for [query], or null for an empty one.
Uri? ytSearchUrl(String query) {
  final q = query.trim();
  if (q.isEmpty) return null;
  return Uri.https('music.youtube.com', '/search', {'q': q});
}

/// The music-hub sections reachable from the floating pill while the hub
/// tab row is hidden on the YouTube Music section: (section index, label
/// key, icon name). Index 3 is YouTube Music itself.
const ytHubSections = <(int, String, String)>[
  (0, 'yt.hubLibrary', 'library'),
  (1, 'yt.hubRadio', 'radio'),
  (2, 'yt.hubPodcasts', 'podcasts'),
  (3, 'yt.hubYouTube', 'youtube'),
];

/// Keeps ads out of YouTube Music playback. The site never had an ad
/// blocker in Mediora — for a long time the mobile site simply served no
/// ads here; when YouTube started serving them, nothing stopped them.
/// This guard (a) strips ad placements from player responses before the
/// player reads them, and (b) as a fallback, clicks Skip the moment it
/// appears, mutes an unskippable ad and speeds through it, then restores
/// sound and speed for the song. Every step is guarded: if YouTube
/// renames things, the guard quietly does nothing and playback is
/// untouched.
const ytAdGuardJs = r'''
(function () {
  if (window.__medioraAdGuard) return;
  window.__medioraAdGuard = true;
  function stripAds(obj) {
    try {
      if (obj && typeof obj === 'object') {
        if (Array.isArray(obj.adPlacements)) obj.adPlacements = [];
        if (Array.isArray(obj.playerAds)) obj.playerAds = [];
        if (obj.adPlacement) delete obj.adPlacement;
      }
    } catch (e) {}
    return obj;
  }
  try {
    var origParse = JSON.parse;
    JSON.parse = function (text) {
      var out = origParse.apply(this, arguments);
      try {
        if (typeof text === 'string' &&
            (text.indexOf('adPlacements') !== -1 ||
             text.indexOf('playerAds') !== -1)) {
          stripAds(out);
          if (out && out.playerResponse) stripAds(out.playerResponse);
        }
      } catch (e) {}
      return out;
    };
  } catch (e) {}
  var wasMuted = null;
  setInterval(function () {
    try {
      var skip = document.querySelector(
        '.ytp-ad-skip-button, .ytp-skip-ad-button, ' +
        '.ytp-ad-skip-button-modern, [class*="skip-ad"] button');
      if (skip) { skip.click(); return; }
      var close = document.querySelector(
        '.ytp-ad-overlay-close-button, .ytp-ad-overlay-close-container');
      if (close) close.click();
      var player = document.querySelector(
        '.html5-video-player, ytmusic-player, #movie_player');
      var v = document.querySelector('video');
      var adShowing = player &&
        (player.classList.contains('ad-showing') ||
         player.classList.contains('ad-interrupting'));
      if (adShowing && v) {
        if (wasMuted === null) wasMuted = v.muted;
        v.muted = true;
        try { v.playbackRate = 16; } catch (e) {}
        if (v.paused) { try { v.play(); } catch (e) {} }
      } else if (wasMuted !== null && v) {
        v.muted = wasMuted;
        wasMuted = null;
        try { v.playbackRate = 1; } catch (e) {}
      }
    } catch (e) {}
  }, 400);
})();
''';

/// Brings the song back when the site pauses it just because the app was
/// left or the screen locked. Only run when Mediora knows the user did
/// not pause: it presses play on the media element and, if that is not
/// enough, the site's own play button.
const ytResumeJs = r'''
(function () {
  try {
    var v = document.querySelector('video');
    if (v && v.paused) {
      var p = v.play();
      if (p && p.catch) p.catch(function () {});
    }
    setTimeout(function () {
      try {
        var v2 = document.querySelector('video');
        if (v2 && v2.paused) {
          var b = document.querySelector('#play-pause-button');
          if (b) b.click();
        }
      } catch (e) {}
    }, 600);
  } catch (e) {}
})();
''';
