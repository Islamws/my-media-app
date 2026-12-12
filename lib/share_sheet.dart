import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

const _ch = MethodChannel('allinone/share');

/// Opens the phone's own share sheet for these files.
///
/// Honor and Huawei replace the standard chooser with their own panel (Honor
/// Share, Quick Share), and that panel is only reachable through their own
/// chooser action, so the native side asks for it first and falls back to the
/// normal chooser. Anywhere the channel is missing, the plugin sheet is used.
Future<void> shareFiles(List<String> paths, {String? mime}) async {
  if (paths.isEmpty) return;
  try {
    final ok = await _ch.invokeMethod<bool>(
        'share', {'paths': paths, if (mime != null) 'mime': mime});
    if (ok == true) return;
  } on MissingPluginException {
    // No native side here (desktop, tests): use the plugin sheet.
  } catch (_) {}
  await SharePlus.instance
      .share(ShareParams(files: [for (final p in paths) XFile(p)]));
}
