import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'app_language.dart' show tr;
import 'diagnostics.dart';
import 'glass_sheet.dart';
import 'library.dart';
import 'nearby_send.dart';
import 'photos_model.dart';
import 'video_page.dart';
import 'wifi_transfer.dart';

/// The colour of each device on the radar, as on Prism's: violet, blue, teal,
/// amber, red, pink.
const sendColors = [
  Color(0xFF7B66F5),
  Color(0xFF4C8DFF),
  Color(0xFF22B8A7),
  Color(0xFFF2A93B),
  Color(0xFFF0605D),
  Color(0xFFE45BB5),
];

/// Where the devices stand around this phone: the angle (0 is to the right,
/// clockwise) and how far out, as a share of the outer ring.
const radarPlaces = [
  (-58.0, 0.80),
  (22.0, 0.84),
  (128.0, 0.76),
  (200.0, 0.84),
  (-128.0, 0.70),
  (78.0, 0.58),
];

String sendBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

IconData deviceIcon(String type) => switch (type) {
      'mobile' => Icons.smartphone,
      'web' => Icons.language,
      'headless' || 'server' => Icons.dns_outlined,
      _ => Icons.laptop_mac,
    };

Future<void> openSendPage(BuildContext context, {List<String> files = const []}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SendPage(files: files)));

/// Mediora Send: this phone in the middle of a radar, the phones and computers
/// on the same Wi-Fi around it, a line of light to the one being sent to, and
/// under it the computer without an app, what is going on, and what was.
class SendPage extends StatefulWidget {
  /// Files chosen elsewhere in the app: a tap on a device sends them.
  final List<String> files;
  const SendPage({super.key, this.files = const []});

  @override
  State<SendPage> createState() => _SendPageState();
}

