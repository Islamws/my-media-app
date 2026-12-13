import 'dart:convert';

import 'package:flutter/services.dart';

import 'recent_media.dart' show RecentMedia;

const _channel = MethodChannel('allinone/widget');

/// Sends the list to the home-screen widget and asks it to redraw.
Future<void> pushHomeWidget(List<RecentMedia> items) async {
  try {
    await _channel.invokeMethod('setRecent', {
      'items': jsonEncode([for (final item in items) item.toJson()]),
    });
  } catch (_) {}
}

/// Watches for an item tapped in the widget. [onOpen] gets its path.
Future<void> listenHomeWidget(Future<void> Function(String path) onOpen) async {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'ready' || call.method == 'openPath') {
      await _take(onOpen);
    }
    return null;
  });
  await _take(onOpen); // something may have been waiting from a cold start
}

Future<void> _take(Future<void> Function(String path) onOpen) async {
  try {
    final path = await _channel.invokeMethod<String>('takeOpen');
    if (path != null && path.isNotEmpty) await onOpen(path);
  } catch (_) {}
}
