import 'diagnostics.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'library.dart' show player;

const _ch = MethodChannel('allinone/audio');

StreamSubscription<bool>? _awake;

/// Holds a wake lock while music plays (released on pause/stop).
void startKeepAwake() {
  _awake ??= player.playingStream.distinct().listen((on) async {
    try {
      await _ch.invokeMethod('keepAwake', {'on': on});
    } catch (_) {} // not on Android (test build)
  });
}

Future<String> phoneBrand() async {
  try {
    return await _ch.invokeMethod<String>('brand') ?? '';
  } catch (_) {
    return '';
  }
}

/// Are notifications (and the music channel) allowed?
Future<bool> notificationsOn() async {
  try {
    return await _ch.invokeMethod<bool>('notificationsOn') ?? true;
  } catch (_) {
    return true;
  }
}

/// What Android says about notifications and the music service.
Future<Map<String, dynamic>> musicDiag() async {
  try {
    final m = await _ch.invokeMethod<Map>('musicDiag');
    return Map<String, dynamic>.from(m ?? {});
  } catch (_) {
    return {};
  }
}

/// True when something stops the music notification from showing.
Future<bool> notificationProblem() async {
  final d = await musicDiag();
  if (d.isEmpty) return false; // not Android
  if (d['appNotifications'] == false || d['postPermission'] == false || d['channel'] == 0) return true;
  if (player.playing && d['serviceForeground'] != true) return true;
  return false;
}

Future<bool> ignoringBattery() async {
  try {
    return await _ch.invokeMethod<bool>('ignoringBattery') ?? false;
  } catch (_) {
    return await Permission.ignoreBatteryOptimizations.isGranted;
  }
}

void openBackgroundHelp(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackgroundHelpPage()));

/// Steps to stop the phone from pausing the music in the background.
class BackgroundHelpPage extends StatefulWidget {
  const BackgroundHelpPage({super.key});

  @override
  State<BackgroundHelpPage> createState() => _BackgroundHelpPageState();
}

