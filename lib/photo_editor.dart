import 'dart:io';
import 'photo_display.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'crop_box.dart';
import 'photo_filters.dart';

const _photo = MethodChannel('allinone/photo');
const _convert = MethodChannel('allinone/convert');

/// One freehand line, points 0..1 of the picture.
class Stroke {
  final List<Offset> points;
  final Color color;
  final double width; // 0..1 of the picture height

  Stroke(this.points, this.color, this.width);

  Stroke copy() => Stroke(List<Offset>.from(points), color, width);
}

/// Text or a sticker (an emoji), placed 0..1 of the picture.
class TextItem {
  String text;
  Offset at;
  double size; // 0..1 of the picture height
  Color color;

  TextItem(this.text, this.at, this.size, this.color);

  TextItem copy() => TextItem(text, at, size, color);
}

/// A soft patch, rect 0..1 of the picture.
class BlurBox {
  Rect rect;
  double radius; // 0..1 of the picture height
  bool soft; // feathered edges, for retouching skin

  BlurBox(this.rect, this.radius, {this.soft = false});

  BlurBox copy() => BlurBox(rect, radius, soft: soft);
}

/// A pixelated patch, rect 0..1 of the picture, [blocks] squares across it.
class MosaicBox {
  Rect rect;
  int blocks;

  MosaicBox(this.rect, this.blocks);

  MosaicBox copy() => MosaicBox(rect, blocks);
}

/// Everything the editor has done to a photo.
class PhotoEdit {
  int quarterTurns = 0;
  bool flipH = false;
  bool flipV = false;
  CropBox crop = CropBox.full;
  String filter = 'none';
  double brightness = 0;
  double contrast = 0;
  double saturation = 0;
  double warmth = 0;
  final List<Stroke> strokes = [];
  final List<TextItem> texts = [];
  final List<BlurBox> blurs = [];
  final List<MosaicBox> mosaics = [];
  Color frameColor = Colors.white;
  double frameWidth = 0; // 0..0.08 of the picture's short side

  bool get hasLook =>
      filter != 'none' || brightness != 0 || contrast != 0 || saturation != 0 || warmth != 0;

  bool get hasMarks =>
      strokes.isNotEmpty || texts.isNotEmpty || blurs.isNotEmpty || mosaics.isNotEmpty;

  bool get isEdited =>
      quarterTurns != 0 ||
      flipH ||
      flipV ||
      crop != CropBox.full ||
      hasLook ||
      hasMarks ||
      frameWidth > 0;

  PhotoEdit copy() => PhotoEdit()
    ..quarterTurns = quarterTurns
    ..flipH = flipH
    ..flipV = flipV
    ..crop = crop
    ..filter = filter
    ..brightness = brightness
    ..contrast = contrast
    ..saturation = saturation
    ..warmth = warmth
    ..strokes.addAll(strokes.map((s) => s.copy()))
    ..texts.addAll(texts.map((t) => t.copy()))
    ..blurs.addAll(blurs.map((b) => b.copy()))
    ..mosaics.addAll(mosaics.map((m) => m.copy()))
    ..frameColor = frameColor
    ..frameWidth = frameWidth;

  void resetLook() {
    filter = 'none';
    brightness = 0;
    contrast = 0;
    saturation = 0;
    warmth = 0;
  }
}

/// Reads a photo for editing, capped so a huge picture cannot exhaust memory.
Future<ui.Image> loadPhotoForEdit(String path, {int maxSide = 3200}) async {
  // Flutter cannot read HEIC itself: the phone's own decoder makes a JPEG first.
  final source = await displayCopyOf(path) ?? path;
  final bytes = await File(source).readAsBytes();
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final longest = math.max(descriptor.width, descriptor.height);
  final scale = longest > maxSide ? maxSide / longest : 1.0;
  final codec = await descriptor.instantiateCodec(
    targetWidth: math.max(1, (descriptor.width * scale).round()),
    targetHeight: math.max(1, (descriptor.height * scale).round()),
  );
  final frame = await codec.getNextFrame();
  return frame.image;
}

