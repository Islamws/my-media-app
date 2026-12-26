import 'diagnostics.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'crop_box.dart';
import 'crop_overlay.dart';
import 'library.dart' show baseName;
import 'photo_editor.dart';
import 'photo_filters.dart';
import 'app_language.dart' show tr;

const _accent = Color(0xFF00E5CC);

enum _Tool { crop, filter, adjust, pen, text, sticker, blur, mosaic, frame, retouch }

const _palette = <Color>[
  Colors.white,
  Colors.black,
  Color(0xFFFF5252),
  Color(0xFFFFD740),
  Color(0xFF69F0AE),
  Color(0xFF40C4FF),
  Color(0xFFE040FB),
];

const _stickers = <String>[
  '😀', '😍', '🔥', '⭐', '❤️', '👍', '😂', '🎉',
  '✅', '❌', '➡️', '❓', '💡', '📌', '👀', '🙏',
];

/// Photo editor: crop, rotate, looks, sliders, pen, text, stickers and blur.
/// Always writes a new file; the original is never touched.
class PhotoEditorPage extends StatefulWidget {
  final String path;
  const PhotoEditorPage({super.key, required this.path});

  @override
  State<PhotoEditorPage> createState() => _PhotoEditorPageState();
}

class _PhotoEditorPageState extends State<PhotoEditorPage> {
  ui.Image? _image;
  PhotoEdit _edit = PhotoEdit();
  final _undo = <PhotoEdit>[];
  final _redo = <PhotoEdit>[];
  _Tool _tool = _Tool.crop;
  String? _error;
  bool _saving = false;

  // crop
  late CropGesture _crop = CropGesture(Rect.fromLTWH(0, 0, 1, 1));

  // pen
  Color _penColor = Colors.white;
  double _penWidth = 0.008;
  bool _eraser = false;
  Stroke? _stroke;
  // Doodle shapes: an object until the picture is saved.
  ShapeKind? _shape;
  int _selShape = -1;
  bool _movingShape = false;
  bool _resizingShape = false;
  Rect _shapeStart = Rect.zero;
  // Pinch to zoom and two-finger pan on the marking canvas.
  double _zoom = 1.0;
  Offset _pan = Offset.zero;
  double _lastScale = 1.0;
  bool _pinching = false;

  // text / sticker / blur selection
  int _selText = -1;
  int _selBlur = -1;
  int _selMosaic = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Where a corner handle sits, in 0..1 of the picture.
  static const _handleReach = 0.055;

  bool _nearHandle(ShapeMark s, Offset p) {
    for (final c in [
      s.bounds.topLeft,
      s.bounds.topRight,
      s.bounds.bottomLeft,
      s.bounds.bottomRight,
    ]) {
      if ((c - p).distance <= _handleReach) return true;
    }
    return false;
  }

  /// A finger down while a shape tool is picked: grab a handle, drag the shape
  /// he already has, select the one under his finger, or start a new one.
  void _startShape(Offset p) {
    if (_selShape >= 0 && _selShape < _edit.shapes.length) {
      final sel = _edit.shapes[_selShape];
      if (_nearHandle(sel, p)) {
        _pushUndo();
        _resizingShape = true;
        _shapeStart = sel.bounds;
        return;
      }
      if (sel.hitTest(p, _handleReach / 2)) {
        _pushUndo();
        _movingShape = true;
        return;
      }
    }
    for (var i = _edit.shapes.length - 1; i >= 0; i--) {
      if (_edit.shapes[i].hitTest(p, _handleReach / 2)) {
        setState(() => _selShape = i);
        _pushUndo();
        _movingShape = true;
        return;
      }
    }
    _pushUndo();
    setState(() {
      _selShape = -1;
      final kind = _shape!;
      final mark = ShapeMark(kind, p, p, _penColor, _penWidth,
          points: kind == ShapeKind.squiggle ? [p] : null);
      _edit.shapes.add(mark);
      _selShape = _edit.shapes.length - 1;
      _resizingShape = true; // the finger is dragging the far corner
      _shapeStart = Rect.fromPoints(p, p);
    });
  }