class _BackgroundHelpPageState extends State<BackgroundHelpPage> with WidgetsBindingObserver {
  String _brand = '';
  bool _battery = false;
  bool _notif = true;
  Map<String, dynamic> _diag = {};
  String? _test;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh(); // back from settings
  }

  Future<void> _refresh() async {
    final b = await phoneBrand();
    final ok = await ignoringBattery();
    final n = await notificationsOn();
    final d = await musicDiag();
    if (mounted) {
      setState(() {
        _diag = d;
        _brand = b;
        _battery = ok;
        _notif = n;
      });
    }
  }

  bool get _honor => _brand.contains('honor') || _brand.contains('huawei');

  Future<void> _openLaunch() async {
    String r;
    try {
      r = await _ch.invokeMethod<String>('openAppLaunch') ?? 'none';
    } catch (_) {
      r = 'none';
    }
    if (!mounted) return;
    if (r == 'details') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Open "Battery" here and allow the app to run in the background')));
    } else if (r == 'none') {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text("Couldn't open the settings on this phone")));
    }
  }

  Widget _checkCard(TextTheme t, ColorScheme scheme) {
    final d = _diag;
    final playing = player.playing;
    Widget line(bool ok, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(ok ? Icons.check_circle : Icons.error, size: 18, color: ok ? Colors.green : scheme.error),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ]),
        );
    final ch = d['channel'];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Check (play a song first)', style: t.titleMedium)),
            IconButton(icon: const Icon(Icons.refresh), tooltip: 'Check again', onPressed: _refresh),
          ]),
          const SizedBox(height: 4),
          line(d['appNotifications'] != false, 'Notifications for All in One are ${d['appNotifications'] == false ? 'OFF' : 'on'}'),
          if (d.containsKey('icon'))
            line(d['icon'] == true, 'Notification icon ${d['icon'] == true ? 'present' : 'MISSING'}'),
          if (d.containsKey('postPermission'))
            line(d['postPermission'] == true,
                'Notification permission ${d['postPermission'] == true ? 'given' : 'NOT given'}'),
          if (ch != null)
            line(ch != 0, ch == -1
                ? 'Music notification type not created yet (play a song)'
                : 'Music notification type is ${ch == 0 ? 'turned OFF' : 'on'}'),
          line(!playing || d['serviceRunning'] == true,
              playing
                  ? 'Background music service ${d['serviceRunning'] == true ? 'running' : 'NOT running'}'
                  : 'Music is not playing now — play a song and tap ⟳'),
          if (playing)
            line(d['serviceForeground'] == true,
                'Music kept active by the phone: ${d['serviceForeground'] == true ? 'yes' : 'NO'}'),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              String r;
              try {
                r = await _ch.invokeMethod<String>('testNotification') ?? '?';
              } catch (e) {
                r = '$e';
              }
              setState(() => _test = r);
            },
            icon: const Icon(Icons.notifications_outlined),
            label: const Text('Send a test notification'),
          ),
          if (_test != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_test == 'ok'
                  ? 'Sent. Pull down the notifications: do you see "Test: if you can see this…"?'
                  : 'Test failed: $_test'),
            ),
          const SizedBox(height: 8),
          SelectableText(
            'Android ${d['sdk']} • ${d['model']} • ch=${d['channel']} • '
            'svc=${d['serviceRunning']}/${d['serviceForeground']} • '
            'active=[${d['activeNotifications']}] • [${d['channels']}]',
            style: t.bodySmall?.copyWith(color: scheme.outline),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget step(int n, String title, String body, Widget? action, {bool done = false}) => Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: done ? Colors.green : scheme.primary,
                    child: done
                        ? const Icon(Icons.check, size: 18, color: Colors.white)
                        : Text('$n', style: TextStyle(color: scheme.onPrimary)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, style: t.titleMedium)),
                ]),
                const SizedBox(height: 8),
                Text(body, style: t.bodyMedium),
                if (action != null) ...[const SizedBox(height: 12), action],
              ],
            ),
          ),
        );
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: const Text('Keep music playing')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Some phones${_honor ? ' (like your Honor)' : ''} pause apps about 30 seconds after you leave '
            'them, which stops the music until you open the app again. '
            'These settings stop that.',
            style: t.bodyLarge,
          ),
          const SizedBox(height: 16),
          step(
            1,
            'Notifications: allow',
            _notif
                ? 'Done. The song shows in the notifications, the status bar and on the lock screen '
                    'with play / pause / next.'
                : 'The music notification is turned off, so the song doesn\'t show in the notifications '
                    'or on the lock screen, and the phone thinks the app is idle and stops it. '
                    'Tap the button and turn on notifications for All in One '
                    '(also "Lock screen" and "Status bar" if your phone shows them).',
            _notif
                ? null
                : FilledButton.icon(
                    onPressed: () async {
                      final st = await Permission.notification.request();
                      if (!st.isGranted || !await notificationsOn()) {
                        try {
                          await _ch.invokeMethod('openNotificationSettings');
                        } catch (_) {}
                      }
                      _refresh();
                    },
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Turn on notifications'),
                  ),
            done: _notif,
          ),
          step(
            2,
            'Battery: don\'t restrict',
            _battery
                ? 'Done. The battery saver leaves the music alone.'
                : 'Tap the button and choose Allow.',
            _battery
                ? null
                : FilledButton.icon(
                    onPressed: () async {
                      await Permission.ignoreBatteryOptimizations.request();
                      _refresh();
                    },
                    icon: const Icon(Icons.battery_charging_full),
                    label: const Text('Allow'),
                  ),
            done: _battery,
          ),
          step(
            3,
            _honor ? 'App launch: manage manually' : 'Allow running in the background',
            _honor
                ? 'Tap the button. Find "All in One" in the list and turn its switch OFF '
                    '(that is "Manage automatically"). In the window that opens, turn ON all three: '
                    'Auto-launch, Secondary launch and Run in background, then tap OK.'
                : 'Tap the button, find "All in One" and allow it to auto-start / run in the background '
                    '(on some phones: Battery ▸ Unrestricted).',
            FilledButton.icon(
              onPressed: _openLaunch,
              icon: const Icon(Icons.open_in_new),
              label: Text(_honor ? 'Open App launch' : 'Open settings'),
            ),
          ),
          if (_diag.isNotEmpty) _checkCard(t, scheme),
          step(
            4,
            'Lock the app in recent apps (optional)',
            'Open the recent apps screen, pull down on All in One (or tap the lock icon) so the phone '
                'never clears it.',
            null,
          ),
        ],
      ),
    );
  }
}

