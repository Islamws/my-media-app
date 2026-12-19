import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import 'package:path_provider/path_provider.dart';

import 'resume_store.dart' show DebugLog;
import 'glass_sheet.dart';

/// The one Report switch for the whole app: File Manager flips it, and the bug
/// button then sits in every top bar that offers it. Kept across restarts in
/// the same file the File Manager's other switch uses.
final reportButtonVisible = ValueNotifier<bool>(false);

File? _prefsFile;

Future<void> loadReportPref() async {
  try {
    _prefsFile = File('${(await getApplicationSupportDirectory()).path}/file_manager.json');
    if (await _prefsFile!.exists()) {
      final j = jsonDecode(await _prefsFile!.readAsString()) as Map;
      reportButtonVisible.value = j['report'] == true;
    }
  } catch (_) {}
}

Future<void> saveReportPref(bool on) async {
  reportButtonVisible.value = on;
  try {
    _prefsFile ??= File('${(await getApplicationSupportDirectory()).path}/file_manager.json');
    Map<String, dynamic> j = {};
    try {
      if (await _prefsFile!.exists()) {
        j = jsonDecode(await _prefsFile!.readAsString()) as Map<String, dynamic>;
      }
    } catch (_) {}
    j['report'] = on;
    await _prefsFile!.writeAsString(jsonEncode(j));
  } catch (_) {}
}

/// The bug button for any top bar. It disappears by itself when the switch is
/// off, so every screen only has to drop this one widget into its actions.
class ReportAction extends StatelessWidget {
  /// Some bars are dark (the video player); the icon has to be white there.
  final Color? color;
  final double size;
  const ReportAction({super.key, this.color, this.size = 24});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: reportButtonVisible,
      builder: (context, on, _) {
        if (!on) return const SizedBox.shrink();
        // Same size, colour and weight as the icons it sits beside: a filled
        // glyph at the bar's own colour, not a faint outline that reads as
        // disabled next to a crisp search icon.
        final colour = color ??
            IconTheme.of(context).color ??
            Theme.of(context).colorScheme.onSurface;
        return IconButton(
          icon: Icon(Icons.bug_report, color: colour),
          iconSize: size,
          tooltip: 'Report',
          onPressed: () => showDiagnostics(context),
        );
      },
    );
  }
}

/// The last errors this session, kept in memory so the Report sheet has
/// something real to show rather than a canned message.
class ErrorLog {
  static final List<String> entries = [];
  static const _keep = 40;

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}'
      ':${t.second.toString().padLeft(2, '0')}';

  static void add(Object error, [StackTrace? stack]) {
    final buffer = StringBuffer('[${_clock(DateTime.now())}] $error');
    if (stack != null) {
      // The first frames are the ones that say where it came from; the rest is
      // engine noise that only makes the block longer to read.
      final lines = stack.toString().split('\n');
      buffer.write('\n${lines.take(12).join('\n')}');
    }
    entries.add(buffer.toString());
    if (entries.length > _keep) {
      entries.removeRange(0, entries.length - _keep);
    }
    // The saved log survives a force-close; the in-memory list does not. A
    // session that went black and was killed still leaves its errors behind.
    DebugLog.add('error: $error');
  }

  /// Catches what would otherwise only reach the console.
  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      add(details.exceptionAsString(), details.stack);
      previous?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      add(error, stack);
      return false;
    };
  }
}

/// Bumped when he asks a broken screen to try again: the app builds itself
/// again from the top, so a screen that threw is thrown away.
final appRestart = ValueNotifier<int>(0);

/// A build that throws leaves the framework's own grey box, with nothing to
/// read and nothing to tap. This puts a plain panel there instead, with the
/// error and a button that rebuilds the app from the top.
void installErrorScreen() {
  ErrorWidget.builder = (details) => _ErrorScreen(details.exceptionAsString());
}

