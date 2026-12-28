import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'app_strings.dart';
import 'library.dart' show player;
import 'yt_redesign.dart';
import 'app_language.dart' show tr;
import 'resume_store.dart' show DebugLog;

const _home = 'https://music.youtube.com/';

/// A phone Chrome user agent, so YouTube Music serves its mobile site.
const _userAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

/// Keeps the site believing it is on screen, so it does not pause the song
/// when the app goes to the background or the screen is locked.
const _visibleJs = '''
(function () {
  if (window.__aioVisible) return;
  window.__aioVisible = true;
  function prop(name, value) {
    try {
      Object.defineProperty(Document.prototype, name, { get: function () { return value; }, configurable: true });
      Object.defineProperty(document, name, { get: function () { return value; }, configurable: true });
    } catch (e) {}
  }
  prop('hidden', false);
  prop('webkitHidden', false);
  prop('visibilityState', 'visible');
  prop('webkitVisibilityState', 'visible');
  try { document.hasFocus = function () { return true; }; } catch (e) {}
  var stop = function (e) { e.stopImmediatePropagation(); };
  ['visibilitychange', 'webkitvisibilitychange', 'pagehide', 'freeze'].forEach(function (t) {
    window.addEventListener(t, stop, true);
    document.addEventListener(t, stop, true);
  });
  window.addEventListener('blur', function (e) { if (e.target === window) e.stopImmediatePropagation(); }, true);
})();
''';

/// Tells the app when the page plays or pauses (with the song's name), so
/// the background notification is right and our own player never plays at
/// the same time. Also answers "Still listening?" by itself.
const _hookJs = '''
if (!window.__allInOne) {
  window.__allInOne = true;
  function info(state) {
    var t = '', a = '';
    try {
      var m = navigator.mediaSession && navigator.mediaSession.metadata;
      if (m) { t = m.title || ''; a = m.artist || ''; }
    } catch (e) {}
    AllInOne.postMessage(JSON.stringify({ s: state, t: t, a: a }));
  }
  document.addEventListener('play', function () { info('play'); }, true);
  document.addEventListener('playing', function () { info('play'); }, true);
  document.addEventListener('pause', function () { info('pause'); }, true);
  document.addEventListener('ended', function () { info('pause'); }, true);
  setInterval(function () {
    var d = document.querySelector('ytmusic-you-there-renderer');
    if (d) {
      var b = d.querySelector('button, yt-button-renderer, tp-yt-paper-button');
      if (b) b.click();
    }
    var v = document.querySelector('video');
    if (v && !v.paused) info('play');
  }, 5000);
}
''';

/// Tells the app how far the page is scrolled, so Mediora's bottom bar can
/// slide away and come back with the scroll as it does on the other tabs.
const _scrollJs = '''
(function () {
  if (window.__medioraScroll) return;
  window.__medioraScroll = true;
  var last = -1, timer = null;
  function send() {
    timer = null;
    var y = Math.max(window.scrollY || 0,
        (document.scrollingElement && document.scrollingElement.scrollTop) || 0,
        window.__medioraInnerY || 0);
    if (Math.abs(y - last) < 2) return;
    last = y;
    try { AllInOne.postMessage(JSON.stringify({ sy: Math.round(y) })); } catch (e) {}
  }
  document.addEventListener('scroll', function (e) {
    var t = e.target;
    if (t && t !== document && t.scrollHeight > t.clientHeight + 40) {
      window.__medioraInnerY = t.scrollTop;
    }
    if (!timer) timer = setTimeout(send, 80);
  }, true);
})();
''';

/// Play/Pause from the notification.
const _toggleJs = '''
(function () {
  var b = document.querySelector('#play-pause-button');
  if (b) { b.click(); return; }
  var m = document.querySelector('video');
  if (m) { if (m.paused) m.play(); else m.pause(); }
})();
''';

const _nextJs = '''
(function () {
  var b = document.querySelector('.next-button, [aria-label="Next"]');
  if (b) b.click();
})();
''';

const _bg = MethodChannel('allinone/ytbg');

/// True while a YouTube Music song is playing. The black-screen recovery
/// in main.dart checks this before rebuilding the app tree: a rebuild
/// disposes the WebView and stops the song, which is exactly the
/// background/screen-off playback this section exists for.
final ValueNotifier<bool> ytMusicPlaying = ValueNotifier<bool>(false);

const _pauseJs =
    "document.querySelectorAll('video,audio').forEach(function(m){m.pause();});";

