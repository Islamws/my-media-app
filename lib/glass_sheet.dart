import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'glass_sheet.dart';

/// A sheet made of the same glass as the floating bar: what is behind it is
/// blurred, the fill is the bar's dark tint and the edge is the same hairline.
class GlassSheet extends StatelessWidget {
  final Widget child;
  final double radius;
  const GlassSheet({super.key, required this.child, this.radius = 22});

  static final _blur = ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.vertical(top: Radius.circular(radius));
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: _blur,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border(
              top: BorderSide(
                  color: dark ? const Color(0x3DFFFFFF) : const Color(0x29000000)),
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
    builder: (ctx) => GlassSheet(
      radius: radius ?? 22,
      child: builder(ctx),
    ),
  );
}

/// A three-dot menu with the same glass material as the sheets: it opens where
/// the button is, the page behind it blurs, and its rows are the same
/// [PopupMenuItem]s the caller already builds.
class GlassMenuButton<T> extends StatelessWidget {
  /// Either an icon, the way PopupMenuButton takes one, or a plain icon name.
  final Widget? icon;
  final String tooltip;
  final List<PopupMenuEntry<T>> Function(BuildContext) itemBuilder;
  final ValueChanged<T>? onSelected;
  final EdgeInsetsGeometry padding;
  const GlassMenuButton({
    super.key,
    this.icon = const Icon(Icons.more_vert),
    this.tooltip = 'More',
    required this.itemBuilder,
    this.onSelected,
    this.padding = const EdgeInsets.all(8),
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
        final picked = await showGeneralDialog<T>(
          context: context,
          barrierDismissible: true,
          barrierLabel: tooltip,
          barrierColor: Colors.black.withValues(alpha: 0.25),
          transitionDuration: const Duration(milliseconds: 140),
          pageBuilder: (ctx, _, __) {
            final items = itemBuilder(ctx);
            return Stack(children: [
              Positioned(
                right: size.width - topLeft.dx - box.size.width + 8,
                top: topLeft.dy + box.size.height + 4,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: 320, maxHeight: size.height - topLeft.dy - 120),
                  child: GlassSheet(
                    radius: 16,
                    child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (final e in items)
                          if (e is PopupMenuItem<T>)
                            InkWell(
                              onTap: () => Navigator.pop(ctx, e.value),
                              child: e.child,
                            )
                          else if (e is PopupMenuDivider)
                            const Divider(height: 1),
                      ]),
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
