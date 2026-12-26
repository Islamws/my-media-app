import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'library.dart';
import 'app_language.dart' show tr;

/// The big picture in Now playing: the song's cover, a station's logo, or a
/// clean panel that says what is playing. A stream's artwork is a web address,
/// so it is shown as one instead of being mistaken for a file.
class ArtworkPanel extends StatelessWidget {
  final MediaItem? media;
  final Track? track;
  final VoidCallback? onTapCover;

  /// How round the corners are; [circle] makes it a disc instead.
  final double radius;
  final bool circle;
  final double elevation;
  final int flex;

  /// Black and white, for the calm looks.
  final bool grey;

  const ArtworkPanel({
    super.key,
    this.media,
    this.track,
    this.onTapCover,
    this.radius = 24,
    this.circle = false,
    this.elevation = 6,
    this.flex = 6,
    this.grey = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final live = isLiveItem(media);
    final stream = isStreamItem(media);
    final file = track?.cover ?? artworkFileOf(media);
    final web = artworkUrlOf(media);

    final placeholder = Container(
      color: scheme.surfaceContainerHigh,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      // A small disc in the calm looks shrinks the note instead of cutting it.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(live
              ? Icons.radio
              : stream
                  ? Icons.podcasts
                  : Icons.music_note,
              size: 110,
              color: scheme.primary),
          if (live) ...[
            const SizedBox(height: 10),
            Text(tr('Live radio'),
                style: TextStyle(color: scheme.onSurfaceVariant)),
          ] else if (stream) ...[
            const SizedBox(height: 10),
            Text(tr('Podcast episode'),
                style: TextStyle(color: scheme.onSurfaceVariant)),
          ] else if (track != null) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_photo_alternate_outlined,
                    size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(tr('Tap to add a cover'),
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ],
            ),
          ],
        ],
      ),
    ),
    );

    Widget picture;
    if (file != null) {
      picture = Image.file(
        File(file),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => placeholder,
      );
    } else if (web != null) {
      picture = Image.network(
        web,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => placeholder,
      );
    } else {
      picture = placeholder;
    }

    if (grey) {
      picture = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: picture,
      );
    }

    return Flexible(
      flex: flex,
      child: AspectRatio(
        aspectRatio: 1,
        child: Material(
          shape: circle
              ? const CircleBorder()
              : RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
          clipBehavior: Clip.antiAlias,
          elevation: elevation,
          child: InkWell(
            // Only a song on the phone can take a new cover.
            onTap: stream ? null : onTapCover,
            child: picture,
          ),
        ),
      ),
    );
  }
}