class _ErrorScreen extends StatelessWidget {
  final String detail;
  const _ErrorScreen(this.detail);

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF141318),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, color: Colors.white70, size: 40),
                const SizedBox(height: 12),
                const Text('Something went wrong on this screen',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                const Text(
                    'Your files are safe. Go back, or try the screen again.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 6),
                Text(detail,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(color: Colors.white38, fontSize: 11)),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () {
                    // Rebuild from the top without closing the app: the error
                    // is already recorded, and this screen is thrown away.
                    appRestart.value++;
                  },
                  child: const Text('Try again',
                      style: TextStyle(color: Color(0xFFD0BCFF))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The last few things he did, so a report says what he tapped before it broke.
/// Screens are recorded for free by the route observer below; anything else
/// worth knowing is a one-line note.
class RecentActions {
  static final List<String> lines = [];
  static const _keep = 24;

  static void note(String what) {
    final t = DateTime.now();
    final stamp =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    lines.add('$stamp $what');
    if (lines.length > _keep) lines.removeRange(0, lines.length - _keep);
  }
}

class RecentActionsObserver extends NavigatorObserver {
  String _name(Route<dynamic>? route) {
    final settings = route?.settings;
    final name = settings?.name;
    if (name != null && name.isNotEmpty) return name;
    return route.runtimeType.toString();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      RecentActions.note('opened ${_name(route)}');

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      RecentActions.note('left ${_name(route)}');
}

final recentActionsObserver = RecentActionsObserver();

/// A report is meant to be pasted into a chat, and the same APK is shared with
/// friends, so the text must be safe by construction: no paths, no file or
/// content links, no tokens. What is left is what actually diagnoses a bug -
/// which part spoke, what kind of error, the message, and when.
String sanitizeReport(String raw) {
  var out = raw;

  // Links to a place on the phone. Nothing about them helps a diagnosis.
  out = out.replaceAll(
      RegExp(r'\b(?:content|file|android\.resource)://\S*'), '<hidden link>');

  // A web link keeps the host but loses everything after the question mark,
  // which is where signatures and tokens ride.
  out = out.replaceAllMapped(RegExp(r'https?://\S+'), (m) {
    final url = m.group(0)!;
    final q = url.indexOf('?');
    return q < 0 ? url : url.substring(0, q);
  });

  // A token that is spelled out without a link around it.
  out = out.replaceAll(
      RegExp(
          r'(?<=[?&\s])(token|access_token|auth|sig|signature|key|password)=[^&\s]+',
          caseSensitive: false),
      r'\1=<hidden>');

  // Absolute paths keep their last part, so the report still says what kind of
  // file failed, not where it lives. A folder name is dropped whole, because
  // the folder is the private part.
  out = out.replaceAllMapped(
      RegExp(r'(?<![\w:/])/(?:[\w.\-]+/)*([\w.\-]+)'), (m) {
    final last = m.group(1)!;
    final dot = last.lastIndexOf('.');
    final isFile = dot > 0 && dot < last.length - 1 && last.length - dot <= 9;
    return isFile ? last : '<folder>';
  });

  return out;
}

/// What the sheet shows: the phone and the build first, then the errors, then
/// the app's own recent log lines as context.
Future<String> diagnosticsText() async {
  String version = 'unknown';
  try {
    final info = await PackageInfo.fromPlatform();
    version = '${info.version} (build ${info.buildNumber})';
  } catch (_) {}

  final buffer = StringBuffer()
    ..writeln('Mediora report')
    ..writeln('Build: $version')
    ..writeln('Android: ${Platform.operatingSystemVersion}')
    ..writeln('Screen: ${Platform.numberOfProcessors} cores')
    ..writeln();

  if (RecentActions.lines.isNotEmpty) {
    buffer
      ..writeln('Recent steps:')
      ..writeln(RecentActions.lines.join('\n'))
      ..writeln();
  }

  buffer
    ..writeln(ErrorLog.entries.isEmpty
        ? 'No errors were caught this session.'
        : 'Recent errors (${ErrorLog.entries.length}):')
    ..writeln(ErrorLog.entries.join('\n\n'));

  // The newest lines, not the oldest: the buffer keeps the last 200 and the
  // newest are the ones that explain the bug.
  final all = DebugLog.lines;
  final recent = all.length > 60 ? all.sublist(all.length - 60) : all;
  if (recent.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('Recent activity (oldest of these first):')
      ..writeln(recent.join('\n'));
  }
  return sanitizeReport(buffer.toString());
}

Future<void> showDiagnostics(BuildContext context) async {
  final text = await diagnosticsText();
  if (!context.mounted) return;
  await showGlassSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DiagnosticsSheet(text: text),
  );
}

class DiagnosticsSheet extends StatelessWidget {
  final String text;
  const DiagnosticsSheet({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Report',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface)),
            const SizedBox(height: 4),
            Text(
                'The phone and build are at the top. Paths, file links and tokens are '
                'stripped out, so it is safe to paste anywhere.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: size.height * 0.55),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    text,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy'),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Report copied')));
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.share_outlined, size: 18),
                    label: const Text('Share'),
                    onPressed: () => SharePlus.instance.share(
                        ShareParams(text: text, subject: 'Mediora report')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
