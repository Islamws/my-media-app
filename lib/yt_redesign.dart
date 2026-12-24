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
    if (document.getElementById('mediora-glass')) return;
    var s = document.createElement('style');
    s.id = 'mediora-glass';
    s.textContent = ${ytGlassCssJson};
    (document.head || document.documentElement).appendChild(s);
  }
  apply();
  if (!window.__medioraGlassWatch) {
    window.__medioraGlassWatch = true;
    setInterval(apply, 3000);
  }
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

/// The music-hub sections reachable from the floating pill while the hub
/// tab row is hidden on the YouTube Music section: (section index, label
/// key, icon name). Index 3 is YouTube Music itself.
const ytHubSections = <(int, String, String)>[
  (0, 'yt.hubLibrary', 'library'),
  (1, 'yt.hubRadio', 'radio'),
  (2, 'yt.hubPodcasts', 'podcasts'),
  (3, 'yt.hubYouTube', 'youtube'),
];
