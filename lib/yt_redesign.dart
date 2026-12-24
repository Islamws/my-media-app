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
/// visible scrollbar. Purely cosmetic and defensive — every rule targets
/// broad elements, so a markup change on YouTube's side degrades to the
/// stock look instead of breaking the page. Sign-in, navigation and the
/// player controls are left untouched.
const ytGlassCss = '''
:root { --mediora-bg: #1a1030; }
html, body, ytmusic-app, #layout, ytmusic-browse-response {
  background: linear-gradient(180deg, #241543 0%, #1a1030 220px, #120b24 100%) !important;
}
::-webkit-scrollbar { width: 0 !important; height: 0 !important; }
ytmusic-nav-bar {
  background: rgba(26,16,48,.82) !important;
  backdrop-filter: blur(14px) !important;
  border-bottom: 1px solid rgba(255,255,255,.08) !important;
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
