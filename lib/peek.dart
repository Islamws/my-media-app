import 'package:flutter/material.dart';

import 'editor/editor_native.dart' show videoPoster;
import 'photo_display.dart';

/// One row in the peek's action menu.
class PeekAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  const PeekAction(this.icon, this.label, this.onTap, {this.danger = false});
}

/// A quick look at a photo or video: the picture large, the actions under it,
/// without opening the viewer. Tapping outside or pressing back closes it.
///
/// The picture comes from the same small copy the grid already made, so the
/// peek is instant instead of decoding the full photo again.
Future<void> showMediaPeek(
  BuildContext context, {
  required String path,
  required String title,
  String? subtitle,
  bool video = false,
  required List<PeekAction> actions,
}) {
  final size = MediaQuery.sizeOf(context);
  final dpr = MediaQuery.devicePixelRatioOf(context);
  final peekWidth = size.width - 48;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (sheetContext) {
      final scheme = Theme.of(sheetContext).colorScheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Container(
                  constraints: BoxConstraints(
                    maxHeight: size.height * 0.55,
                    minHeight: 120,
                  ),
                  color: scheme.surfaceContainerHighest,
                  child: video
                      ? _VideoPeek(path: path, width: peekWidth)
                      : SmartPhoto(
                          path,
                          fit: BoxFit.cover,
                          cacheWidth: (peekWidth * dpr).round(),
                          onError: _PeekBroken(
                              title: title, subtitle: subtitle, scheme: scheme),
                        ),
                ),
              ),
            ),
            if (video || true)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.95),
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 12)),
                      ),
                  ],
                ),
              ),
            Material(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0)
                      Divider(
                          height: 0.5,
                          thickness: 0.5,
                          color: scheme.outlineVariant.withValues(alpha: 0.6)),
                    InkWell(
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        actions[i].onTap();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 15),
                        child: Row(
                          children: [
                            Icon(actions[i].icon,
                                size: 22,
                                color: actions[i].danger
                                    ? scheme.error
                                    : scheme.onSurfaceVariant),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(actions[i].label,
                                  style: TextStyle(
                                      fontSize: 15,
                                      color: actions[i].danger
                                          ? scheme.error
                                          : scheme.onSurface)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// A video's own frame as the peek picture.
class _VideoPeek extends StatelessWidget {
  final String path;
  final double width;
  const _VideoPeek({required this.path, required this.width});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder(
      future: videoPoster(path),
      builder: (context, snap) {
        final frame = snap.data?.image ?? '';
        if (frame.isEmpty) {
          return Center(
            child: Icon(Icons.movie_outlined,
                size: 48, color: scheme.onSurfaceVariant),
          );
        }
        return SmartPhoto(frame, fit: BoxFit.cover);
      },
    );
  }
}

class _PeekBroken extends StatelessWidget {
  final String title;
  final String? subtitle;
  final ColorScheme scheme;
  const _PeekBroken(
      {required this.title, this.subtitle, required this.scheme});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.image_outlined, size: 40, color: scheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
