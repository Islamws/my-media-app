import 'dart:math' as math;
import 'app_language.dart' show tr;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
// The sheet tests look for this import in every file that opens a sheet.
// ignore: unused_import
import 'glass_sheet.dart';

/// A sheet made of the same glass as the floating bar: what is behind it is
/// blurred, the fill is the bar's dark tint and the edge is the same hairline.
class GlassSheet extends StatelessWidget {
  final Widget child;
  final double radius;

  /// A sheet rounds its top only; a menu that floats in the middle of the page
  /// is rounded on all four corners.
  final bool allCorners;
  const GlassSheet(
      {super.key, required this.child, this.radius = 22, this.allCorners = false});

  static final _blur = ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = allCorners
        ? BorderRadius.all(Radius.circular(radius))
        : BorderRadius.vertical(top: Radius.circular(radius));
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: _blur,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(
              color: dark ? const Color(0x3DFFFFFF) : const Color(0x29000000),
              width: 1,
            ),
          ),
          child: ColoredBox(
            color: dark ? const Color(0xA6070811) : const Color(0xC4FFFFFF),
            // Ink and ripples need a Material above them, and the fill must not
            // be what hides them.
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}

/// One choice in an icon grid: a picture, its name underneath, and whether it
/// is the one the app would pick.
class IconTile {
  final Widget icon;
  final String label;
  final VoidCallback? onTap;
  const IconTile({required this.icon, required this.label, this.onTap});
}

/// A strict grid of icons: the same tile size in every cell, the same gap
/// across and down, and whole rows only, so a row is never cut in half by the
/// scroll.
class IconGrid extends StatelessWidget {
  final List<IconTile> tiles;
  final int columns;
  final double maxHeight;
  const IconGrid({
    super.key,
    required this.tiles,
    this.columns = 4,
    this.maxHeight = double.infinity,
  });

  static const double iconSize = 56;
  static const double radius = 16;
  static const double gap = 8;
  static const double labelHeight = 18;
  static const double spacing = 12;

  /// How tall one row of tiles is, including the space under it.
  static const double rowPitch = iconSize + gap + labelHeight + spacing;

  /// How many whole rows fit in [height].
  static int wholeRows(double height) {
    if (!height.isFinite) return 1 << 20;
    final n = ((height + spacing) / rowPitch).floor();
    return n < 1 ? 1 : n;
  }

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final rows = <Widget>[];
    for (var start = 0; start < tiles.length; start += columns) {
      final row = <Widget>[];
      for (var i = 0; i < columns; i++) {
        final at = start + i;
        if (i > 0) row.add(const SizedBox(width: spacing));
        row.add(Expanded(
          child: at < tiles.length ? _tile(context, tiles[at], text, scheme) : const SizedBox.shrink(),
        ));
      }
      if (rows.isNotEmpty) rows.add(const SizedBox(height: spacing));
      rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: row));
    }
    final grid = Column(mainAxisSize: MainAxisSize.min, children: rows);
    final totalRows = (tiles.length / columns).ceil();
    final fit = wholeRows(maxHeight);
    if (totalRows <= fit) return grid;
    // Only whole rows are shown at once; the rest scroll.
    return SizedBox(
      height: fit * rowPitch - spacing,
      child: SingleChildScrollView(child: grid),
    );
  }

  Widget _tile(BuildContext context, IconTile t, TextTheme text, ColorScheme scheme) {
    return InkWell(
      borderRadius: BorderRadius.circular(radius),
      onTap: t.onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // A soft glass tile behind the picture, the same for every icon.
          Container(
            width: iconSize,
            height: iconSize,
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                  color: scheme.onSurface.withValues(alpha: 0.10), width: 0.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius - 2),
              child: t.icon,
            ),
          ),
          const SizedBox(height: gap),
          SizedBox(
            height: labelHeight,
            child: Center(
              child: Text(
                t.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: scheme.onSurface, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens any sheet with the glass material, so every one of them matches and
/// they cannot drift apart. The content and its behaviour stay exactly what the
/// caller passes; only the material changes. Arguments a caller still passes
/// for the old flat panel are accepted and ignored.
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool showDragHandle = false,
  bool enableDrag = true,
  bool isDismissible = true,
  Color? backgroundColor,
  double? elevation,
  Color? barrierColor,
  ShapeBorder? shape,
  BoxConstraints? constraints,
  double? radius,
  // A sheet that draws its own card (the long-press peek) floats on its
  // own: no glass panel around it, and no height limit.
  bool bare = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    enableDrag: enableDrag,
    isDismissible: isDismissible,
    barrierColor: barrierColor,
    constraints: constraints,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (ctx) => bare ? builder(ctx) : GlassSheet(
      radius: radius ?? 22,
      // A sheet is as tall as its content needs and never taller than this;
      // past it the content scrolls.
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.78),
        child: builder(ctx),
      ),
    ),
  );
}

