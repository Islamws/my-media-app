import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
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

Future<bool> ignoringBattery() async {
  try {
    return await _ch.invokeMethod<bool>('ignoringBattery') ?? false;
  } catch (_) {
    return await Permission.ignoreBatteryOptimizations.isGranted;
  }
}

/// Phones whose own battery manager stops background apps.
bool strictBrand(String b) =>
    const ['honor', 'huawei', 'xiaomi', 'redmi', 'poco', 'oppo', 'realme', 'oneplus', 'vivo', 'infinix', 'tecno', 'itel']
        .any(b.contains);

/// The first time music plays on this version, if the phone is one that
/// freezes background apps, explain and offer the settings.
Future<void> maybeShowBackgroundHelp(BuildContext context) async {
  try {
    if (!await notificationsOn()) await Permission.notification.request();
    final flag = File('${(await getApplicationSupportDirectory()).path}/asked_background_v3');
    if (await flag.exists()) return;
    final brand = await phoneBrand();
    final batteryOk = await ignoringBattery();
    final notifOk = await notificationsOn();
    if (!strictBrand(brand) && batteryOk && notifOk) return;
    await flag.writeAsString('1');
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackgroundHelpPage()));
  } catch (_) {}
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
    if (mounted) {
      setState(() {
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
      appBar: AppBar(title: const Text('Keep music playing')),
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
