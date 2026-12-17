import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// One item of a grid, marked with the id the drag hands back.
class DragSelectItem extends StatelessWidget {
  final String id;
  final Widget child;
  const DragSelectItem({super.key, required this.id, required this.child});

  @override
  Widget build(BuildContext context) => MetaData(metaData: id, child: child);
}

/// Hold a finger on a grid and swipe: everything the finger passes over is
/// ticked, and dragging back over it unticks it again.
///
/// A long press wins the gesture, so a short drag still scrolls the grid and a
/// long press never scrolls it. The finger reaching the top or bottom edge
/// scrolls the grid under it, so a long list can be swept in one go.
class DragSelectArea extends StatefulWidget {
  final Widget child;

  /// The grid's own controller, used for the edge scrolling.
  final ScrollController? controller;

  /// The long press started: turn selection on.
  final VoidCallback? onBegin;

  /// The finger is on this item now: tick it, or untick it if it was ticked.
  final ValueChanged<String>? onEnter;

  /// How close to an edge starts scrolling, and how fast it scrolls.
  final double edge;
  final double speed;

  /// Off means the grid's own gestures win: used where a long press already
  /// means something else (Files lifts a file to drag it into a folder).
  final bool enabled;

  const DragSelectArea({
    super.key,
    required this.child,
    this.controller,
    this.onBegin,
    this.onEnter,
    this.edge = 72,
    this.speed = 16,
    this.enabled = true,
  });

  @override
  State<DragSelectArea> createState() => _DragSelectAreaState();
}

class _DragSelectAreaState extends State<DragSelectArea> {
  String? _last;
  Offset? _at;
  Timer? _scroller;
  bool _active = false;

  @override
  void dispose() {
    _scroller?.cancel();
    super.dispose();
  }

  /// The id of the item under a global position, if there is one.
  String? _idAt(Offset global) {
    final result = HitTestResult();
    final view = View.maybeOf(context);
    WidgetsBinding.instance.hitTestInView(result, global, view?.viewId ?? 0);
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData) {
        final data = target.metaData;
        if (data is String && data.isNotEmpty) return data;
      }
    }
    return null;
  }

  void _enter(Offset global) {
    _at = global;
    final id = _idAt(global);
    if (id == null || id == _last) return;
    _last = id;
    widget.onEnter?.call(id);
  }

  void _begin(LongPressStartDetails d) {
    _active = true;
    widget.onBegin?.call();
    _last = null;
    _enter(d.globalPosition);
  }

  void _move(LongPressMoveUpdateDetails d) {
    if (!_active) return;
    _enter(d.globalPosition);
    _maybeScroll();
  }

  void _end() {
    _active = false;
    _at = null;
    _last = null;
    _scroller?.cancel();
    _scroller = null;
  }

  /// Scrolls while the finger sits near the top or bottom edge, and keeps
  /// ticking whatever comes under it.
  void _maybeScroll() {
    final at = _at;
    final box = context.findRenderObject();
    if (at == null || box is! RenderBox || !box.hasSize) return _stopScroll();
    final local = box.globalToLocal(at);
    final down = local.dy > box.size.height - widget.edge;
    final up = local.dy < widget.edge;
    if (!down && !up) return _stopScroll();
    if (_scroller != null) return;
    _scroller = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final c = widget.controller;
      if (c == null || !c.hasClients) return;
      final p = c.position;
      final next = (p.pixels + (down ? widget.speed : -widget.speed))
          .clamp(p.minScrollExtent, p.maxScrollExtent);
      if (next == p.pixels) return;
      c.jumpTo(next);
      final at = _at;
      if (at != null) _enter(at);
    });
  }

  void _stopScroll() {
    _scroller?.cancel();
    _scroller = null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPressStart: _begin,
      onLongPressMoveUpdate: _move,
      onLongPressEnd: (_) => _end(),
      onLongPressCancel: _end,
      child: widget.child,
    );
  }
}
