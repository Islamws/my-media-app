import 'dart:ui' as ui;
import 'package:flutter/material.dart';

class NavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const NavItem(this.icon, this.selectedIcon, this.label);
}

/// Bottom area of the app: a compact frosted pill with the tabs, centred,
/// with the music mini player above it.
///
/// When [collapsed] (the user scrolled), the pill shrinks into one round
/// button on the left showing the current tab, and the mini player moves
/// down beside it. Tapping the button calls [onExpand].
class FloatingNavBar extends StatelessWidget {
  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool collapsed;
  final VoidCallback onExpand;

  /// The music mini player (shrinks to nothing when no song is loaded).
  final Widget player;

  /// Long-press on the pill (to rearrange the tabs).
  final VoidCallback? onLongPress;

  const FloatingNavBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.collapsed,
    required this.onExpand,
    required this.player,
    this.onLongPress,
  });

  static const double height = 60;
  static const double _tabWidth = 74;

  static const insets = EdgeInsets.fromLTRB(12, 6, 12, 10);

  Widget _expanded(BuildContext context) {
    return Column(
      key: const ValueKey('expanded'),
      mainAxisSize: MainAxisSize.min,
      children: [
        // The mini player is a pill of the same width as the tabs pill.
        LayoutBuilder(
          builder: (context, box) {
            final tab = ((box.maxWidth - 10) / items.length).clamp(0.0, _tabWidth);
            return Center(child: SizedBox(width: tab * items.length + 10, child: player));
          },
        ),
        const SizedBox(height: 8),
        FloatingActionPill(
          items: items,
          selected: selected,
          onTap: onSelect,
          onLongPress: onLongPress,
        ),
      ],
    );
  }

  Widget _collapsed(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = items[selected.clamp(0, items.length - 1)];
    return Row(
      key: const ValueKey('collapsed'),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Tooltip(
          message: 'Show tabs',
          child: GestureDetector(
            onTap: onExpand,
            onLongPress: onLongPress,
            child: GlassPill(
              radius: height / 2,
              child: SizedBox.square(
                dimension: height,
                child: Icon(item.selectedIcon, color: scheme.primary, size: 28),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: player),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: insets,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomLeft,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween(begin: 0.9, end: 1.0).animate(anim),
              alignment: Alignment.bottomLeft,
              child: child,
            ),
          ),
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.bottomLeft,
            children: [...previous, if (current != null) current],
          ),
          child: collapsed ? _collapsed(context) : _expanded(context),
        ),
      ),
    );
  }
}

/// The same frosted row for persistent tabs and viewer actions.
class FloatingActionPill extends StatelessWidget {
  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onTap;
  final VoidCallback? onLongPress;

  const FloatingActionPill({super.key, required this.items, required this.onTap,
    this.selected = -1, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      final tab = ((box.maxWidth - 10) / items.length)
          .clamp(0.0, FloatingNavBar._tabWidth);
      return Center(
        heightFactor: 1,
        child: GestureDetector(
          onLongPress: onLongPress,
          child: GlassPill(
            radius: FloatingNavBar.height / 2,
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < items.length; i++)
                  SizedBox(
                    width: tab,
                    height: FloatingNavBar.height - 10,
                    child: _Tab(item: items[i], selected: i == selected,
                      onTap: () => onTap(i)),
                  ),
              ]),
            ),
          ),
        ),
      );
    });
  }
}

class GlassPill extends StatelessWidget {
  final double radius;
  final Widget child;
  const GlassPill({super.key, required this.radius, required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: scheme.onSurface.withValues(alpha: 0.10),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;
  const _Tab({required this.item, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.85);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: selected
                ? scheme.onSurface.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(FloatingNavBar.height / 2),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? item.selectedIcon : item.icon, color: color, size: 22),
              const SizedBox(height: 2),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
