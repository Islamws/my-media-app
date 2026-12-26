import 'package:flutter/material.dart';
import 'app_language.dart' show tr;
import 'package:flutter/services.dart';

const _channel = MethodChannel('allinone/auth');

/// Asks for the fingerprint (or face / screen lock). True when it passed.
/// Explains to the user when it fails for a reason other than "cancel".
Future<bool> authenticate(BuildContext context, String title) async {
  String r;
  try {
    r = await _channel.invokeMethod<String>('authenticate', {'title': title}) ?? 'error';
  } on MissingPluginException {
    return true; // desktop test build: no lock screen
  } catch (e) {
    r = 'error:$e';
  }
  if (r == 'ok') return true;
  if (r == 'cancel' || !context.mounted) return false;
  final msg = switch (r) {
    'none' => 'Set up a fingerprint or a screen lock in the phone settings first.',
    'unsupported' => 'This phone is too old for fingerprint unlock in apps.',
    _ => "Couldn't check the fingerprint (${r.replaceFirst('error:', '')}).",
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr(msg))));
  return false;
}