class _SendPageState extends State<SendPage> {
  NearbySend? _send;
  WifiTransferServer? _web;
  String? _webAddress;
  String? _error;
  bool _starting = true;
  late List<String> _offer = widget.files;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    final ip = await wifiAddress();
    if (!mounted) return;
    if (ip == null) {
      setState(() {
        _starting = false;
        _error = 'Connect the phone to Wi-Fi (or turn on its hotspot), then try again.';
      });
      return;
    }
    final send = NearbySend(saveDir: '/storage/emulated/0/Download/All in One', ask: _ask);
    try {
      await send.start();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = 'Could not start: $e';
      });
      return;
    }
    // The computer that has no app: the page in its browser, as before.
    final web = WifiTransferServer(root: '/storage/emulated/0');
    String? address;
    try {
      final port = await web.start();
      address = 'http://$ip:$port';
    } catch (_) {}
    try {
      await WakelockPlus.enable();
    } catch (_) {}
    if (!mounted) {
      await send.stop();
      await web.stop();
      return;
    }
    setState(() {
      _send = send;
      _web = address == null ? null : web;
      _webAddress = address;
      _starting = false;
    });
  }

  @override
  void dispose() {
    final send = _send;
    final web = _web;
    final got = [...?send?.received, ...?web?.received];
    send?.stop();
    web?.stop();
    if (got.isNotEmpty) {
      // Songs, photos and videos that came in show up at once.
      musicLibrary.refreshFiles([for (final p in got) (p, null)]);
      photoLibrary.scan();
      videoLibrary.scan();
    }
    try {
      WakelockPlus.disable();
    } catch (_) {}
    super.dispose();
  }

  /// Someone wants to send: the person says yes or no.
  Future<bool> _ask(NearbyDevice from, List<String> names, int bytes) async {
    if (!mounted) return false;
    HapticFeedback.mediumImpact();
    final yes = await showGlassSheet<bool>(
      context: context,
      isDismissible: false,
      showDragHandle: true,
      builder: (context) {
        final text = Theme.of(context).textTheme;
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(deviceIcon(from.type), color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(from.alias, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                        names.length == 1
                            ? '${tr('wants to send a file')} · ${sendBytes(bytes)}'
                            : '${tr('wants to send')} ${names.length} ${tr('files')} · ${sendBytes(bytes)}',
                        style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              for (final n in names.take(4))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
                ),
              if (names.length > 4)
                Text('+ ${names.length - 4} ${tr('more')}',
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 20),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Decline'))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Accept'))),
                ),
              ]),
            ]),
          ),
        );
      },
    );
    return yes ?? false;
  }

  Future<void> _pick(NearbyDevice d) async {
    final send = _send;
    if (send == null) return;
    var paths = _offer;
    if (paths.isEmpty) {
      final picked = await Navigator.of(context).push<List<String>>(
          MaterialPageRoute(builder: (_) => SendPicker(to: d.alias)));
      if (picked == null || picked.isEmpty || !mounted) return;
      paths = picked;
    } else {
      setState(() => _offer = const []);
    }
    final t = await send.send(d, [for (final p in paths) File(p)]);
    if (!mounted) return;
    final word = switch (t.state) {
      SendState.declined => '${d.alias} ${tr('said no')}',
      SendState.busy => '${d.alias} ${tr('is busy with another transfer')}',
      SendState.failed => '${tr('Could not send')}: ${tr(t.problem ?? '')}',
      _ => null,
    };
    if (word != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(word)));
    }
  }

  Future<void> _rename() async {
    final send = _send;
    if (send == null) return;
    final field = TextEditingController(text: send.alias);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('This phone\'s name')),
        content: TextField(controller: field, autofocus: true, maxLength: 40),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(field.text), child: Text(tr('Save'))),
        ],
      ),
    );
    if (name != null) {
      await send.rename(name);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final send = _send;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Mediora Send'), style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          if (send != null)
            IconButton(
              tooltip: tr('Look again'),
              icon: const Icon(Icons.radar),
              onPressed: send.look,
            ),
          const ReportAction(),
        ],
      ),
      body: _starting
          ? const Center(child: CircularProgressIndicator())
          : send == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.wifi_off, size: 56, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 16),
                      Text(tr(_error ?? ''), textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: _start, child: Text(tr('Try again'))),
                    ]),
                  ),
                )
              : ListenableBuilder(
                  listenable: Listenable.merge([send.devices, send.transfers, send.history, send.round]),
                  builder: (context, _) => ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    children: [
                      GestureDetector(
                        onLongPress: _rename,
                        child: SendRadar(send: send, onPick: _pick),
                      ),
                      Center(
                        child: TextButton.icon(
                          onPressed: _rename,
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: Text(send.alias),
                        ),
                      ),
                      if (_offer.isNotEmpty) _OfferCard(count: _offer.length, onClear: () => setState(() => _offer = const [])),
                      if (send.devices.value.isEmpty) const _Alone(),
                      if (send.devices.value.length > radarPlaces.length)
                        for (final d in send.devices.value.skip(radarPlaces.length))
                          ListTile(
                            leading: Icon(deviceIcon(d.type)),
                            title: Text(d.alias),
                            subtitle: Text(d.model ?? d.ip),
                            onTap: () => _pick(d),
                          ),
                      for (final t in send.transfers.value)
                        _TransferCard(
                          t: t,
                          color: _colorOf(send, t.peer),
                          onCancel: () => send.cancel(t),
                        ),
                      if (_webAddress != null) _ComputerCard(address: _webAddress!, web: _web!),
                      if (send.history.value.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Row(children: [
                          Expanded(
                              child: Text(tr('Earlier'),
                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
                          TextButton(onPressed: send.clearHistory, child: Text(tr('Clear'))),
                        ]),
                        for (final h in send.history.value) _RecordRow(h: h),
                      ],
                    ],
                  ),
                ),
    );
  }

  Color _colorOf(NearbySend send, NearbyDevice d) {
    final i = send.devices.value.indexWhere((x) => x.fingerprint == d.fingerprint);
    return sendColors[(i < 0 ? 0 : i) % sendColors.length];
  }
}

/// This phone in the middle, three rings, a light that turns while it looks,
/// and the devices around; a line of light runs to a device being sent to,
/// and a ring around it fills as the files go.
class SendRadar extends StatefulWidget {
  final NearbySend send;
  final void Function(NearbyDevice) onPick;
  const SendRadar({super.key, required this.send, required this.onPick});

  @override
  State<SendRadar> createState() => _SendRadarState();
}

class _SendRadarState extends State<SendRadar> with TickerProviderStateMixin {
  late final AnimationController _turn =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  late final AnimationController _run =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  Timer? _rest;
  int _round = -1;

  @override
  void initState() {
    super.initState();
    widget.send.round.addListener(_looked);
    _looked();
  }

