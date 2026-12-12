import 'dart:async';
import 'package:flutter/services.dart';

const _channel = MethodChannel('allinone/apps');

/// One bounded lookup per role per foreground session, including missing apps.
final _cache = <String, Future<Uint8List?>>{};

Future<Uint8List?> videoFolderIcon(String role) =>
    _cache.putIfAbsent(role, () async {
      try {
        return await _channel
            .invokeMethod<Uint8List>('folderIcon', {'role': role});
      } on PlatformException {
        return null;
      } on MissingPluginException {
        return null;
      }
    });

void resetVideoFolderIcons() => _cache.clear();
