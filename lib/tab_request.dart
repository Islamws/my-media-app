import 'package:flutter/foundation.dart';

/// Asks the home screen to switch to a tab. A share that just landed uses it
/// to bring the Photos, Videos or Files tab forward so the user sees what
/// was saved.
final ValueNotifier<String?> tabRequest = ValueNotifier<String?>(null);