  /// The light turns for half a minute after each look, then rests.
  void _looked() {
    if (_round == widget.send.round.value) return;
    _round = widget.send.round.value;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _turn.repeat();
    _rest?.cancel();
    _rest = Timer(const Duration(seconds: 30), () {
      if (mounted) _turn.stop();
    });
  }

  @override
  void dispose() {
    widget.send.round.removeListener(_looked);
    _rest?.cancel();
    _turn.dispose();
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final devices = widget.send.devices.value.take(radarPlaces.length).toList();
    final running = widget.send.transfers.value.where((t) => t.active).toList();
    final anyRunning = running.isNotEmpty;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (anyRunning && !still && !_run.isAnimating) {
      _run.repeat();
    } else if (!anyRunning && _run.isAnimating) {
      _run.stop();
    }
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final h = min(w * 0.92, 380.0);
      final r = min(w, h) / 2 - 38;
      final c = Offset(w / 2, h / 2);
      Offset at(int i) {
        final (a, far) = radarPlaces[i];
        final rad = a * pi / 180;
        return c + Offset(cos(rad), sin(rad)) * r * far;
      }

      return SizedBox(
        height: h,
        child: Stack(children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([_turn, _run]),
              builder: (context, _) => CustomPaint(
                painter: _RadarPainter(
                  center: c,
                  radius: r,
                  ring: scheme.onSurface.withValues(alpha: 0.10),
                  light: scheme.primary,
                  turn: _turn.isAnimating ? _turn.value : null,
                  beams: [
                    for (var i = 0; i < devices.length; i++)
                      if (running.any((t) => t.peer.fingerprint == devices[i].fingerprint))
                        (at(i), sendColors[i % sendColors.length]),
                  ],
                  phase: _run.value,
                ),
              ),
            ),
          ),
          // This phone.
          Positioned(
            left: c.dx - 34,
            top: c.dy - 34,
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [scheme.primary, Color.lerp(scheme.primary, const Color(0xFF22B8A7), 0.6)!],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.45), blurRadius: 24)],
              ),
              child: Icon(Icons.smartphone, color: scheme.onPrimary, size: 30),
            ),
          ),
          for (var i = 0; i < devices.length; i++)
            Positioned(
              left: at(i).dx - 45,
              top: at(i).dy - 28,
              child: _Node(
                device: devices[i],
                color: sendColors[i % sendColors.length],
                transfer: running.where((t) => t.peer.fingerprint == devices[i].fingerprint).firstOrNull,
                onTap: () => widget.onPick(devices[i]),
              ),
            ),
        ]),
      );
    });
  }
}

class _RadarPainter extends CustomPainter {
  final Offset center;
  final double radius;
  final Color ring;
  final Color light;
  final double? turn;
  final List<(Offset, Color)> beams;
  final double phase;

