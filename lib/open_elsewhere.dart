import 'package:flutter/services.dart';
import 'app_language.dart' show tr;

/// The result of handing a file to another app, in the shape the app already
/// uses so a screen does not care which route did the work.
class OpenOutcome {
  final bool done;
  final bool noApp;
  final String? message;
  const OpenOutcome({required this.done, this.noApp = false, this.message});

  static const ok = OpenOutcome(done: true);
  static const nothingToOpen = OpenOutcome(done: false, noApp: true);
}

/// The mime type of a file, by its extension. Android needs it to know which
/// apps to offer, and the wrong one hides the app he wants.
String mimeForPath(String path) {
  final p = path.toLowerCase();
  const map = {
    '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    '.xls': 'application/vnd.ms-excel',
    '.csv': 'text/csv',
    '.ods': 'application/vnd.oasis.opendocument.spreadsheet',
    '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.doc': 'application/msword',
    '.odt': 'application/vnd.oasis.opendocument.text',
    '.pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    '.ppt': 'application/vnd.ms-powerpoint',
    '.pdf': 'application/pdf',
    '.txt': 'text/plain',
    '.zip': 'application/zip',
    '.rar': 'application/vnd.rar',
    '.7z': 'application/x-7z-compressed',
    '.apk': 'application/vnd.android.package-archive',
  };
  for (final e in map.entries) {
    if (p.endsWith(e.key)) return e.value;
  }
  return '*/*';
}

const _channel = MethodChannel('allinone/open-with');

/// Opens [path] in another app through Android's own chooser.
///
/// This used to go through the open_filex plugin. In this build that plugin's
/// channel is never registered: Android logs "Error registering plugin
/// open_filex" and every call throws MissingPluginException, so "open with
/// another app" did nothing anywhere in the app. The intent is built by the
/// app itself now, with the same FileProvider the sharing already uses.
Future<OpenOutcome> openAnyFile(String path) async {
  try {
    await _channel.invokeMethod<void>(
        'openChooser', {'path': path, 'mime': mimeForPath(path)});
    return OpenOutcome.ok;
  } on MissingPluginException {
    return OpenOutcome(
        done: false, message: tr('This build cannot hand files to another app'));
  } on PlatformException catch (e) {
    if (e.code == 'missing') return OpenOutcome.nothingToOpen;
    return OpenOutcome(done: false, message: e.message ?? "Couldn't open it");
  }
}