  void _updateShape(Offset p) {
    if (_selShape < 0 || _selShape >= _edit.shapes.length) return;
    final shape = _edit.shapes[_selShape];
    if (_resizingShape) {
      final from = _shapeStart;
      // The corner opposite the one being dragged stays put.
      final anchor = Offset(
        (p.dx < from.center.dx) ? from.right : from.left,
        (p.dy < from.center.dy) ? from.bottom : from.top,
      );
      final box = Rect.fromPoints(anchor, p);
      setState(() {
        if (shape.kind == ShapeKind.squiggle) {
          shape.fitInto(box);
        } else {
          shape.start = box.topLeft;
          shape.end = box.bottomRight;
        }
      });
      return;
    }
    if (_movingShape) {
      setState(() {
        // Move by the step the finger took, not to the finger.
        if (_lastShapePoint != null) shape.moveBy(p - _lastShapePoint!);
        _lastShapePoint = p;
      });
      return;
    }
    setState(() {
      shape.end = p;
      if (shape.kind == ShapeKind.squiggle) shape.points.add(p);
      _lastShapePoint = p;
    });
  }

  Offset? _lastShapePoint;

  void _endShape() {
    if (_selShape >= 0 && _selShape < _edit.shapes.length) {
      final shape = _edit.shapes[_selShape];
      final tiny = shape.bounds.width < 0.02 && shape.bounds.height < 0.02;
      if (tiny) {
        setState(() {
          _edit.shapes.removeAt(_selShape);
          _selShape = -1;
        });
      }
    }
    _movingShape = false;
    _resizingShape = false;
    _lastShapePoint = null;
  }

  /// Copies the selected shape a little down and across, and selects the copy,
  /// so it can be dragged straight to where he wants it.
  void _duplicateShape() {
    if (_selShape < 0 || _selShape >= _edit.shapes.length) return;
    _pushUndo();
    final copy = _edit.shapes[_selShape].copy()..moveBy(const Offset(0.04, 0.04));
    setState(() {
      _edit.shapes.add(copy);
      _selShape = _edit.shapes.length - 1;
    });
  }

