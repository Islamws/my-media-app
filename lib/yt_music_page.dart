import 'dart:async';
import 'tab_home.dart';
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

/// The YouTube Music website inside the app. It loads the first time the tab
/// is opened and then stays alive, so music keeps playing while you switch
/// to other tabs.
class YtMusicPage extends StatefulWidget {
  final bool isActive;
  const YtMusicPage({super.key, required this.isActive});

  @override
  State<YtMusicPage> createState() => _YtMusicPageState();
}

class _YtMusicPageState extends State<YtMusicPage> {
  WebViewController? _web;
  int _progress = 0;
  bool _canGoBack = false;
  bool _failed = false;
  StreamSubscription<bool>? _playing;
  late final VoidCallback _homeL;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _start();
    _homeL = tabHome.listen('yt', () {
      if (_canGoBack) _web?.loadRequest(Uri.parse(_home));
    });
    // When our own player starts a song, pause YouTube Music.
    _playing = player.playingStream.listen((on) {
      if (on) _web?.runJavaScript(_pauseJs).catchError((_) {});
    });
  }

  @override
  void didUpdateWidget(YtMusicPage old) {
    super.didUpdateWidget(old);
    if (widget.isActive && _web == null) _start();
  }

  @override
  void dispose() {
    tabHome.removeListener(_homeL);
    _playing?.cancel();
    super.dispose();
  }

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
        // Links that want another app (intent://, market://...) are ignored;
        // the site works fine without them.
        onNavigationRequest: (r) => r.url.startsWith('http')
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
    final bottom = MediaQuery.paddingOf(context).bottom; // space for the bottom bar
    return PopScope(
      canPop: !widget.isActive || !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _web?.goBack();
      },
      child: Container(
        color: Colors.black,
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: bottom),
        child: web == null
            ? const SizedBox.shrink()
            : Stack(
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
                              const Text("Couldn't open YouTube Music.\nCheck your internet connection.",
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
              ),
      ),
    );
  }
}