/// Draws the edited photo into [area] (where the turned picture belongs).
/// [clip] keeps the preview tidy; the saved picture clips to its own bounds.
void paintEdited(
  Canvas canvas,
  ui.Image image,
  PhotoEdit edit, {
  required Rect area,
  Rect? clip,
  Rect? frame,
  bool marks = true,
}) {
  final (rotW, rotH) =
      rotatedSize(image.width.toDouble(), image.height.toDouble(), edit.quarterTurns);
  final matrix = photoMatrix(
    filter: edit.filter,
    brightness: edit.brightness,
    contrast: edit.contrast,
    saturation: edit.saturation,
    warmth: edit.warmth,
  );

  canvas.save();
  if (clip != null) canvas.clipRect(clip);

  void picture(Rect dst, {ui.ImageFilter? blur, FilterQuality quality = FilterQuality.medium}) {
    canvas.save();
    canvas.translate(dst.center.dx, dst.center.dy);
    canvas.rotate(edit.quarterTurns * math.pi / 2);
    canvas.scale(
      (edit.flipH ? -1 : 1) * dst.width / rotW,
      (edit.flipV ? -1 : 1) * dst.height / rotH,
    );
    final paint = Paint()
      ..filterQuality = quality
      ..colorFilter = ColorFilter.matrix(matrix);
    if (blur != null) paint.imageFilter = blur;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(
          center: Offset.zero,
          width: image.width.toDouble(),
          height: image.height.toDouble()),
      paint,
    );
    canvas.restore();
  }

  picture(area);

  for (final box in edit.blurs) {
    final r = Rect.fromLTWH(
      area.left + box.rect.left * area.width,
      area.top + box.rect.top * area.height,
      box.rect.width * area.width,
      box.rect.height * area.height,
    );
    if (r.width < 2 || r.height < 2) continue;
    final sigma = (box.radius * area.height).clamp(1.0, 120.0);
    if (box.soft) {
      // Feather the edges so a retouch patch blends into the skin.
      canvas.saveLayer(r.inflate(2), Paint());
      picture(area, blur: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
      canvas.drawRect(
        r,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.radial(
            r.center,
            math.max(r.width, r.height) / 2,
            const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
            const [0.0, 0.55, 1.0],
          ),
      );
      canvas.restore();
    } else {
      canvas.save();
      canvas.clipRect(r);
      picture(area, blur: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
      canvas.restore();
    }
  }

  // Mosaic: draw the patch tiny and stretch it without smoothing.
  for (final box in edit.mosaics) {
    final r = Rect.fromLTWH(
      area.left + box.rect.left * area.width,
      area.top + box.rect.top * area.height,
      box.rect.width * area.width,
      box.rect.height * area.height,
    );
    if (r.width < 2 || r.height < 2) continue;
    final blocks = box.blocks.clamp(3, 80);
    final tw = blocks.toDouble();
    final th = math.max(2.0, (blocks * r.height / r.width).roundToDouble());
    canvas.save();
    canvas.clipRect(r);
    canvas.translate(r.left, r.top);
    canvas.scale(r.width / tw, r.height / th);
    picture(Rect.fromLTWH(0, 0, tw, th), quality: FilterQuality.none);
    canvas.restore();
  }

  if (!marks) {
    canvas.restore();
    return;
  }

  for (final stroke in edit.strokes) {
    if (stroke.points.length < 2) continue;
    final path = Path()
      ..moveTo(
        area.left + stroke.points.first.dx * area.width,
        area.top + stroke.points.first.dy * area.height,
      );
    for (final p in stroke.points.skip(1)) {
      path.lineTo(area.left + p.dx * area.width, area.top + p.dy * area.height);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = math.max(1, stroke.width * area.height)
        ..color = stroke.color,
    );
  }

  for (final item in edit.texts) {
    final painter = TextPainter(
      text: TextSpan(
        text: item.text,
        style: TextStyle(
          color: item.color,
          fontFamily: 'Roboto',
          fontSize: math.max(8, item.size * area.height),
          fontWeight: FontWeight.w600,
          shadows: const [Shadow(blurRadius: 6, color: Color(0x66000000))],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(
        area.left + item.at.dx * area.width - painter.width / 2,
        area.top + item.at.dy * area.height - painter.height / 2,
      ),
    );
  }

  final frameRect = frame ?? area;
  final border = edit.frameWidth * math.min(frameRect.width, frameRect.height);
  if (border > 0.5) {
    canvas.drawRect(
      frameRect.deflate(border / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = border
        ..color = edit.frameColor,
    );
  }

  canvas.restore();
}

/// Saves the edit as a new JPEG next to the original and returns its path.
/// The original file is never touched.
Future<String> savePhotoEdit({
  required ui.Image image,
  required PhotoEdit edit,
  required String sourcePath,
  required String destPath,
}) async {
  final (outW, outH) = outputSize(
    image.width.toDouble(),
    image.height.toDouble(),
    edit.quarterTurns,
    edit.crop.l,
    edit.crop.t,
    edit.crop.r,
    edit.crop.b,
  );
  final (rotW, rotH) =
      rotatedSize(image.width.toDouble(), image.height.toDouble(), edit.quarterTurns);
  final scale = outW / (rotW * edit.crop.width);
  final area = Rect.fromLTWH(
    -edit.crop.l * rotW * scale,
    -edit.crop.t * rotH * scale,
    rotW * scale,
    rotH * scale,
  );

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  paintEdited(
    canvas,
    image,
    edit,
    area: area,
    clip: Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
    frame: Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
  );
  final picture = recorder.endRecording();
  final rendered = await picture.toImage(outW, outH);
  final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
  rendered.dispose();
  picture.dispose();
  if (data == null) throw StateError('The edited picture could not be written');

  final temp = File('$destPath.png');
  await temp.writeAsBytes(data.buffer.asUint8List(), flush: true);
  final result = await _photo.invokeMethod<String>(
    'jpeg',
    {'in': temp.path, 'out': destPath, 'quality': 92},
  );
  if (result != 'ok') {
    try {
      await temp.delete();
    } catch (_) {}
    throw StateError(result ?? 'The edited picture could not be saved');
  }
  try {
    await _convert.invokeMethod('mediaScan', {
      'paths': [destPath]
    });
  } catch (_) {}
  return destPath;
}
