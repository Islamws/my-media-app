import 'package:flutter/foundation.dart';

/// Tapping a tab in the bottom bar sends that tab back to its start screen
/// (out of any folder, search or selection). Each page listens for its id.
class TabHome extends ChangeNotifier {
  String? tab;

  void go(String id) {
    tab = id;
    notifyListeners();
  }

  /// Runs [reset] whenever the tab with [id] is tapped. Returns the listener
  /// so the page can remove it in dispose.
  VoidCallback listen(String id, VoidCallback reset) {
    void l() {
      if (tab == id) reset();
    }

    addListener(l);
    return l;
  }
}

final TabHome tabHome = TabHome();
