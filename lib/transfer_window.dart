import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'file_ops.dart' show TransferProgress;
import 'glass_sheet.dart' show GlassSheet;
import 'app_language.dart' show tr;

/// The window a copy or move runs behind: the file being copied, a bar with
/// the percent, how much of how much, how many files, the speed, the time
/// gone and the time left, and Stop. Glass over a blurred page, it grows in,
/// the arrow keeps travelling into the folder, light runs along the bar and
/// the numbers roll rather than jump.
class TransferWindow extends StatefulWidget {
  final TransferProgress progress;
  final String? into;
  const TransferWindow({super.key, required this.progress, this.into});

  /// Runs [job] behind the window and closes it when the job ends.
  static Future<T> run<T>(
    BuildContext context,
    TransferProgress progress,
    Future<T> Function() job, {
    String? into,
  }) async {
    final nav = Navigator.of(context, rootNavigator: true);
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      useRootNavigator: true,
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, __, ___) => PopScope(
        canPop: false,
        child: TransferWindow(progress: progress, into: into),
      ),
      transitionBuilder: (context, anim, _, child) {
        final t = CurvedAnimation(parent: anim, curve: Curves.easeOutBack,
            reverseCurve: Curves.easeInCubic);
        return AnimatedBuilder(
          animation: anim,
          builder: (context, _) => Stack(
            children: [
              // The page behind goes soft and dim as the window comes up.
              Positioned.fill(
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(
                      sigmaX: 6 * anim.value, sigmaY: 6 * anim.value),
                  child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.35 * anim.value)),
                ),
              ),
              FadeTransition(
                opacity: anim,
                child: ScaleTransition(
                    scale: Tween(begin: 0.86, end: 1.0).animate(t), child: child),
              ),
            ],
          ),
        );
      },
    );
    var open = true;
    void close() {
      if (open && nav.mounted) nav.pop();
      open = false;
    }

    // Cancel always gets him out: if the job has not let go two seconds
    // later, the window closes anyway and the job finishes on its own.
    unawaited(progress.whenCancelled.then((_) =>
        Future<void>.delayed(const Duration(seconds: 2), close)));
    try {
      return await job();
    } finally {
      close();
    }
  }

  @override
  State<TransferWindow> createState() => _TransferWindowState();
}