/// The YouTube Music website, kept alive so music keeps playing while you
/// switch to other parts of the app.
class YtMusicWebView extends StatefulWidget {
  final bool isActive;

  /// Switches the music hub to another section (Library/Radio/Podcasts/
  /// YouTube). The hub tab row is hidden while this section is showing so
  /// the site gets the full height, so the floating pill offers the same
  /// switching. Null when shown outside the hub.
  final ValueChanged<int>? onSelectHubSection;

  /// Opens the real YouTube Music app (the hub row's external button,
  /// likewise moved into the pill panel).
  final VoidCallback? onOpenExternalApp;

  const YtMusicWebView({
    super.key,
    required this.isActive,
    this.onSelectHubSection,
    this.onOpenExternalApp,
  });

  @override
  State<YtMusicWebView> createState() => YtMusicWebViewState();
}

class YtMusicWebViewState extends State<YtMusicWebView>
    with WidgetsBindingObserver {
  WebViewController? _web;
  int _progress = 0;
  bool _canGoBack = false;
  bool _failed = false;
  StreamSubscription<bool>? _playing;
  bool _ytPlaying = false;
  String _lastNote = '';
  String _nowTitle = '';
  String _nowArtist = '';
  bool _everLoaded = false;
  bool _pillOpen = false;
  bool _foreground = true;
  // The user paused on purpose (notification button, our own player
  // starting): a pause that follows is theirs, not the site enforcing
  // its background rules, and must not be auto-resumed.
  bool _userPaused = false;
  Offset? _tapDown;
  Timer? _bgWatch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bg.setMethodCallHandler((call) async {
      if (call.method == 'toggle') {
        if (_ytPlaying) _userPaused = true;
        await _web?.runJavaScript(_toggleJs).catchError((_) {});
      } else if (call.method == 'stop') {
        _userPaused = true;
        _ytPlaying = false;
        ytMusicPlaying.value = false;
        _lastNote = '';
        await _web?.runJavaScript(_pauseJs).catchError((_) {});
      }
    });
    if (widget.isActive) _start();
    // When our own player starts a song, pause YouTube Music.
    _playing = player.playingStream.listen((on) {
      if (!on) return;
      _userPaused = true;
      _web?.runJavaScript(_pauseJs).catchError((_) {});
      if (_ytPlaying || _lastNote.isNotEmpty) {
        _ytPlaying = false;
        ytMusicPlaying.value = false;
        _lastNote = '';
        _bg.invokeMethod('stop').catchError((_) => null);
      }
    });
  }

  @override
  void didUpdateWidget(YtMusicWebView old) {
    super.didUpdateWidget(old);
    if (widget.isActive && _web == null) _start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && _ytPlaying && !_userPaused) {
      // Left the app or locked the screen mid-song: the site may pause
      // itself despite the visibility spoof. Watch and bring it back.
      _armBgWatch();
    }
    if (_foreground) {
      _bgWatch?.cancel();
      _bgWatch = null;
      // A fresh page context after a long background stay may have lost
      // the spoof/guard injections; put them back.
      _web?.runJavaScript(_visibleJs).catchError((_) {});
      _web?.runJavaScript(ytAdGuardJs).catchError((_) {});
      _web?.runJavaScript(ytHomeTapRescueJs).catchError((_) {});
    }
  }

  /// While backgrounded and playing, periodically make sure the song is
  /// actually still going; the foreground service keeps the process (and
  /// these timers) alive with the screen off.
  void _armBgWatch() {
    _bgWatch?.cancel();
    var ticks = 0;
    _bgWatch = Timer.periodic(const Duration(seconds: 10), (t) {
      ticks++;
      if (_foreground || !_ytPlaying || _userPaused || ticks > 360) {
        t.cancel();
        return;
      }
      _web?.runJavaScript(ytResumeJs).catchError((_) {});
    });
    // And one quick attempt, for the pause that lands right at lock time.
    Future.delayed(const Duration(seconds: 2), () {
      if (!_foreground && _ytPlaying && !_userPaused) {
        _web?.runJavaScript(ytResumeJs).catchError((_) {});
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bgWatch?.cancel();
    ytMusicPlaying.value = false;
    _playing?.cancel();
    _bg.setMethodCallHandler(null);
    _bg.invokeMethod('stop').catchError((_) => null);
    super.dispose();
  }

  /// Shows / updates the notification that keeps the app awake in the
  /// background while the site plays.
  void _onPage(String msg) {
    String state = msg, title = '', artist = '';
    try {
      final j = jsonDecode(msg) as Map;
      // Diagnostics from injected scripts (e.g. a rescued home tap) are
      // not playback state and must never pause or resume anything.
      final sy = j['sy'];
      if (sy is num) {
        _pageScrolled(sy.toDouble());
        return;
      }
      final log = j['log'];
      if (log is String) {
        DebugLog.add(log);
        return;
      }
      state = j['s'] as String? ?? '';
      title = j['t'] as String? ?? '';
      artist = j['a'] as String? ?? '';
    } catch (_) {}
    final playing = state == 'play';
    if (playing) _userPaused = false;
    if (!playing && _ytPlaying && !_foreground && !_userPaused) {
      // The site paused itself because the app was left or the screen
      // locked — not the user. Do not tear down the background service
      // (that chain is what killed screen-off playback); bring the song
      // back instead and keep reporting it as playing.
      _web?.runJavaScript(ytResumeJs).catchError((_) {});
      _armBgWatch();
      return;
    }
    if (mounted && (title != _nowTitle || artist != _nowArtist || playing != _ytPlaying)) {
      setState(() {
        if (title.isNotEmpty) _nowTitle = title;
        if (artist.isNotEmpty) _nowArtist = artist;
      });
    }
    if (playing && player.playing) player.pause();
    if (!playing && !_ytPlaying) return;
    _ytPlaying = playing;
    ytMusicPlaying.value = playing;
    final note = '$playing|$title|$artist';
    if (note == _lastNote) return;
    _lastNote = note;
    _bg.invokeMethod('update', {'title': title, 'artist': artist, 'playing': playing})
        .catchError((_) => null);
  }

  DateTime _lastScroll = DateTime(2000);

  /// The page's scroll, told to the app's shell the way a Flutter list would
  /// tell it, so the bottom bar follows it here too.
  void _pageScrolled(double y) {
    if (!mounted || !widget.isActive) return;
    final metrics = FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: double.infinity,
      pixels: y,
      viewportDimension: MediaQuery.sizeOf(context).height,
      axisDirection: AxisDirection.down,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    final now = DateTime.now();
    if (now.difference(_lastScroll) > const Duration(milliseconds: 400)) {
      ScrollStartNotification(metrics: metrics, context: context).dispatch(context);
    }
    _lastScroll = now;
    ScrollUpdateNotification(metrics: metrics, context: context).dispatch(context);
  }

  /// Takes the site back to its home page.
  void goHome() {
    _web?.loadRequest(Uri.parse(_home));
  }

  /// False when there is nowhere to go back to inside the site.
  bool get canGoBack => _canGoBack;

  void back() => _web?.goBack();

  void _start() {
    final c = WebViewController();
    c
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_userAgent)
      ..setBackgroundColor(const Color(0xFF1A1030))
      ..addJavaScriptChannel('AllInOne', onMessageReceived: (m) => _onPage(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageStarted: (_) {
          // Each injection is its own evaluate call with its own guard,
          // rescue first: one script throwing (e.g. the glass style
          // before <head> exists) can never take the others with it.
          c.runJavaScript(ytHomeTapRescueJs).catchError((_) {});
          c.runJavaScript(_visibleJs).catchError((_) {});
          c.runJavaScript(ytAdGuardJs).catchError((_) {});
          c.runJavaScript(ytGlassJs).catchError((_) {});
          if (mounted) setState(() => _failed = false);
        },
        onPageFinished: (_) {
          c.runJavaScript(ytHomeTapRescueJs).catchError((_) {});
          c.runJavaScript(_visibleJs).catchError((_) {});
          c.runJavaScript(ytAdGuardJs).catchError((_) {});
          c.runJavaScript(_hookJs).catchError((_) {});
          c.runJavaScript(_scrollJs).catchError((_) {});
          c.runJavaScript(ytGlassJs).catchError((_) {});
          if (mounted) setState(() => _everLoaded = true);
          _updateBack();
        },
        onUrlChange: (_) {
          // Single-page navigations do not re-fire page started/finished;
          // the rescue script is idempotent, so re-offer it here in case
          // the page context was rebuilt underneath us.
          c.runJavaScript(ytHomeTapRescueJs).catchError((_) {});
          _updateBack();
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame == true && mounted) setState(() => _failed = true);
        },
        // Only secure addresses are ever loaded here: plain http is refused
        // even though the radio player is allowed to reach it. Links that
        // want another app (intent://, market://...) are ignored; the site
        // works fine without them.
        onNavigationRequest: (r) {
          if (r.url.toLowerCase().startsWith('https://')) return NavigationDecision.navigate;
          // On a phone the site may hand a tap on a song to the YouTube Music
          // app (intent://music.youtube.com/watch?v=…). Play it here instead.
          final here = ytIntentToHttps(r.url);
          DebugLog.add('yt music: ${here == null ? 'blocked' : 'kept inside'} ${r.url.length > 160 ? r.url.substring(0, 160) : r.url}');
          if (here != null) c.loadRequest(here);
          return NavigationDecision.prevent;
        },
      ))
      ..loadRequest(Uri.parse(_home));
    // The page's own errors go to the report log, so a page that stops
    // answering can be told apart from one that never loaded.
    var logged = 0;
    c.setOnConsoleMessage((m) {
      if (m.level != JavaScriptLogLevel.error || logged >= 40) return;
      logged++;
      DebugLog.add('yt music page: ${m.message}');
    }).catchError((_) {});
    // Let the page resume playing from the notification without a tap.
    final android = c.platform;
    if (android is AndroidWebViewController) {
      android.setMediaPlaybackRequiresUserGesture(false);
    }
    setState(() => _web = c);
  }

  Future<void> _updateBack() async {
    final can = await _web?.canGoBack() ?? false;
    if (mounted && can != _canGoBack) setState(() => _canGoBack = can);
  }

  void _reload() {
    setState(() => _failed = false);
    _web?.reload();
  }

  AppStrings get _strings =>
      AppStrings.resolve(WidgetsBinding.instance.platformDispatcher.locale.languageCode);

  void _pill(YtPillAction action) {
    final next = ytPillOpenAfter(open: _pillOpen, action: action);
    if (next != _pillOpen) setState(() => _pillOpen = next);
  }

  void _open(Uri url) {
    _pill(YtPillAction.chipChosen);
    _web?.loadRequest(url);
  }

  /// The site's top bar is hidden by the glass stylesheet; search and
  /// account/sign-in live in it, so bring it back for a while and let it
  /// hide itself again. Nothing is ever trapped behind the hidden bar.
  void _revealSiteBar(int seconds) {
    _web?.runJavaScript(ytRevealNavJs(seconds)).catchError((_) {});
  }

  /// Search is asked for here, in Mediora's own box, and the site is sent
  /// straight to its results page. Typing in the site's own bar needed that
  /// bar to be showing at the right moment, and too often it was not.
  Future<void> _openSearch() async {
    _pill(YtPillAction.chipChosen);
    final text = TextEditingController();
    final q = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Search YouTube Music')),
        content: TextField(
          controller: text,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
              hintText: tr('Song, artist or album'), prefixIcon: const Icon(Icons.search_rounded)),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, text.text), child: Text(tr('Search'))),
        ],
      ),
    );
    text.dispose();
    final url = ytSearchUrl(q ?? '');
    if (url != null) _web?.loadRequest(url);
  }

  void _openAccount() {
    _pill(YtPillAction.chipChosen);
    _revealSiteBar(60);
  }

  static IconData _icon(String name) => switch (name) {
        'music' => Icons.music_note_rounded,
        'party' => Icons.celebration_rounded,
        'chill' => Icons.spa_rounded,
        'workout' => Icons.fitness_center_rounded,
        'focus' => Icons.center_focus_strong_rounded,
        'oldies' => Icons.radio_rounded,
        'sleep' => Icons.bedtime_rounded,
        'home' => Icons.home_rounded,
        'explore' => Icons.explore_rounded,
        'new' => Icons.new_releases_rounded,
        'charts' => Icons.trending_up_rounded,
        'library' => Icons.library_music_rounded,
        'radio' => Icons.radio_rounded,
        'podcasts' => Icons.podcasts_rounded,
        'youtube' => Icons.play_circle_outline_rounded,
        'search' => Icons.search_rounded,
        'account' => Icons.account_circle_rounded,
        'external' => Icons.open_in_new_rounded,
        _ => Icons.play_arrow_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final web = _web;
    if (web == null) return const _YtLoading();
    // No header block: the site gets the full height, and Mediora's moods
    // and shortcuts live behind a small floating glass pill.
    // Back goes back inside the site first; only at its first page does it
    // leave as before.
    return PopScope(
      canPop: !(widget.isActive && _canGoBack),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_pillOpen) {
          _pill(YtPillAction.outsideTap);
          return;
        }
        _web?.goBack().then((_) => Future.delayed(const Duration(milliseconds: 300), _updateBack));
      },
      child: _webArea(web),
    );
  }

  /// The floating glass pill, top corner — the only fixed chrome left,
  /// now that both the hub tab row and the site's own top bar are hidden.
  /// Tapping
  /// it expands a glass panel with the greeting, mood chips, section
  /// shortcuts and refresh; choosing anything (or tapping outside)
  /// collapses it back to the pill.
  Widget _floatingPill(BuildContext context) {
    final strings = _strings;
    final width = MediaQuery.sizeOf(context).width;
    return PositionedDirectional(
      top: 12,
      end: 12,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween(begin: 0.92, end: 1.0).animate(anim),
            alignment: AlignmentDirectional.topEnd
                .resolve(Directionality.of(context)),
            child: child,
          ),
        ),
        child: _pillOpen
            ? _pillPanel(context, strings, width)
            : Material(
                key: const ValueKey('pill'),
                color: const Color(0xD9311B92),
                shape: StadiumBorder(
                  side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.22)),
                ),
                elevation: 6,
                shadowColor: Colors.black54,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => _pill(YtPillAction.toggle),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 9),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.tune_rounded,
                            size: 16, color: Colors.white),
                        const SizedBox(width: 7),
                        Text(strings.t('yt.moods'),
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _pillPanel(BuildContext context, AppStrings strings, double width) {
    return Container(
      key: const ValueKey('panel'),
      width: width > 364 ? 340.0 : width - 24,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xF2311B92), Color(0xF21A1030)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        boxShadow: const [
          BoxShadow(
              color: Colors.black54, blurRadius: 24, offset: Offset(0, 10)),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78),
        child: SingleChildScrollView(
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Color(0xFFEF5350), Color(0xFFBA68C8)]),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.play_arrow_rounded,
                    color: Colors.white, size: 22),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(strings.t(ytGreetingKey(DateTime.now().hour)),
                        style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Colors.white)),
                    Text(strings.t('yt.subtitle'),
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.72))),
                  ],
                ),
              ),
              IconButton(
                tooltip: strings.t('refresh'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.refresh_rounded,
                    color: Colors.white70, size: 20),
                onPressed: () {
                  _pill(YtPillAction.refresh);
                  _reload();
                },
              ),
              IconButton(
                tooltip: strings.t('close'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded,
                    color: Colors.white70, size: 20),
                onPressed: () => _pill(YtPillAction.toggle),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mood in ytMoods)
                _glassChip(
                  icon: _icon(mood.icon),
                  label: strings.t(mood.labelKey),
                  onTap: () => _open(mood.url),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final cut in ytShortcuts)
                _glassChip(
                  icon: _icon(cut.icon),
                  label: strings.t(cut.labelKey),
                  subtle: true,
                  onTap: () => _open(cut.url),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // Everything the hidden site top bar used to offer.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _glassChip(
                icon: _icon('search'),
                label: strings.t('yt.search'),
                onTap: _openSearch,
              ),
              _glassChip(
                icon: _icon('account'),
                label: strings.t('yt.account'),
                onTap: _openAccount,
              ),
              if (widget.onOpenExternalApp != null)
                _glassChip(
                  icon: _icon('external'),
                  label: strings.t('yt.openApp'),
                  subtle: true,
                  onTap: () {
                    _pill(YtPillAction.chipChosen);
                    widget.onOpenExternalApp!();
                  },
                ),
            ],
          ),
          if (widget.onSelectHubSection != null) ...[
            const SizedBox(height: 12),
            Divider(color: Colors.white.withValues(alpha: 0.14), height: 1),
            const SizedBox(height: 12),
            // The hidden hub tab row, reachable from here.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final section in ytHubSections)
                  _glassChip(
                    icon: _icon(section.$3),
                    label: strings.t(section.$2),
                    subtle: section.$1 != 3,
                    onTap: () {
                      _pill(YtPillAction.chipChosen);
                      widget.onSelectHubSection!(section.$1);
                    },
                  ),
              ],
            ),
          ],
          ],
          ),
        ),
      ),
    );
  }

  Widget _glassChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool subtle = false,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: subtle ? 0.06 : 0.13),
      shape: StadiumBorder(
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 6),
              Text(tr(label),
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }

  /// The page, drawn the default way (not hybrid composition). Shown as a
  /// real Android view, the WebView learnt when the app left the screen and
  /// stopped the song until he came back, which is the background and
  /// screen-off playback this section exists for. Home taps that the phone's
  /// WebView cannot place are found by their box in [ytHomeTapRescueJs].
  Widget _webView(WebViewController web) {
    return WebViewWidget(
      controller: web,
      gestureRecognizers: const {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
    );
  }

  Widget _webArea(WebViewController web) {
    return Stack(
      children: [
        // Every touch goes straight to the page. Without this the page only
        // got the touches nothing else in the app claimed, and a tap on a
        // song in the home page's sideways rows never reached it.
        Positioned.fill(
          // Diagnostic only: a translucent Listener claims no gesture,
          // it just notes taps Flutter itself sees over the page, so
          // the report can tell a tap absorbed above the WebView from
          // one the page received and swallowed. The page still gets
          // every touch first (EagerGestureRecognizer below).
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) => _tapDown = e.localPosition,
            onPointerUp: (e) {
              final d = _tapDown;
              _tapDown = null;
              if (d == null || (e.localPosition - d).distance > 24) return;
              DebugLog.add('yt flutter tap at '
                  '${e.localPosition.dx.round()},'
                  '${e.localPosition.dy.round()}');
            },
            child: _webView(web),
          ),
        ),
        if (_progress < 100)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              value: _progress / 100,
              minHeight: 3,
              backgroundColor: Colors.transparent,
              valueColor: AlwaysStoppedAnimation(
                  Theme.of(context).colorScheme.primary),
            ),
          ),
        if (!_everLoaded && !_failed) const Positioned.fill(child: _YtLoading()),
        if (_pillOpen)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _pill(YtPillAction.outsideTap),
              child: const ColoredBox(color: Colors.transparent),
            ),
          ),
        _floatingPill(context),
        if (_nowTitle.isNotEmpty) _miniPlayer(),
        if (_failed)
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xFF1A1030),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off, size: 56),
                    const SizedBox(height: 12),
                    Text(tr("Couldn't open YouTube Music.\nCheck your internet connection."),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh),
                      label: Text(tr('Try again')),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Floating glass mini-player: what is playing, play/pause and next,
  /// without scrolling to the site's own bar.
  Widget _miniPlayer() {
    return Positioned(
      left: 14,
      right: 14,
      bottom: 14,
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xE6311B92), Color(0xE61A1030)]),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          boxShadow: const [
            BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 6)),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        child: Row(
          children: [
            const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_nowTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5)),
                  if (_nowArtist.isNotEmpty)
                    Text(_nowArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.7),
                            fontSize: 11.5)),
                ],
              ),
            ),
            IconButton(
              tooltip: _strings.t(_ytPlaying ? 'pause' : 'play'),
              icon: Icon(
                  _ytPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.white),
              onPressed: () =>
                  _web?.runJavaScript(_toggleJs).catchError((_) {}),
            ),
            IconButton(
              tooltip: _strings.t('next'),
              icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
              onPressed: () =>
                  _web?.runJavaScript(_nextJs).catchError((_) {}),
            ),
          ],
        ),
      ),
    );
  }
}