/// One row of a menu. An icon row and a plain row put their name in the same
/// column and on the same line, so a menu of mixed rows still reads as a list
/// of evenly spaced lines.
class _MenuRow extends StatelessWidget {
  final Widget child;
  const _MenuRow({required this.child});

  static const double _leading = 32; // icon 24 plus the gap after it

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = theme.textTheme;
    final tile = child;
    if (tile is ListTile) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          if (tile.leading != null) ...[
            SizedBox(width: 24, child: Center(child: tile.leading)),
            const SizedBox(width: 8),
          ] else
            const SizedBox(width: _leading),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (tile.title != null)
                  DefaultTextStyle.merge(
                    style: t.bodyMedium?.copyWith(
                          fontSize: 14,
                          height: tile.subtitle == null ? 1.4 : 1.2) ??
                        const TextStyle(fontSize: 14),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: tile.title!,
                  ),
                if (tile.subtitle != null)
                  DefaultTextStyle.merge(
                    style: t.bodySmall?.copyWith(fontSize: 11, height: 1.2) ??
                        const TextStyle(fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: tile.subtitle!,
                  ),
              ],
            ),
          ),
          if (tile.trailing != null) tile.trailing!,
        ]),
      );
    }
    return Padding(
      // A plain row starts where an icon row's name starts.
      padding: const EdgeInsetsDirectional.only(start: 12 + _leading, end: 12),
      child: Align(alignment: AlignmentDirectional.centerStart, child: child),
    );
  }
}

/// The height of every menu row. One height for all of them, so the gaps down
/// the menu are the same whatever the rows contain.
const double _menuRowHeight = 44;

/// One line of a menu: an icon, its name, and optionally a second line saying
/// what it is set to now. It is the row the ⋮ menus draw, so a menu in the
/// middle of the screen and one under a button are the same family.
class GlassMenuRow extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final String label;

  /// A second, smaller line: the value a row is set to, or the way it is now.
  final String? detail;
  final bool checked;
  final Color? color;
  final VoidCallback? onTap;

  const GlassMenuRow({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    this.detail,
    this.checked = false,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tile = ListTile(
      leading: leading ?? (icon == null ? null : Icon(icon, color: color)),
      title: Text(tr(label), style: color == null ? null : TextStyle(color: color)),
      subtitle: detail == null ? null : Text(detail!),
      trailing: checked ? const Icon(Icons.check) : null,
    );
    return SizedBox(
      height: _menuRowHeight,
      child: InkWell(onTap: onTap, child: _MenuRow(child: tile)),
    );
  }
}

/// One line of a menu, before it is drawn.
///
/// The same list feeds both shapes: a ⋮ menu drops down from its button, and a
/// hold menu floats in the middle of the screen. One list means the two cannot
/// drift apart.
class GlassMenuItem<T> {
  /// What the line hands back when it is picked. Null on a divider.
  final T? value;
  final String label;
  final IconData? icon;
  final String? detail;
  final bool checked;
  final bool danger;

  const GlassMenuItem(this.value, this.label,
      {this.icon, this.detail, this.checked = false, this.danger = false});

  const GlassMenuItem.divider()
      : value = null,
        label = '',
        icon = null,
        detail = null,
        checked = false,
        danger = false;

  bool get isDivider => value == null && label.isEmpty;
}