  Future<void> _load() async {
    try {
      final img = await loadPhotoForEdit(widget.path);
      if (!mounted) return;
      setState(() => _image = img);
    } catch (e) {
      if (mounted) setState(() => _error = 'Couldn\'t open this photo');
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ history

  void _pushUndo() {
    _undo.add(_edit.copy());
    if (_undo.length > 40) _undo.removeAt(0);
    _redo.clear();
  }

  void _undoStep() {
    if (_undo.isEmpty) return;
    setState(() {
      _redo.add(_edit.copy());
      _edit = _undo.removeLast();
      _stroke = null;
      _selText = -1;
      _selBlur = -1;
      _crop = CropGesture(_rectOf(_edit.crop));
    });
  }

  void _redoStep() {
    if (_redo.isEmpty) return;
    setState(() {
      _undo.add(_edit.copy());
      _edit = _redo.removeLast();
      _stroke = null;
      _selText = -1;
      _selBlur = -1;
      _crop = CropGesture(_rectOf(_edit.crop));
    });
  }

  // ------------------------------------------------------------ save

  Future<void> _save() async {
    final img = _image;
    if (img == null || _saving) return;
    setState(() => _saving = true);
    try {
      final dir = widget.path.substring(0, widget.path.lastIndexOf('/'));
      var dest = '$dir/${editedName(baseName(widget.path), DateTime.now())}';
      var n = 1;
      while (File(dest).existsSync()) {
        dest = '$dir/${editedName(baseName(widget.path), DateTime.now()).replaceFirst('.jpg', '_$n.jpg')}';
        n++;
      }
      await savePhotoEdit(image: img, edit: _edit, sourcePath: widget.path, destPath: dest);
      if (!mounted) return;
      Navigator.pop(context, dest);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$e';
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_edit.isEdited) return true;
    final keep = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Discard your edits?')),
        content: Text(tr('The original photo is unchanged.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Keep editing'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Discard'))),
        ],
      ),
    );
    return keep ?? false;
  }

  // ------------------------------------------------------------ picture

  Widget _preview() {
    final img = _image;
    if (img == null) {
      return Center(
        child: _error == null
            ? const CircularProgressIndicator()
            : Text(_error!, style: const TextStyle(color: Colors.white70)),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final (rotW, rotH) =
          rotatedSize(img.width.toDouble(), img.height.toDouble(), _edit.quarterTurns);
      final scale = math.min(box.maxWidth / rotW, box.maxHeight / rotH);
      final area = Rect.fromCenter(
        center: Offset(box.maxWidth / 2, box.maxHeight / 2),
        width: rotW * scale,
        height: rotH * scale,
      );
      final canvas = Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _PreviewPainter(img, _edit, area, selectedShape: _selShape)),
        if (_tool == _Tool.crop) _cropLayer(area) else _markLayer(area),
      ]);
      if (_tool == _Tool.crop) return canvas;
      return Stack(fit: StackFit.expand, children: [
        // Scaling and moving here means the gestures inside it stay in the
        // picture's own coordinates, so a stroke drawn while zoomed lands on
        // the right pixels when the picture is saved.
        ClipRect(
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..translate(_pan.dx, _pan.dy)
              ..scale(_zoom),
            child: canvas,
          ),
        ),
        if (_zoom > 1.01 || _pan != Offset.zero)
          Positioned(
            right: 8,
            bottom: 8,
            child: Material(
              color: Colors.black.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(20),
              child: IconButton(
                tooltip: tr('Fit the picture'),
                icon: const Icon(Icons.fit_screen, size: 20, color: Colors.white),
                onPressed: () => setState(() {
                  _zoom = 1.0;
                  _pan = Offset.zero;
                }),
              ),
            ),
          ),
      ]);
    });
  }

  Rect _cropPixels(Rect area) => Rect.fromLTWH(
        area.left + _crop.box.left * area.width,
        area.top + _crop.box.top * area.height,
        _crop.box.width * area.width,
        _crop.box.height * area.height,
      );

  Offset _unit(Offset p, Rect area) => Offset(
        ((p.dx - area.left) / area.width).clamp(0.0, 1.0),
        ((p.dy - area.top) / area.height).clamp(0.0, 1.0),
      );

  Widget _cropLayer(Rect area) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: (d) => _crop.begin(_unit(d.localFocalPoint, area),
          _cropPixels(area), area, d.pointerCount),
      onScaleUpdate: (d) {
        setState(() {
          _crop.update(_unit(d.localFocalPoint, area), d.scale);
          _edit.crop = _boxOf(_crop.box);
        });
      },
      child: CustomPaint(
        painter: CropPainter(_cropPixels(area), accent: _accent),
        size: Size.infinite,
      ),
    );
  }

  Widget _markLayer(Rect area) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final p = _unit(d.localPosition, area);
        if (_tool == _Tool.text || _tool == _Tool.sticker) {
          setState(() => _selText = _hitText(d.localPosition, area));
        } else if (_tool == _Tool.blur || _tool == _Tool.retouch) {
          setState(() => _selBlur = _hitBlur(p));
        } else if (_tool == _Tool.mosaic) {
          setState(() => _selMosaic = _hitMosaic(p));
        }
      },
      // One finger draws or moves; two fingers zoom and move the picture.
      onScaleStart: (d) {
        _lastScale = 1.0;
        _pinching = d.pointerCount > 1;
        if (_pinching) {
          _cancelStroke();
          return;
        }
        if (_tool == _Tool.pen) {
          final p = _unit(d.localFocalPoint, area);
          if (_shape != null) {
            _startShape(p);
            return;
          }
          _pushUndo();
          if (_eraser) {
            _eraseAt(p, area);
          } else {
            _stroke = Stroke([p], _penColor, _penWidth);
            setState(() => _edit.strokes.add(_stroke!));
          }
          return;
        }
        if (_tool == _Tool.text || _tool == _Tool.sticker) {
          final hit = _hitText(d.localFocalPoint, area);
          setState(() => _selText = hit);
        } else if (_tool == _Tool.blur || _tool == _Tool.retouch) {
          setState(() => _selBlur = _hitBlur(_unit(d.localFocalPoint, area)));
        } else if (_tool == _Tool.mosaic) {
          setState(() => _selMosaic = _hitMosaic(_unit(d.localFocalPoint, area)));
        }
      },
      onScaleUpdate: (d) {
        // A second finger turns the gesture into zoom and pan, and whatever
        // the first finger had started is dropped so no stray mark is left.
        if (d.pointerCount > 1) {
          if (!_pinching) {
            _pinching = true;
            _cancelStroke();
            _lastScale = 1.0;
          }
          setState(() {
            _zoom = (_zoom * (d.scale / _lastScale)).clamp(1.0, 8.0);
            _lastScale = d.scale;
            _pan += d.focalPointDelta;
            _keepInView();
          });
          return;
        }
        if (_pinching) return; // still lifting fingers
        final p = _unit(d.localFocalPoint, area);
        if (_tool == _Tool.pen) {
          if (_shape != null) {
            _updateShape(p);
            return;
          }
          if (_eraser) {
            _eraseAt(p, area);
          } else if (_stroke != null) {
            setState(() => _stroke!.points.add(p));
          }
          return;
        }
        final dx = d.focalPointDelta.dx / area.width;
        final dy = d.focalPointDelta.dy / area.height;
        if ((_tool == _Tool.text || _tool == _Tool.sticker) && _selText >= 0) {
          final t = _edit.texts[_selText];
          setState(() => t.at = Offset(
                (t.at.dx + dx).clamp(0.0, 1.0),
                (t.at.dy + dy).clamp(0.0, 1.0),
              ));
        } else if (_tool == _Tool.mosaic && _selMosaic >= 0) {
          final m = _edit.mosaics[_selMosaic];
          setState(() => m.rect = Rect.fromLTWH(
                (m.rect.left + dx).clamp(0.0, 1.0 - m.rect.width),
                (m.rect.top + dy).clamp(0.0, 1.0 - m.rect.height),
                m.rect.width,
                m.rect.height,
              ));
        } else if ((_tool == _Tool.blur || _tool == _Tool.retouch) && _selBlur >= 0) {
          final b = _edit.blurs[_selBlur];
          setState(() => b.rect = Rect.fromLTWH(
                (b.rect.left + dx).clamp(0.0, 1.0 - b.rect.width),
                (b.rect.top + dy).clamp(0.0, 1.0 - b.rect.height),
                b.rect.width,
                b.rect.height,
              ));
        }
      },
      onScaleEnd: (_) {
        if (_pinching) {
          _pinching = false;
          _lastScale = 1.0;
          return;
        }
        if (_tool == _Tool.pen && _eraser) _pushUndoIfErased();
        if (_tool == _Tool.pen && _shape != null) _endShape();
        _stroke = null;
      },
    );
  }

  /// Drops the stroke a second finger interrupted, so nothing stray is left.
  void _cancelStroke() {
    final stroke = _stroke;
    _stroke = null;
    if (stroke == null) return;
    setState(() => _edit.strokes.remove(stroke));
  }

  /// Keeps the picture from being dragged off the screen when zoomed in.
  void _keepInView() {
    final limit = 400.0 * (_zoom - 1.0);
    _pan = Offset(_pan.dx.clamp(-limit, limit), _pan.dy.clamp(-limit, limit));
  }

  bool _erasedSomething = false;

  void _eraseAt(Offset p, Rect area) {
    final reach = 0.035 + _penWidth;
    final hit = _edit.strokes.where((s) => distanceToPath(s.points, p) <= reach).toList();
    if (hit.isEmpty) return;
    _erasedSomething = true;
    setState(() => _edit.strokes.removeWhere(hit.contains));
  }

  void _pushUndoIfErased() {
    if (!_erasedSomething) return;
    _erasedSomething = false;
    // The strokes are already gone; keep one undo step for the whole erase.
    _redo.clear();
  }

  int _hitText(Offset p, Rect area) {
    for (var i = _edit.texts.length - 1; i >= 0; i--) {
      final t = _edit.texts[i];
      final c = Offset(area.left + t.at.dx * area.width, area.top + t.at.dy * area.height);
      if ((p - c).distance < math.max(30, t.size * area.height * 1.2)) return i;
    }
    return -1;
  }

  int _hitMosaic(Offset p) {
    for (var i = _edit.mosaics.length - 1; i >= 0; i--) {
      if (_edit.mosaics[i].rect.contains(p)) return i;
    }
    return -1;
  }

  int _hitBlur(Offset p) {
    for (var i = _edit.blurs.length - 1; i >= 0; i--) {
      if (_edit.blurs[i].rect.contains(p)) return i;
    }
    return -1;
  }

  static CropBox _boxOf(Rect r) => CropBox(r.left, r.top, r.right, r.bottom);

  static Rect _rectOf(CropBox c) => Rect.fromLTWH(c.l, c.t, c.width, c.height);

  // ------------------------------------------------------------ panels

  Widget _panel() {
    return Container(
      color: const Color(0xFF141414),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final tool in _Tool.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _toolChip(tool),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            ..._toolControls(),
          ],
        ),
      ),
    );
  }

  Widget _toolChip(_Tool tool) {
    final on = _tool == tool;
    final (icon, label) = switch (tool) {
      _Tool.crop => (Icons.crop, 'Crop'),
      _Tool.filter => (Icons.auto_awesome, 'Filters'),
      _Tool.adjust => (Icons.tune, 'Adjust'),
      _Tool.pen => (Icons.edit, 'Pen'),
      _Tool.text => (Icons.title, 'Text'),
      _Tool.sticker => (Icons.emoji_emotions_outlined, 'Sticker'),
      _Tool.blur => (Icons.blur_on, 'Blur'),
      _Tool.mosaic => (Icons.grid_on, 'Mosaic'),
      _Tool.frame => (Icons.crop_original, 'Frame'),
      _Tool.retouch => (Icons.face_retouching_natural, 'Retouch'),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() {
        _tool = tool;
        _selText = -1;
        _selBlur = -1;
        _selMosaic = -1;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: on ? _accent.withValues(alpha: 0.18) : Colors.white10,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? _accent : Colors.transparent),
        ),
        child: Row(children: [
          Icon(icon, size: 18, color: on ? _accent : Colors.white70),
          const SizedBox(width: 6),
          Text(tr(label),
              style: TextStyle(fontSize: 13, color: on ? _accent : Colors.white70)),
        ]),
      ),
    );
  }

  List<Widget> _toolControls() {
    switch (_tool) {
      case _Tool.crop:
        return [
          Row(children: [
            IconButton(
              tooltip: tr('Turn left'),
              icon: const Icon(Icons.rotate_left),
              onPressed: () => setState(() {
                _pushUndo();
                _edit.quarterTurns = (_edit.quarterTurns + 3) % 4;
              }),
            ),
            IconButton(
              tooltip: tr('Turn right'),
              icon: const Icon(Icons.rotate_right),
              onPressed: () => setState(() {
                _pushUndo();
                _edit.quarterTurns = (_edit.quarterTurns + 1) % 4;
              }),
            ),
            IconButton(
              tooltip: tr('Flip across'),
              icon: const Icon(Icons.flip),
              onPressed: () => setState(() {
                _pushUndo();
                _edit.flipH = !_edit.flipH;
              }),
            ),
            IconButton(
              tooltip: tr('Flip down'),
              icon: const Icon(Icons.flip_camera_android),
              onPressed: () => setState(() {
                _pushUndo();
                _edit.flipV = !_edit.flipV;
              }),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() {
                _pushUndo();
                _edit.crop = CropBox.full;
                _crop = CropGesture(Rect.fromLTWH(0, 0, 1, 1));
              }),
              child: Text(tr('Whole photo')),
            ),
          ]),
          SizedBox(
            height: 34,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final (label, ratio) in const [
                ('Free', null),
                ('1:1', 1.0),
                ('4:5', 4 / 5),
                ('3:4', 3 / 4),
                ('16:9', 16 / 9),
                ('9:16', 9 / 16),
                ('3:2', 3 / 2),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    label: Text(tr(label)),
                    onPressed: () => setState(() {
                      _pushUndo();
                      if (ratio == null) {
                        _edit.crop = CropBox.full;
                      } else {
                        final img = _image!;
                        final (rotW, rotH) = rotatedSize(
                            img.width.toDouble(), img.height.toDouble(), _edit.quarterTurns);
                        _edit.crop = presetCrop(rotW / rotH, ratio);
                      }
                      final c = _edit.crop;
                      _crop = CropGesture(Rect.fromLTWH(c.l, c.t, c.width, c.height));
                    }),
                  ),
                ),
            ]),
          ),
          Text(tr('Pull the corners for any shape. Drag inside to move it, or'
              ' across the photo to draw a new area.'),
              style: TextStyle(fontSize: 11, color: Colors.white54)),
        ];
      case _Tool.filter:
        return [
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final f in photoFilters)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(f.name),
                    selected: _edit.filter == f.id,
                    onSelected: (_) => setState(() {
                      _pushUndo();
                      _edit.filter = f.id;
                    }),
                  ),
                ),
            ]),
          ),
        ];
      case _Tool.adjust:
        return [
          _slider(tr('Brightness'), _edit.brightness, -1, 1,
              (v) => setState(() => _edit.brightness = v)),
          _slider(tr('Contrast'), _edit.contrast, -1, 1,
              (v) => setState(() => _edit.contrast = v)),
          _slider(tr('Saturation'), _edit.saturation, -1, 1,
              (v) => setState(() => _edit.saturation = v)),
          _slider(tr('Warmth'), _edit.warmth, -1, 1,
              (v) => setState(() => _edit.warmth = v)),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() {
                _pushUndo();
                _edit.resetLook();
              }),
              child: Text(tr('Reset')),
            ),
          ),
        ];
      case _Tool.pen:
        return [
          // Shapes first, the way he asked: freehand squiggle, arrow, line,
          // square, circle. Picking one turns the canvas into shape drawing.
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (final (kind, icon, tip) in const [
              (ShapeKind.squiggle, Icons.gesture, 'Squiggle'),
              (ShapeKind.arrow, Icons.arrow_right_alt, 'Arrow'),
              (ShapeKind.line, Icons.horizontal_rule, 'Line'),
              (ShapeKind.square, Icons.crop_square, 'Square'),
              (ShapeKind.circle, Icons.circle_outlined, 'Circle'),
            ])
              IconButton(
                tooltip: tip,
                icon: Icon(icon),
                color: _shape == kind ? _accent : null,
                onPressed: () => setState(() {
                  _shape = _shape == kind ? null : kind;
                  _eraser = false;
                  _selShape = -1;
                }),
              ),
            if (_selShape >= 0) ...[
              IconButton(
                tooltip: tr('Copy this shape'),
                icon: const Icon(Icons.copy_all_outlined),
                onPressed: _duplicateShape,
              ),
              IconButton(
                tooltip: tr('Delete this shape'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _pushUndo();
                  _edit.shapes.removeAt(_selShape);
                  _selShape = -1;
                }),
              ),
            ],
          ]),
          Row(children: [
            Expanded(child: _colors((c) => setState(() => _penColor = c), _penColor)),
            IconButton(
              tooltip: _eraser ? 'Eraser on' : 'Eraser',
              icon: Icon(_eraser ? Icons.auto_fix_normal : Icons.auto_fix_off),
              color: _eraser ? _accent : null,
              onPressed: () => setState(() => _eraser = !_eraser),
            ),
          ]),
          _slider(tr('Thickness'), _penWidth, 0.002, 0.05,
              (v) => setState(() => _penWidth = v)),
          Text(tr('Draw over the photo to point at something.'),
              style: TextStyle(fontSize: 11, color: Colors.white54)),
        ];
      case _Tool.text:
        return [
          Row(children: [
            FilledButton.tonalIcon(
              onPressed: _addText,
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('Add text')),
            ),
            const SizedBox(width: 8),
            if (_selText >= 0)
              IconButton(
                tooltip: tr('Remove'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _pushUndo();
                  _edit.texts.removeAt(_selText);
                  _selText = -1;
                }),
              ),
            const Spacer(),
            if (_selText >= 0) _sizeButton(),
          ]),
          if (_selText >= 0) ...[
            _slider(tr('Size'), _edit.texts[_selText].size, 0.02, 0.4,
                (v) => setState(() => _edit.texts[_selText].size = v)),
            _colors((c) => setState(() => _edit.texts[_selText].color = c),
                _edit.texts[_selText].color),
          ],
        ];
      case _Tool.sticker:
        return [
          SizedBox(
            height: 46,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final s in _stickers)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: InkWell(
                    onTap: () => _addSticker(s),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Text(s, style: const TextStyle(fontSize: 26)),
                    ),
                  ),
                ),
            ]),
          ),
          Row(children: [
            if (_selText >= 0) _sizeButton(),
            const Spacer(),
            if (_selText >= 0)
              IconButton(
                tooltip: tr('Remove'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _pushUndo();
                  _edit.texts.removeAt(_selText);
                  _selText = -1;
                }),
              ),
          ]),
          if (_selText >= 0)
            _slider(tr('Size'), _edit.texts[_selText].size, 0.02, 0.4,
                (v) => setState(() => _edit.texts[_selText].size = v)),
        ];
      case _Tool.blur:
        return [
          Row(children: [
            FilledButton.tonalIcon(
              onPressed: () => setState(() {
                _pushUndo();
                _edit.blurs.add(BlurBox(
                    const Rect.fromLTWH(0.3, 0.3, 0.4, 0.25), 0.02));
                _selBlur = _edit.blurs.length - 1;
              }),
              icon: const Icon(Icons.blur_on, size: 18),
              label: Text(tr('Add blur')),
            ),
            const Spacer(),
            if (_selBlur >= 0)
              IconButton(
                tooltip: tr('Remove'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _pushUndo();
                  _edit.blurs.removeAt(_selBlur);
                  _selBlur = -1;
                }),
              ),
          ]),
          if (_selBlur >= 0)
            _slider(tr('Strength'), _edit.blurs[_selBlur].radius, 0.004, 0.08,
                (v) => setState(() => _edit.blurs[_selBlur].radius = v)),
          Text(tr('Drag the patch over what should be hidden.'),
              style: TextStyle(fontSize: 11, color: Colors.white54)),
        ];
      case _Tool.mosaic:
        return [
          Row(children: [
            FilledButton.tonalIcon(
              onPressed: () => setState(() {
                _pushUndo();
                _edit.mosaics
                    .add(MosaicBox(const Rect.fromLTWH(0.3, 0.3, 0.4, 0.25), 14));
                _selMosaic = _edit.mosaics.length - 1;
              }),
              icon: const Icon(Icons.grid_on, size: 18),
              label: Text(tr('Add mosaic')),
            ),
            const Spacer(),
            if (_selMosaic >= 0)
              IconButton(
                tooltip: tr('Remove'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _pushUndo();
                  _edit.mosaics.removeAt(_selMosaic);
                  _selMosaic = -1;
                }),
              ),
          ]),
          if (_selMosaic >= 0)
            Row(children: [
              SizedBox(
                  width: 74,
                  child: Text(tr('Squares'),
                      style: TextStyle(fontSize: 12, color: Colors.white70))),
              Expanded(
                child: Slider(
                  value: _edit.mosaics[_selMosaic].blocks.toDouble(),
                  min: 3,
                  max: 40,
                  divisions: 37,
                  onChanged: (v) {
                    _pushUndo();
                    setState(() => _edit.mosaics[_selMosaic].blocks = v.round());
                  },
                ),
              ),
            ]),
          Text(tr('Drag the squares over what should be hidden.'),
              style: TextStyle(fontSize: 11, color: Colors.white54)),
        ];
      case _Tool.retouch:
        return [
          Row(children: [
            FilledButton.tonalIcon(
              onPressed: () => setState(() {
                _pushUndo();
                _edit.blurs.add(BlurBox(
                    const Rect.fromLTWH(0.32, 0.3, 0.36, 0.22), 0.012,
                    soft: true));
                _selBlur = _edit.blurs.length - 1;
                _tool = _Tool.retouch;
              }),
              icon: const Icon(Icons.face_retouching_natural, size: 18),
              label: Text(tr('Soften patch')),
            ),
            const Spacer(),
            if (_selBlur >= 0)
              IconButton(
                tooltip: tr('Remove'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _pushUndo();
                  _edit.blurs.removeAt(_selBlur);
                  _selBlur = -1;
                }),
              ),
          ]),
          if (_selBlur >= 0)
            _slider(tr('Strength'), _edit.blurs[_selBlur].radius, 0.004, 0.05,
                (v) => setState(() => _edit.blurs[_selBlur].radius = v)),
          Text(tr('Drag the soft patch over skin or a blemish.'),
              style: TextStyle(fontSize: 11, color: Colors.white54)),
        ];
      case _Tool.frame:
        return [
          _colors((c) => setState(() {
                _pushUndo();
                _edit.frameColor = c;
                if (_edit.frameWidth == 0) _edit.frameWidth = 0.03;
              }), _edit.frameColor),
          Row(children: [
            SizedBox(
                width: 74,
                child: Text(tr('Border'),
                    style: TextStyle(fontSize: 12, color: Colors.white70))),
            Expanded(
              child: Slider(
                value: _edit.frameWidth,
                min: 0,
                max: 0.08,
                onChanged: (v) => setState(() {
                  _pushUndo();
                  _edit.frameWidth = v;
                }),
              ),
            ),
          ]),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() {
                _pushUndo();
                _edit.frameWidth = 0;
              }),
              child: Text(tr('No frame')),
            ),
          ),
        ];
    }
  }

  Widget _sizeButton() => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: () => setState(() =>
              _edit.texts[_selText].size = math.max(0.02, _edit.texts[_selText].size - 0.02)),
        ),
        IconButton(
          icon: const Icon(Icons.add_circle_outline),
          onPressed: () => setState(() =>
              _edit.texts[_selText].size = math.min(0.4, _edit.texts[_selText].size + 0.02)),
        ),
      ]);

  Widget _slider(String label, double value, double lo, double hi, ValueChanged<double> onChanged) {
    return Row(children: [
      SizedBox(width: 74, child: Text(tr(label), style: const TextStyle(fontSize: 12, color: Colors.white70))),
      Expanded(
        child: Slider(
          value: value.clamp(lo, hi),
          min: lo,
          max: hi,
          onChanged: (v) {
            _pushUndo();
            onChanged(v);
          },
        ),
      ),
    ]);
  }

  Widget _colors(ValueChanged<Color> pick, Color current) {
    return SizedBox(
      height: 36,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (final c in _palette)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: InkWell(
              onTap: () => pick(c),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: c == current ? _accent : Colors.white24,
                      width: c == current ? 3 : 1),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Future<void> _addText() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Add text')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          decoration: InputDecoration(hintText: tr('Type something')),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: Text(tr('Add'))),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    setState(() {
      _pushUndo();
      _edit.texts.add(TextItem(text.trim(), const Offset(0.5, 0.5), 0.08, Colors.white));
      _selText = _edit.texts.length - 1;
      _tool = _Tool.text;
    });
  }

  void _addSticker(String emoji) {
    setState(() {
      _pushUndo();
      _edit.texts.add(TextItem(emoji, const Offset(0.5, 0.5), 0.16, Colors.white));
      _selText = _edit.texts.length - 1;
      _tool = _Tool.sticker;
    });
  }

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () async {
              if (await _confirmLeave() && mounted) Navigator.pop(context);
            },
          ),
          title: Text(tr('Edit photo'), style: TextStyle(fontSize: 16)),
          actions: [
const ReportAction(),
            IconButton(
              tooltip: tr('Undo'),
              icon: const Icon(Icons.undo),
              onPressed: _undo.isEmpty ? null : _undoStep,
            ),
            IconButton(
              tooltip: tr('Redo'),
              icon: const Icon(Icons.redo),
              onPressed: _redo.isEmpty ? null : _redoStep,
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8, left: 4),
              child: FilledButton(
                onPressed: _image == null || _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(tr('Save')),
              ),
            ),
          ],
        ),
        body: Column(children: [
          Expanded(child: Padding(padding: const EdgeInsets.all(8), child: _preview())),
          _panel(),
        ]),
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  final ui.Image image;
  final PhotoEdit edit;
  final Rect area;
  final int selectedShape;
  _PreviewPainter(this.image, this.edit, this.area, {this.selectedShape = -1});

  @override
  void paint(Canvas canvas, Size size) {
    paintEdited(canvas, image, edit, area: area, clip: area);
    if (selectedShape < 0 || selectedShape >= edit.shapes.length) return;
    // The selected shape's box and its four corner handles, so he can see what
    // he has hold of and where to grab it.
    final shape = edit.shapes[selectedShape];
    final b = shape.bounds;
    final box = Rect.fromLTRB(
      area.left + b.left * area.width,
      area.top + b.top * area.height,
      area.left + b.right * area.width,
      area.top + b.bottom * area.height,
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0xCCFFFFFF);
    canvas.drawRect(box, line);
    final handle = Paint()..color = const Color(0xFFFFFFFF);
    for (final c in [box.topLeft, box.topRight, box.bottomLeft, box.bottomRight]) {
      canvas.drawCircle(c, 7, handle);
      canvas.drawCircle(
          c,
          7,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0x99000000));
    }
  }

  @override
  bool shouldRepaint(_PreviewPainter old) => true;
}