class _TransferWindowState extends State<TransferWindow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _loop.stop();
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    final p = widget.progress;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: GlassSheet(
            allCorners: true,
            radius: 26,
            child: ListenableBuilder(
              listenable: p,
              builder: (context, _) {
                final f = p.fraction;
                final left = p.remaining;
                final stopping = p.cancelled;
                final accent = stopping ? scheme.error : scheme.primary;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _MovingIcon(loop: _loop, move: p.move, color: accent),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 250),
                                  child: Text(
                                    stopping
                                        ? 'Stopping…'
                                        : (p.move ? 'Moving' : 'Copying') +
                                            (widget.into == null ? '' : ' to ${widget.into}'),
                                    key: ValueKey(stopping),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 16.5, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 300),
                                  transitionBuilder: (c, a) => FadeTransition(
                                    opacity: a,
                                    child: SlideTransition(
                                      position: Tween(
                                              begin: const Offset(0, 0.4),
                                              end: Offset.zero)
                                          .animate(a),
                                      child: c,
                                    ),
                                  ),
                                  child: Text(
                                    p.current.isEmpty ? 'Getting ready…' : p.current,
                                    key: ValueKey(p.current),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: small.copyWith(fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          _RollingPercent(value: f, color: accent),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _FlowBar(value: f, loop: _loop, color: accent),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                                tr('${transferSize(p.doneBytes)} of ${transferSize(p.totalBytes)}'),
                                style: small),
                          ),
                          if (p.totalFiles > 1)
                            Text(
                                tr('File ${(p.doneFiles + 1).clamp(1, p.totalFiles)} of ${p.totalFiles}'),
                                style: small),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Icon(Icons.speed, size: 15, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                                p.elapsed.inMilliseconds < 800
                                    ? '…'
                                    : '${transferSize(p.speed.round())}/s',
                                style: small),
                          ),
                          Icon(left == null || p.stalled ? Icons.timer_outlined : Icons.hourglass_bottom,
                              size: 15, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 5),
                          Text(
                              left == null || p.stalled
                                  ? 'Elapsed ${transferTime(p.elapsed)}'
                                  : '${transferTime(left)} left',
                              style: small),
                        ],
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 250),
                        // Only the calm note at the very end; no "waiting for the
                        // drive" message while a slow drive is simply busy.
                        child: p.stalled && p.finishing
                            ? Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Row(
                                  children: [
                                    Icon(Icons.usb, size: 16, color: scheme.tertiary),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(tr('Writing the last part to the drive… keep it plugged in.'),
                                        style: small.copyWith(color: scheme.tertiary),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          onPressed: stopping ? null : p.cancel,
                          icon: const Icon(Icons.close_rounded, size: 18),
                          label: Text(tr('Cancel')),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A glowing round badge with a folder, and an arrow that keeps sliding into
/// it (a move) or a second page that keeps landing on the first (a copy).
class _MovingIcon extends StatelessWidget {
  final Animation<double> loop;
  final bool move;
  final Color color;
  const _MovingIcon({required this.loop, required this.move, required this.color});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: loop,
      builder: (context, _) {
        final t = loop.value;
        final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
        // The arrow comes in from the left, fades as it reaches the folder.
        final dx = -14 + 18 * Curves.easeInOut.transform(t);
        final fade = t < 0.75 ? 1.0 : (1 - (t - 0.75) / 0.25);
        return Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [
              color.withValues(alpha: 0.32),
              color.withValues(alpha: 0.10),
            ]),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.18 + 0.22 * pulse),
                blurRadius: 10 + 10 * pulse,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(move ? Icons.folder_outlined : Icons.description_outlined,
                  color: color, size: 26),
              Transform.translate(
                offset: move ? Offset(dx, 0) : Offset(0, -10 + 12 * t),
                child: Opacity(
                  opacity: fade.clamp(0.0, 1.0),
                  child: Icon(
                      move ? Icons.arrow_forward_rounded : Icons.content_copy_rounded,
                      color: color,
                      size: move ? 16 : 13),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The percent rolls to its new value instead of jumping.
class _RollingPercent extends StatelessWidget {
  final double? value;
  final Color color;
  const _RollingPercent({required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final v = value;
    if (v == null) return const SizedBox(width: 44);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: v),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      builder: (context, x, _) => Text(
        '${(x * 100).floor()}%',
        style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: color,
            fontFeatures: const [ui.FontFeature.tabularFigures()]),
      ),
    );
  }
}

/// A rounded bar whose fill eases to the new value, in a gradient, with a band
/// of light running along it while the copy goes on.
class _FlowBar extends StatelessWidget {
  final double? value;
  final Animation<double> loop;
  final Color color;
  const _FlowBar({required this.value, required this.loop, required this.color});

  @override
  Widget build(BuildContext context) {
    final track = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.10);
    return SizedBox(
      height: 10,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: value ?? 0.0),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOut,
          builder: (context, x, _) => AnimatedBuilder(
            animation: loop,
            builder: (context, _) => CustomPaint(
              painter: _FlowPainter(
                value: value == null ? null : x,
                phase: loop.value,
                color: color,
                track: track,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FlowPainter extends CustomPainter {
  final double? value;
  final double phase;
  final Color color;
  final Color track;
  _FlowPainter({required this.value, required this.phase, required this.color, required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = track);
    // Unknown size: a short piece sweeps back and forth.
    final from = value == null ? (phase * 1.4 - 0.4) * size.width : 0.0;
    final w = value == null ? size.width * 0.4 : size.width * value!;
    if (w <= 0) return;
    final fill = Rect.fromLTWH(from, 0, w, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(fill, Radius.circular(size.height / 2)),
      Paint()
        ..shader = LinearGradient(colors: [
          Color.lerp(color, Colors.white, 0.15)!.withValues(alpha: 0.85),
          color,
        ]).createShader(fill),
    );
    // The light band, only over the filled part.
    final band = size.width * 0.25;
    final x = -band + (size.width + band) * phase;
    canvas.save();
    canvas.clipRect(fill);
    canvas.drawRect(
      Rect.fromLTWH(x, 0, band, size.height),
      Paint()
        ..shader = LinearGradient(colors: [
          Colors.white.withValues(alpha: 0),
          Colors.white.withValues(alpha: 0.45),
          Colors.white.withValues(alpha: 0),
        ]).createShader(Rect.fromLTWH(x, 0, band, size.height)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlowPainter old) =>
      old.value != value || old.phase != phase || old.color != color;
}

String transferSize(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(2)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
  return '$b B';
}

String transferTime(Duration d) {
  final s = d.inSeconds;
  if (s < 60) return '${s}s';
  final m = s ~/ 60, r = s % 60;
  if (m < 60) return '${m}m ${r.toString().padLeft(2, '0')}s';
  return '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';
}