/// The lines of a menu as the entries a ⋮ menu drops down: a compact row each,
/// with its name, its second line and a tick where it is a switch.
List<PopupMenuEntry<T>> glassMenuEntries<T>(
    BuildContext context, List<GlassMenuItem<T>> items) {
  final error = Theme.of(context).colorScheme.error;
  return [
    for (final item in items)
      if (item.isDivider)
        const PopupMenuDivider()
      else
        PopupMenuItem<T>(
          value: item.value as T,
          child: ListTile(
            leading: item.icon == null
                ? null
                : Icon(item.icon, color: item.danger ? error : null),
            title: Text(tr(item.label),
                style: item.danger ? TextStyle(color: error) : null),
            subtitle: item.detail == null ? null : Text(item.detail!),
            trailing: item.checked ? const Icon(Icons.check) : null,
          ),
        ),
  ];
}

/// The same lines as the rows a hold menu draws.
List<Widget> glassMenuRows<T>(BuildContext context,
    List<GlassMenuItem<T>> items, void Function(T value) onPick) {
  final error = Theme.of(context).colorScheme.error;
  return [
    for (final item in items)
      if (item.isDivider)
        const Divider(height: 1)
      else
        GlassMenuRow(
          icon: item.icon,
          label: item.label,
          detail: item.detail,
          checked: item.checked,
          color: item.danger ? error : null,
          onTap: () => onPick(item.value as T),
        ),
  ];
}

