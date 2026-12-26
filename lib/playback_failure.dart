import 'package:flutter/material.dart';
import 'app_language.dart' show tr;

/// What he sees when a video will not play here.
///
/// No platform text, no dead end: what happened in ordinary words, the name of
/// the file, and the three things he can do about it.
class PlaybackFailure extends StatelessWidget {
  final String title;
  final bool canRetry;
  final bool canNext;
  final VoidCallback? onRetry;
  final VoidCallback? onNext;
  final VoidCallback? onClose;

  const PlaybackFailure({
    super.key,
    required this.title,
    this.canRetry = true,
    this.canNext = false,
    this.onRetry,
    this.onNext,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.82),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.videocam_off_outlined,
                    size: 44, color: Colors.white70),
                const SizedBox(height: 12),
                Text(tr("This video won't play"),
                  textAlign: TextAlign.center,
                  style: t.titleMedium?.copyWith(
                      color: Colors.white, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyMedium?.copyWith(color: Colors.white70),
                ),
                const SizedBox(height: 10),
                Text(tr('The file may be damaged, or this phone may not have what it needs to play it.'),
                  textAlign: TextAlign.center,
                  style: t.bodySmall?.copyWith(color: Colors.white54),
                ),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (canRetry)
                      OutlinedButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(tr('Try again')),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white),
                      ),
                    if (canNext)
                      FilledButton.icon(
                        onPressed: onNext,
                        icon: const Icon(Icons.skip_next, size: 18),
                        label: Text(tr('Next video')),
                        // Dark ink on the light fill: readable on the panel.
                        style: FilledButton.styleFrom(
                            foregroundColor: Colors.black87),
                      ),
                    TextButton(
                      onPressed: onClose,
                      style:
                          TextButton.styleFrom(foregroundColor: Colors.white70),
                      child: Text(tr('Close')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The short line the feed shows on a page that would not open, so a swipe he
/// is in the middle of is never turned into another screen.
class FeedPlaybackFailure extends StatelessWidget {
  final String title;
  final VoidCallback? onSkip;
  const FeedPlaybackFailure({super.key, required this.title, this.onSkip});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.72),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_outlined,
                  size: 40, color: Colors.white70),
              const SizedBox(height: 10),
              Text(tr("This video won't play"),
                  textAlign: TextAlign.center,
                  style: t.titleSmall?.copyWith(color: Colors.white)),
              const SizedBox(height: 4),
              Text(tr(title),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall?.copyWith(color: Colors.white70)),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: onSkip,
                icon: const Icon(Icons.skip_next, size: 18),
                label: Text(tr('Next video')),
                style:
                    FilledButton.styleFrom(foregroundColor: Colors.black87),
              ),
              const SizedBox(height: 4),
              Text(tr('Swipe up for the next one.'),
                  style: t.bodySmall?.copyWith(color: Colors.white54)),
            ],
          ),
        ),
      ),
    );
  }
}