  _RadarPainter({
    required this.center,
    required this.radius,
    required this.ring,
    required this.light,
    required this.turn,
    required this.beams,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ring;
    for (final k in [0.36, 0.68, 1.0]) {
      canvas.drawCircle(center, radius * k, line);
    }
    // The cross and the marks around the outer ring.
    canvas.drawLine(center - Offset(radius, 0), center + Offset(radius, 0), line);
    canvas.drawLine(center - Offset(0, radius), center + Offset(0, radius), line);
    for (var a = 0; a < 360; a += 10) {
      final rad = a * pi / 180;
      final d = Offset(cos(rad), sin(rad));
      final inner = a % 30 == 0 ? radius - 7 : radius - 3;
      canvas.drawLine(center + d * inner, center + d * radius, line);
    }
    // The light that goes around while it looks, beginning at the top.
    final t = turn;
    if (t != null) {
      final start = -pi / 2 + t * 2 * pi;
      final sweep = Paint()
        ..shader = SweepGradient(
          center: Alignment.center,
          startAngle: 0,
          endAngle: pi / 2,
          colors: [light.withValues(alpha: 0), light.withValues(alpha: 0.32)],
          transform: GradientRotation(start - pi / 2),
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), start - pi / 2, pi / 2, true, sweep);
      final edge = Paint()
        ..color = light.withValues(alpha: 0.7)
        ..strokeWidth = 1.5;
      canvas.drawLine(center, center + Offset(cos(start), sin(start)) * radius, edge);
    }
    // A line of light to each device being sent to, with light running on it.
    for (final (to, color) in beams) {
      final p = Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(colors: [color.withValues(alpha: 0.25), color])
            .createShader(Rect.fromPoints(center, to));
      canvas.drawLine(center, to, p);
      for (final k in [0.0, 0.5]) {
        final f = (phase + k) % 1.0;
        final dot = Offset.lerp(center, to, f)!;
        canvas.drawCircle(dot, 3.2, Paint()..color = Colors.white.withValues(alpha: 0.9));
        canvas.drawCircle(dot, 7, Paint()..color = color.withValues(alpha: 0.25));
      }
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) =>
      old.turn != turn || old.phase != phase || old.beams.length != beams.length || old.ring != ring;
}

/// One device around the radar: its sign, a ring that fills as files go, and
/// its name.
class _Node extends StatelessWidget {
  final NearbyDevice device;
  final Color color;
  final NearbyTransfer? transfer;
  final VoidCallback onTap;
  const _Node({required this.device, required this.color, required this.transfer, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = transfer;
    return SizedBox(
      width: 90,
      child: InkResponse(
        onTap: onTap,
        radius: 40,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 56,
            height: 56,
            child: Stack(alignment: Alignment.center, children: [
              if (t != null)
                SizedBox(
                  width: 56,
                  height: 56,
                  child: CircularProgressIndicator(
                    value: t.state == SendState.waiting ? null : t.fraction,
                    strokeWidth: 3.5,
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.18),
                  ),
                ),
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.16),
                  border: Border.all(color: color.withValues(alpha: 0.6), width: 1.2),
                ),
                child: Icon(deviceIcon(device.type), color: color, size: 22),
              ),
            ]),
          ),
          const SizedBox(height: 4),
          Text(device.alias,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (t != null)
            Text('${(t.fraction * 100).round()}%',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _Alone extends StatelessWidget {
  const _Alone();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    Widget help(IconData icon, String title, String detail) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr(title), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(tr(detail), style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ]),
            ),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Looking for devices on this Wi-Fi…'),
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        help(Icons.wifi, 'The same Wi-Fi', 'The other phone or computer must be on this Wi-Fi.'),
        help(Icons.apps, 'An app that speaks LocalSend', 'Mediora, LocalSend or Prism, open on the other device.'),
        help(Icons.computer, 'A computer without an app', 'Use the address below in its browser.'),
      ]),
    );
  }
}

class _OfferCard extends StatelessWidget {
  final int count;
  final VoidCallback onClear;
  const _OfferCard({required this.count, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: ListTile(
        leading: Icon(Icons.send_rounded, color: scheme.onPrimaryContainer),
        title: Text(count == 1 ? tr('Who should get this file?') : '${tr('Who should get these')} $count ${tr('files')}?'),
        subtitle: Text(tr('Tap a device on the radar')),
        trailing: IconButton(icon: const Icon(Icons.close), onPressed: onClear),
      ),
    );
  }
}

/// One exchange: who, how far, how fast, and a way to end it.
class _TransferCard extends StatelessWidget {
  final NearbyTransfer t;
  final Color color;
  final VoidCallback onCancel;
  const _TransferCard({required this.t, required this.color, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final files = t.names.length == 1 ? t.names.first : '${t.names.length} ${tr('files')}';
    final title = switch (t.state) {
      SendState.waiting => '${tr('Waiting for')} ${t.peer.alias}',
      SendState.running => t.outgoing ? '${tr('Sending to')} ${t.peer.alias}' : '${tr('Receiving from')} ${t.peer.alias}',
      SendState.done => t.outgoing ? '${tr('Sent to')} ${t.peer.alias}' : '${tr('Received from')} ${t.peer.alias}',
      SendState.declined => '${t.peer.alias} ${tr('said no')}',
      SendState.busy => '${t.peer.alias} ${tr('is busy with another transfer')}',
      SendState.cancelled => tr('Cancelled'),
      SendState.failed => tr('Did not finish'),
    };
    final detail = [
      files,
      if (t.state == SendState.running) '${sendBytes(t.done)} ${tr('of')} ${sendBytes(t.total)}',
      if (t.state == SendState.running && t.speed > 0) '${sendBytes(t.speed)}/s',
      if (t.state != SendState.running) sendBytes(t.total),
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.16)),
              child: Icon(t.outgoing ? Icons.north_east_rounded : Icons.south_west_rounded, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                Text(detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ]),
            ),
            if (t.active)
              Text('${(t.fraction * 100).round()}%', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (t.active) IconButton(tooltip: tr('Cancel'), icon: const Icon(Icons.close), onPressed: onCancel),
          ]),
          if (t.active) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: t.state == SendState.waiting ? null : t.fraction,
                minHeight: 6,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