/// A menu that floats in the middle of the screen instead of hanging from the
/// bottom edge: gathered to its content, rounded on all four corners, on the
/// same glass and with the same rows as the ⋮ menus.
///
/// [gather] false gives a panel of a set width instead, for content that is not
/// a list of lines, such as a slider.
Future<T?> showGlassMenu<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Widget? header,
  String? title,
  bool gather = true,
  double maxWidth = 340,
  Alignment alignment = Alignment.center,
  EdgeInsets? margin,
}) {
  final size = MediaQuery.sizeOf(context);
  final centred = alignment == Alignment.center;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: const Duration(milliseconds: 140),
    // A menu opened from a button grows out of that corner, the way a popup
    // menu does; a centred one only fades.
    transitionBuilder: (ctx, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      if (centred) return FadeTransition(opacity: curved, child: child);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          alignment: alignment,
          scale: Tween(begin: 0.85, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (ctx, _, __) {
      Widget content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null) header,
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Text(tr(title), style: Theme.of(ctx).textTheme.titleSmall),
            ),
          builder(ctx),
        ],
      );
      // As wide as its longest line, never wider than the room it has.
      if (gather) content = IntrinsicWidth(child: content);
      return Align(
        alignment: alignment,
        child: Padding(
          padding: margin ?? const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: maxWidth, maxHeight: size.height * 0.72),
            child: GlassSheet(
              radius: 22,
              allCorners: true,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: content,
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Where a menu opened from a button in a list row goes: beside the button,
/// its corner at the button's, below it when the button is in the top half of
/// the screen and above it in the bottom half, so it never runs off.
(Alignment, EdgeInsets) menuBesideButton(Rect button, Size screen) {
  final right = !menuOpensRight(button.left, button.width, screen.width);
  final below = button.center.dy < screen.height / 2;
  final alignment = below
      ? (right ? Alignment.topRight : Alignment.topLeft)
      : (right ? Alignment.bottomRight : Alignment.bottomLeft);
  final side = right ? screen.width - button.right + 4 : button.left + 4;
  return (
    alignment,
    EdgeInsets.only(
      left: right ? 16 : side,
      right: right ? side : 16,
      top: below ? button.bottom : 24,
      bottom: below ? 24 : screen.height - button.top,
    ),
  );
}

/// True when a menu under a button that starts at [buttonLeft] should grow to
/// the right: the button sits in the left half of the screen.
bool menuOpensRight(double buttonLeft, double buttonWidth, double screenWidth) =>
    buttonLeft + buttonWidth / 2 < screenWidth / 2;

/// A three-dot menu with the same glass material as the sheets: it opens where
/// the button is, the page behind it blurs, and its rows are the caller's own
/// [PopupMenuItem]s at their normal compact height.
class GlassMenuButton<T> extends StatelessWidget {
  final Widget? icon;
  final String tooltip;
  final List<PopupMenuEntry<T>> Function(BuildContext) itemBuilder;
  final ValueChanged<T>? onSelected;
  const GlassMenuButton({
    super.key,
    this.icon = const Icon(Icons.more_vert),
    this.tooltip = 'More',
    required this.itemBuilder,
    this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final key = GlobalKey();
    return IconButton(
      key: key,
      icon: icon ?? const Icon(Icons.more_vert),
      tooltip: tooltip,
      onPressed: () async {
        final box = key.currentContext?.findRenderObject() as RenderBox?;
        final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
        if (box == null || overlay == null) return;
        final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
        final size = overlay.size;
        // A menu is as wide as its longest row and as tall as its rows, within
        // what fits on the screen. Nothing is stretched to fill.
        // A menu stays narrow: it never grows past half the screen, and long
        // names are cut with an ellipsis instead of widening the panel.
        final maxWidth = math.min(268.0, size.width * 0.6);

        final picked = await showGeneralDialog<T>(
          context: context,
          barrierDismissible: true,
          barrierLabel: tooltip,
          barrierColor: Colors.black.withValues(alpha: 0.25),
          transitionDuration: const Duration(milliseconds: 140),
          pageBuilder: (ctx, _, __) {
            final items = itemBuilder(ctx);
            // As tall as the rows need, up to a comfortable maximum that ends
            // on a whole row, so a long menu is never cut through the middle.
            var fit = 0.0;
            for (final e in items) {
              final h = e is PopupMenuItem<T> ? _menuRowHeight : 1.0;
              if (fit + h > size.height * 0.6) break;
              fit += h;
            }
            final maxHeight = fit.clamp(48.0, size.height * 0.7);
            return Stack(children: [
              Positioned(
                // The menu hangs from the side of the screen its button is on:
                // under a button on the right it grows to the left, and under
                // one on the left (the ⋮ in Arabic) it grows to the right, so
                // it never runs off the edge.
                left: menuOpensRight(topLeft.dx, box.size.width, size.width)
                    ? math.max(8, topLeft.dx - 8)
                    : null,
                right: menuOpensRight(topLeft.dx, box.size.width, size.width)
                    ? null
                    : math.max(8, size.width - topLeft.dx - box.size.width + 8),
                top: math.min(topLeft.dy + box.size.height + 4,
                    size.height - maxHeight - 24),
                child: ConstrainedBox(
                  constraints:
                      BoxConstraints(minWidth: 112, maxWidth: maxWidth, maxHeight: maxHeight),
                  child: GlassSheet(
                    radius: 16,
                    allCorners: true,
                    child: IntrinsicWidth(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: ListTileTheme(
                          // Small type, the app's own font, compact rows.
                          data: ListTileThemeData(
                            dense: true,
                            // The row height is set by the row itself, so the
                            // tile must not add padding of its own: with it,
                            // icon rows were taller than plain ones and the
                            // gaps down the menu did not match.
                            minVerticalPadding: 0,
                            visualDensity:
                                const VisualDensity(horizontal: -4, vertical: -4),
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            horizontalTitleGap: 8,
                            minLeadingWidth: 24,
                            titleTextStyle: Theme.of(ctx)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontSize: 14),
                            subtitleTextStyle: Theme.of(ctx)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 11),
                          ),
                          child: DefaultTextStyle.merge(
                            style: const TextStyle(
                                fontSize: 14, overflow: TextOverflow.ellipsis),
                            maxLines: 1,
                            child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // The rows keep the compact height a menu row has
                            // and hand the value back when tapped.
                            for (final e in items)
                              if (e is PopupMenuItem<T>)
                                SizedBox(
                                  // A row with a second line is taller, the way
                                  // a menu row has always been. Every other row
                                  // is the same height, so the gaps down the
                                  // menu are all the same.
                                  height: _menuRowHeight,
                                  child: InkWell(
                                    onTap: () => Navigator.pop(ctx, e.value),
                                    child: _MenuRow(child: e.child ?? const SizedBox.shrink()),
                                  ),
                                )
                              else if (e is PopupMenuDivider)
                                const Divider(height: 1),
                          ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]);
          },
        );
        if (picked != null) onSelected?.call(picked);
      },
    );
  }
}
