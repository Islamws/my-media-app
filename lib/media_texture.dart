import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'resume_store.dart' show DebugLog;

/// A player's picture, drawn directly, with nothing between it and the screen. media_kit's Video widget decides for itself when
/// to show the texture (it hides it until the player reports a width and a
/// height), and when that decision goes wrong the card is simply black with no
/// way to tell why. Here the id and the rect are read from the controller on
/// every change, and what was used is written to the report.
class MediaTexture extends StatefulWidget {
  final VideoController controller;

  /// Prefix for the log line, so a report says which screen the texture was on.
  final String tag;
  const MediaTexture({super.key, required this.controller, this.tag = 'video'});

  @override
  State<MediaTexture> createState() => _MediaTextureState();
}

class _MediaTextureState extends State<MediaTexture> {
  int? _lastId;
  Rect? _lastRect;

  void _note(int? id, Rect? rect) {
    if (id == _lastId && rect == _lastRect) return;
    _lastId = id;
    _lastRect = rect;
    DebugLog.add('${widget.tag}: texture id=$id rect=$rect');
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int?>(
      valueListenable: widget.controller.id,
      builder: (context, id, _) => ValueListenableBuilder<Rect?>(
        valueListenable: widget.controller.rect,
        builder: (context, rect, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _note(id, rect);
          });
          if (id == null || rect == null || rect.width < 1 || rect.height < 1) {
            return const SizedBox.expand();
          }
          return FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: rect.width,
              height: rect.height,
              child: Texture(
                textureId: id,
                filterQuality: FilterQuality.medium,
              ),
            ),
          );
        },
      ),
    );
  }
}
