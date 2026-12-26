import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'app_language.dart' show tr;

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
/// The bar follows the scroll, not the touch: it hides once he has scrolled
/// down a little, comes back the moment he scrolls up or reaches the top, and
/// never takes a touch for itself. A fling ends in one of the two settled
/// states, never half way, because only this flag drives the animation.
class ScrollBarFollower {
  /// How far he must scroll down before the bar goes away.
  static const double downThreshold = 24;

  /// How far back up brings it out again.
  static const double upThreshold = 12;

  /// Near the top the bar is always out.
  static const double topEdge = 8;

  bool hidden = false;
  double _last = 0;
  double _down = 0;
  double _up = 0;

  /// The bar's state when the scroll started at [pixels].
  bool start(double pixels) {
    _last = pixels;
    _down = 0;
    _up = 0;
    if (pixels <= topEdge) hidden = false;
    return hidden;
  }

  /// The bar's state after the list moved to [pixels]. The distance is added up
  /// since he last changed direction, so a slow drag and a fling both count.
  bool update(double pixels) {
    if (pixels <= topEdge) {
      hidden = false;
      _last = pixels;
      _down = 0;
      _up = 0;
      return hidden;
    }
    final moved = pixels - _last;
    _last = pixels;
    if (moved > 0) {
      _down += moved;
      _up = 0;
      if (!hidden && _down >= downThreshold) {
        hidden = true;
        _down = 0;
      }
    } else if (moved < 0) {
      _up -= moved;
      _down = 0;
      if (hidden && _up >= upThreshold) {
        hidden = false;
        _up = 0;
      }
    }
    return hidden;
  }
}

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
          message: tr('Show tabs'),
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
  final BorderRadius? borderRadius;
  const GlassPill({super.key, required this.radius, required this.child, this.borderRadius});

  static final _blur = ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final shape = borderRadius ?? BorderRadius.circular(radius);
    // Don't paint a box shadow behind the glass: its fill dims the part of
    // the backdrop we want to see, even inside the rounded clip.
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: _blur,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: dark ? const Color(0x3DFFFFFF) : const Color(0x29000000)),
          ),
          child: ColoredBox(
            color: dark ? const Color(0xA6070811) : const Color(0xC4FFFFFF),
            child: borderRadius == null ? child : Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatefulWidget {
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;
  const _Tab({required this.item, required this.selected, required this.onTap});

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  // Lit while a finger is on it, so a tap reads the same as a selected tab.
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = widget.selected || _down;
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.85);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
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
