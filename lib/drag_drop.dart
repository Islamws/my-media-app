import 'package:flutter/material.dart';

/// Picking a file up and putting it down on a folder.
///
/// The one rule that makes this reliable on a real phone: the tile must not
/// own a long press of its own. Two recognizers on the same tile race, and
/// whichever wins first decides whether a drag ever starts, which is why the
/// same code can work on one phone and do nothing on another. Here the drag
/// owns the long press, and a hold that never moves is reported back as the
/// selection gesture the tile had before.

/// A tile that can be picked up. [child] must not have its own long press.
class DraggableTile extends StatelessWidget {
  /// What travels when this tile is picked up. One path, or the whole
  /// selection when the tile is part of it.
  final List<String> paths;
  final Widget child;

  /// Called the moment the tile leaves the surface, before the finger has
  /// moved anywhere. This is what selects it: the same press both selects and
  /// lifts, so the tile is highlighted while it follows the finger.
  final VoidCallback? onLift;

  /// Called when a folder took the drop, so the screen can clear the selection
  /// that the lift started.
  final VoidCallback? onDropped;

  /// Called when the tile was held, lifted, and put down on nothing.
  final VoidCallback? onHoldWithoutMove;

  /// Told when a drag starts and ends, so a screen can scroll a long folder
  /// while a drag is live.
  final ValueChanged<bool>? onDraggingChanged;

  final String label;
  final IconData icon;

  const DraggableTile({
    super.key,
    required this.paths,
    required this.child,
    this.onLift,
    this.onDropped,
    this.onHoldWithoutMove,
    this.onDraggingChanged,
    this.label = '',
    this.icon = Icons.insert_drive_file,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = paths.length;
    return LongPressDraggable<List<String>>(
      data: paths,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      maxSimultaneousDrags: 1,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(n > 1 ? Icons.layers : icon, size: 16, color: scheme.onPrimary),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                n > 1 ? '$n items' : label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onPrimary, fontSize: 12),
              ),
            ),
          ]),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      onDragStarted: () {
        onDraggingChanged?.call(true);
        onLift?.call();
      },
      onDragEnd: (details) {
        onDraggingChanged?.call(false);
        if (details.wasAccepted) {
          onDropped?.call();
        } else {
          onHoldWithoutMove?.call();
        }
      },
      child: child,
    );
  }
}

/// A folder that things can be dropped on. The folder under the finger is
/// outlined while it is a valid target, and a folder that would swallow the
/// file is not a target at all.
class FolderDropTarget extends StatelessWidget {
  final Widget child;

  /// Whether this folder will take these paths. Defaults to anything that is
  /// not the folder itself and not inside it.
  final bool Function(List<String> paths)? accepts;
  final void Function(List<String> paths) onDrop;

  const FolderDropTarget({
    super.key,
    required this.child,
    required this.onDrop,
    this.accepts,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<List<String>>(
      onWillAcceptWithDetails: (d) =>
          d.data.isNotEmpty && (accepts?.call(d.data) ?? true),
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, candidate, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        foregroundDecoration: candidate.isEmpty
            ? null
            : BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: scheme.primary.withValues(alpha: 0.16),
                border: Border.all(color: scheme.primary, width: 2.5),
              ),
        child: child,
      ),
    );
  }
}
