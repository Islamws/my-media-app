/// Prepare the source and submit a seek before playback. A paused video
/// surface may not present a new frame until playback runs; its seek/frame
/// acknowledgement must never be a prerequisite to pressing Play.
Future<void> startEditedPreview({
  required bool Function() current,
  required Future<void> Function() prepare,
  required bool playing,
  required Future<void> Function({required bool awaitFrame}) seek,
  required Future<void> Function() play,
}) async {
  await prepare();
  if (!current()) return;
  await seek(awaitFrame: !playing);
  if (!current()) return;
  await play();
}