/// Asks the phone for the two things a media session needs: the notification
/// permission (Android 13 and up), and being left alone by battery management.
Future<void> askForBackgroundPlayback() async {
  try {
    await _ch.invokeMethod('requestNotifications');
  } catch (_) {
    // Not on Android, or an older build: ask the way the app asks for other
    // permissions so the flow still does something.
    try {
      await Permission.notification.request();
    } catch (_) {}
  }
  try {
    await _ch.invokeMethod<String>('requestBatteryExempt');
  } catch (_) {
    try {
      await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
  }
}

/// True when the music is missing something it needs to survive the screen
/// going off. Kept separate and pure so the decision can be tested.
bool needsBackgroundPrompt({required bool exempt, required bool notifications}) =>
    !exempt || !notifications;

File? _offerFile;
bool _askedThisRun = false;

Future<bool> _alreadyOffered() async {
  try {
    _offerFile ??= File(
        '${(await getApplicationSupportDirectory()).path}/background.json');
    if (!await _offerFile!.exists()) return false;
    final j = jsonDecode(await _offerFile!.readAsString()) as Map;
    return j['offered'] == true;
  } catch (_) {
    return false;
  }
}

Future<void> _markOffered() async {
  try {
    _offerFile ??= File(
        '${(await getApplicationSupportDirectory()).path}/background.json');
    await _offerFile!.writeAsString(jsonEncode({'offered': true}));
  } catch (_) {}
}

/// Once, and only when something is actually missing: offered from the Music
/// tab when a song starts, never on launch and never twice.
Future<void> offerBackgroundHelp(BuildContext context) async {
  if (_askedThisRun) return;
  _askedThisRun = true;
  final exempt = await ignoringBattery();
  final notifications = await notificationsOn();
  if (!needsBackgroundPrompt(exempt: exempt, notifications: notifications)) return;
  if (await _alreadyOffered()) return;
  await _markOffered();
  if (!context.mounted) return;
  await _showBackgroundOffer(context,
      missingBattery: !exempt, missingNotifications: !notifications);
}

/// For the test only: the same sheet, with what is missing named.
Future<void> showBackgroundOfferForTest(BuildContext context,
        {required bool missingBattery, required bool missingNotifications}) =>
    _showBackgroundOffer(context,
        missingBattery: missingBattery, missingNotifications: missingNotifications);

Future<void> _showBackgroundOffer(BuildContext context,
    {required bool missingBattery, required bool missingNotifications}) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(Icons.headphones, color: scheme.primary),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Keep the music playing',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 10),
            Text(
              [
                'When the screen goes off, this phone is allowed to stop apps '
                    'that are playing music.',
                if (missingNotifications)
                  'It also needs to show a notification with the play controls, '
                      'which Android 13 and newer ask permission for.',
                if (missingBattery)
                  'Allowing the app to run in the background is what keeps the '
                      'song going with the screen locked.',
              ].join(' '),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await askForBackgroundPlayback();
              },
              icon: const Icon(Icons.check),
              label: const Text('Allow'),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Not now'),
                ),
              ),
              Expanded(
                child: TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    openBackgroundHelp(context);
                  },
                  child: const Text('What else can stop it'),
                ),
              ),
            ]),
          ],
        ),
      ),
      ),
    ),
  );
}
