import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'library.dart';
import 'net_json.dart';

/// Plays something that is not a file on the phone: a radio stream or a
/// podcast episode. [title] and [subtitle] go to the notification.
Future<void> playStream(
  String url, {
  required String title,
  String? subtitle,
  String? artUrl,
  bool allowHttp = false,
  bool live = false,
}) async {
  final scheme = Uri.tryParse(url)?.scheme.toLowerCase() ?? '';
  if (scheme != 'https' && !(allowHttp && scheme == 'http')) {
    throw const NetError('This address is not secure, so it was not opened');
  }
  miniPlayerClosed.value = false;
  Uri? art;
  if (artUrl != null && artUrl.toLowerCase().startsWith('http')) {
    art = Uri.tryParse(artUrl);
  }
  // A plain http address is followed to its final one first: the player
  // refuses a redirect that changes http to https, and some stations issue a
  // fresh token on the way.
  var target = url;
  if (scheme == 'http') {
    target = await resolveStreamUrl(url);
  }
  try {
    await player.setAudioSource(AudioSource.uri(
      Uri.parse(target),
      headers: const {'User-Agent': 'All-in-One/1.0 (Android)'},
      tag: MediaItem(
        id: url,
        title: title,
        artist: (subtitle == null || subtitle.isEmpty) ? null : subtitle,
        artUri: art,
        // Live radio has no length; a podcast episode does.
        extras: live ? const {'live': true} : null,
      ),
    ));
  } on PlayerException catch (e) {
    throw NetError('The stream did not open (${e.message ?? 'unknown reason'})');
  } on PlayerInterruptedException {
    throw const NetError('The stream was stopped before it started');
  } catch (e) {
    throw NetError('The stream did not open ($e)');
  }
  unawaited(player.play());
}

/// The songs queued after the one playing, from the player's own list.
List<({int index, String title, String subtitle, bool current})> currentQueue() {
  final state = player.sequenceState;
  if (state == null) return const [];
  final out = <({int index, String title, String subtitle, bool current})>[];
  for (var i = 0; i < state.sequence.length; i++) {
    final tag = state.sequence[i].tag;
    if (tag is! MediaItem) continue;
    out.add((
      index: i,
      title: tag.title,
      subtitle: tag.artist ?? '',
      current: i == state.currentIndex,
    ));
  }
  return out;
}

/// Jumps to another song in the queue.
Future<void> playQueueIndex(int index) async {
  await player.seek(Duration.zero, index: index);
  if (!player.playing) unawaited(player.play());
}

/// Takes one song out of the queue. The song playing right now is skipped.
Future<bool> removeFromQueue(int index) async {
  final source = player.audioSource;
  if (source is! ConcatenatingAudioSource) return false;
  final current = player.currentIndex;
  if (current != null && index <= current) return false;
  try {
    await source.removeAt(index);
    return true;
  } catch (_) {
    return false;
  }
}

/// Puts a song at the end of what is playing. False when nothing is queued to
/// add to (a radio stream, or nothing playing yet).
Future<bool> addToQueue(Track t) async {
  final source = player.audioSource;
  if (source is! ConcatenatingAudioSource) return false;
  try {
    await source.add(AudioSource.file(t.path, tag: t.toMediaItem()));
    return true;
  } catch (_) {
    return false;
  }
}

/// Plays a song right after the current one.
Future<bool> playNext(Track t) async {
  final source = player.audioSource;
  final current = player.currentIndex;
  if (source is! ConcatenatingAudioSource || current == null) return false;
  try {
    await source.insert(current + 1, AudioSource.file(t.path, tag: t.toMediaItem()));
    return true;
  } catch (_) {
    return false;
  }
}

/// True when what is playing came from a file on the phone.
bool get playingLocalFile {
  final tag = player.sequenceState?.currentSource?.tag;
  return tag is MediaItem && tag.id.startsWith('/');
}

/// The song behind what is playing, when it is one of the phone's files.
Track? get playingTrack {
  final tag = player.sequenceState?.currentSource?.tag;
  if (tag is! MediaItem) return null;
  if (!tag.id.startsWith('/')) return null;
  return musicLibrary.trackFor(tag.id);
}
