import 'package:flutter/material.dart';
import 'app_language.dart' show tr;
import 'nav_bar.dart' show GlassPill, FloatingNavBar;
import 'glass_sheet.dart';

/// One button of the selection bar.
class SelAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
  const SelAction(this.icon, this.label, this.onTap, {this.danger = false});
}

/// Holds each tab's selection buttons; the home screen shows the current
/// tab's buttons above the tab bar.
class SelectionBars extends ChangeNotifier {
  final Map<String, List<SelAction>> _bars = {};

  List<SelAction>? of(String tab) => _bars[tab];

  /// Sets (or with null, removes) [tab]'s buttons. Safe to call from build.
  void set(String tab, List<SelAction>? actions) {
    final had = _bars.containsKey(tab);
    if (actions == null || actions.isEmpty) {
      _bars.remove(tab);
      if (!had) return; // nothing changed
    } else {
      _bars[tab] = actions; // fresh buttons (they hold the current selection)
    }
    // Only the bar above the tabs listens, so this can't loop back into
    // the page that called us.
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      notifyListeners();
    });
  }

  bool _scheduled = false;
}

final SelectionBars selectionBars = SelectionBars();

/// The glass pill with the selection buttons (icon above its name).
/// Shows up to [maxShown] buttons; the rest go under "More".
class SelectionPill extends StatelessWidget {
  final List<SelAction> actions;
  final int maxShown;
  const SelectionPill({super.key, required this.actions, this.maxShown = 6});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final overflow = actions.length > maxShown;
    final shown = overflow ? actions.take(maxShown - 1).toList() : actions;
    final rest = overflow ? actions.skip(maxShown - 1).toList() : const <SelAction>[];

    Widget button(IconData icon, String label, VoidCallback onTap, {bool danger = false}) {
      final c = danger ? scheme.error : scheme.onSurface;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(FloatingNavBar.height / 2),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 23, color: c),
              const SizedBox(height: 3),
              Text(tr(label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: c.withValues(alpha: 0.9))),
            ],
          ),
        ),
      );
    }

    return GlassPill(
      radius: FloatingNavBar.height / 2,
      child: SizedBox(
        height: FloatingNavBar.height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Row(children: [
            for (final a in shown) button(a.icon, a.label, a.onTap, danger: a.danger),
            if (overflow)
              button(Icons.more_horiz, 'More', () async {
                final pick = await showGlassSheet<SelAction>(
                  context: context,
                  showDragHandle: true,
                  builder: (ctx) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      for (final a in rest)
                        ListTile(
                          leading: Icon(a.icon, color: a.danger ? scheme.error : null),
                          title: Text(a.label,
                              style: a.danger ? TextStyle(color: scheme.error) : null),
                          onTap: () => Navigator.pop(ctx, a),
                        ),
                    ]),
                  ),
                );
                pick?.onTap();
              }),
          ]),
        ),
      ),
    );
  }
}

/// For pages with their own screen (not a tab): the pill floating at the
/// bottom, the same width as the tab bar.
class BottomSelectionPill extends StatelessWidget {
  final List<SelAction> actions;
  const BottomSelectionPill({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        // heightFactor 1 keeps the bar only as tall as the pill. Without it
        // Center fills the whole height it is given, and as a Scaffold
        // bottomNavigationBar that is the whole screen, which squeezes the
        // list behind it down to nothing.
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: SelectionPill(actions: actions),
          ),
        ),
      ),
    );
  }
}