/// The computer without an app: the address for its browser and the code.
class _ComputerCard extends StatelessWidget {
  final String address;
  final WifiTransferServer web;
  const _ComputerCard({required this.address, required this.web});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(top: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.computer, color: scheme.primary),
            const SizedBox(width: 10),
            Text(tr('A computer without an app'), style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          Text(tr('On your computer, open this in the browser'),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              Clipboard.setData(ClipboardData(text: address));
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(tr('Address copied'))));
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(address,
                  textAlign: TextAlign.center,
                  style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Text('${tr('Code')}  ', style: text.bodyMedium),
            Text(web.code,
                key: const Key('wifi-code'),
                style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 6)),
          ]),
          ValueListenableBuilder<List<String>>(
            valueListenable: web.log,
            builder: (context, lines, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final l in lines.reversed.take(5))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(tr(l),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  final SendRecord h;
  const _RecordRow({required this.h});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final when = DateTime.fromMillisecondsSinceEpoch(h.at);
    final what = h.files == 1 ? h.first : '${h.files} ${tr('files')}';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        h.ok ? (h.outgoing ? Icons.north_east_rounded : Icons.south_west_rounded) : Icons.error_outline,
        color: h.ok ? scheme.primary : scheme.error,
      ),
      title: Text(what, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          '${h.outgoing ? tr('To') : tr('From')} ${h.peer} · ${sendBytes(h.bytes)} · '
          '${MaterialLocalizations.of(context).formatShortDate(when)} '
          '${TimeOfDay.fromDateTime(when).format(context)}'),
    );
  }
}

/// Files to send, picked from the phone's storage.
class SendPicker extends StatefulWidget {
  final String to;
  final String root;
  const SendPicker({super.key, required this.to, this.root = '/storage/emulated/0'});

  @override
  State<SendPicker> createState() => _SendPickerState();
}

class _SendPickerState extends State<SendPicker> {
  late String _dir = widget.root;
  final Set<String> _chosen = {};
  List<FileSystemEntity> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    try {
      final list = Directory(_dir)
          .listSync()
          .where((e) => !e.path.split('/').last.startsWith('.'))
          .toList()
        ..sort((a, b) {
          final da = a is Directory, db = b is Directory;
          if (da != db) return da ? -1 : 1;
          return a.path.toLowerCase().compareTo(b.path.toLowerCase());
        });
      setState(() => _items = list);
    } catch (_) {
      setState(() => _items = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final atRoot = _dir == widget.root;
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !atRoot) {
          _dir = Directory(_dir).parent.path;
          _load();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('${tr('Send to')} ${widget.to}'),
          actions: const [ReportAction()],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(_dir.replaceFirst(widget.root, tr('Phone')),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ),
            ),
          ),
        ),
        body: ListView.builder(
          itemCount: _items.length,
          itemBuilder: (context, i) {
            final e = _items[i];
            final name = e.path.split('/').last;
            if (e is Directory) {
              return ListTile(
                leading: const Icon(Icons.folder_rounded),
                title: Text(name),
                onTap: () {
                  _dir = e.path;
                  _load();
                },
              );
            }
            final on = _chosen.contains(e.path);
            int size = 0;
            try {
              size = (e as File).lengthSync();
            } catch (_) {}
            return CheckboxListTile(
              value: on,
              secondary: const Icon(Icons.insert_drive_file_outlined),
              title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(sendBytes(size)),
              onChanged: (v) => setState(() => v == true ? _chosen.add(e.path) : _chosen.remove(e.path)),
            );
          },
        ),
        floatingActionButton: _chosen.isEmpty
            ? null
            : FloatingActionButton.extended(
                onPressed: () => Navigator.of(context).pop(_chosen.toList()),
                icon: const Icon(Icons.send_rounded),
                label: Text('${tr('Send')} ${_chosen.length}'),
              ),
      ),
    );
  }
}
