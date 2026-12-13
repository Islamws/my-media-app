import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'library.dart';

/// The big picture in Now playing: the song's cover, a station's logo, or a
/// clean panel that says what is playing. A stream's artwork is a web address,
/// so it is shown as one instead of being mistaken for a file.
class ArtworkPanel extends StatelessWidget {
  final MediaItem? media;
  final Track? track;
  final VoidCallback? onTapCover;

  const ArtworkPanel({
    super.key,
    this.media,
    this.track,
    this.onTapCover,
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
      child: Column(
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
            Text('Live radio',
                style: TextStyle(color: scheme.onSurfaceVariant)),
          ] else if (stream) ...[
            const SizedBox(height: 10),
            Text('Podcast episode',
                style: TextStyle(color: scheme.onSurfaceVariant)),
          ] else if (track != null) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_photo_alternate_outlined,
                    size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Text('Tap to add a cover',
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ],
            ),
          ],
        ],
      ),
    );

    final Widget picture;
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

    return Flexible(
      flex: 6,
      child: AspectRatio(
        aspectRatio: 1,
        child: Material(
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          elevation: 6,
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
