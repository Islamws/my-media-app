import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'library.dart' show player;

const _home = 'https://music.youtube.com/';

/// A phone Chrome user agent, so YouTube Music serves its mobile site.
const _userAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

/// Tells the app when the page starts playing, so our own music player can
/// stop and the two never play over each other.
const _hookJs = '''
if (!window.__allInOne) {
  window.__allInOne = true;
  document.addEventListener('play', function () {
    AllInOne.postMessage('play');
  }, true);
}
''';

const _pauseJs =
    "document.querySelectorAll('video,audio').forEach(function(m){m.pause();});";

/// The YouTube Music website, kept alive so music keeps playing while you
/// switch to other parts of the app.
class YtMusicWebView extends StatefulWidget {
  final bool isActive;
  const YtMusicWebView({super.key, required this.isActive});

  @override
  State<YtMusicWebView> createState() => YtMusicWebViewState();
}

class YtMusicWebViewState extends State<YtMusicWebView> {
  WebViewController? _web;
  bool _hintHidden = false;
  int _progress = 0;
  bool _canGoBack = false;
  bool _failed = false;
  StreamSubscription<bool>? _playing;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _start();
    // When our own player starts a song, pause YouTube Music.
    _playing = player.playingStream.listen((on) {
      if (on) _web?.runJavaScript(_pauseJs).catchError((_) {});
    });
  }

  @override
  void didUpdateWidget(YtMusicWebView old) {
    super.didUpdateWidget(old);
    if (widget.isActive && _web == null) _start();
  }

  @override
  void dispose() {
    _playing?.cancel();
    super.dispose();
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
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('AllInOne', onMessageReceived: (m) {
        if (m.message == 'play' && player.playing) player.pause();
      })
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageStarted: (_) {
          if (mounted) setState(() => _failed = false);
        },
        onPageFinished: (_) {
          c.runJavaScript(_hookJs).catchError((_) {});
          _updateBack();
        },
        onUrlChange: (_) => _updateBack(),
        onWebResourceError: (e) {
          if (e.isForMainFrame == true && mounted) setState(() => _failed = true);
        },
        // Only secure addresses are ever loaded here: plain http is refused
        // even though the radio player is allowed to reach it. Links that
        // want another app (intent://, market://...) are ignored; the site
        // works fine without them.
        onNavigationRequest: (r) => r.url.toLowerCase().startsWith('https://')
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
      ))
      ..loadRequest(Uri.parse(_home));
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

  @override
  Widget build(BuildContext context) {
    final web = _web;
    if (web == null) return const SizedBox.shrink();
    return Column(
      children: [
        if (!_hintHidden)
          YtMusicBackgroundHint(onClose: () => setState(() => _hintHidden = true)),
        Expanded(child: _webArea(web)),
      ],
    );
  }

  Widget _webArea(WebViewController web) {
    return Stack(
      children: [
        WebViewWidget(controller: web),
        if (_progress < 100)
          LinearProgressIndicator(value: _progress / 100, minHeight: 2),
        if (_failed)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off, size: 56),
                    const SizedBox(height: 12),
                    const Text(
                        "Couldn't open YouTube Music.\nCheck your internet connection.",
                        textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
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
              child: Text(
                'YouTube Music plays only while the app is open. For lock-screen '
                'playback, use the Music tab.',
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: 'Hide this',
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