/// Branded loading shimmer instead of a blank or black page while the site
/// wakes up.
class _YtLoading extends StatelessWidget {
  const _YtLoading();

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.resolve(
        WidgetsBinding.instance.platformDispatcher.locale.languageCode);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF241543), Color(0xFF120B24)],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFFEF5350), Color(0xFFBA68C8)]),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(Icons.play_arrow_rounded,
                  color: Colors.white, size: 36),
            ),
            const SizedBox(height: 18),
            const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                  strokeWidth: 2.5, color: Colors.white70),
            ),
            const SizedBox(height: 14),
            Text(strings.t('yt.loading'),
                style: TextStyle(color: Colors.white.withValues(alpha: 0.8))),
          ],
        ),
      ),
    );
  }
}

/// One line, no promise: the site is a web page, and Android pauses a web page
/// when the app is not on screen. Music that keeps playing with the screen
/// locked lives in the Music tab, which has a real background service.
class YtMusicBackgroundHint extends StatelessWidget {
  final VoidCallback? onClose;
  const YtMusicBackgroundHint({super.key, this.onClose});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('Music keeps playing when you leave the app or lock the screen. '
                'Use the notification to pause or stop it.'),
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: tr('Hide this'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 16, color: scheme.onSurfaceVariant),
                onPressed: onClose,
              ),
          ],
        ),
      ),
    );
  }
}
