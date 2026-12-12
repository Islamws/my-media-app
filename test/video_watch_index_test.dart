import 'dart:convert';

import '../lib/video_watch_index.dart';

void check(bool condition, String name) {
  if (!condition) throw StateError(name);
}

VideoVersion v(String path, int modified, [int size = 100]) =>
    (path: path, modified: modified, size: size);

void main() {
  final index = VideoWatchIndex();
  final old = v('/folder/old.mp4', 1);
  final first = v('/folder/first.mp4', 2);
  final second = v('/folder/second.mp4', 3);
  final elsewhere = v('/other/other.mp4', 4);
  index.discover([old], full: true);
  check(!index.isNew(old), 'files present at first scan are not new');
  check(index.watchedPercent(old) == null, 'no false watched state');
  check(index.discover([first, second, elsewhere]), 'discover downloads');
  check(index.isNew(first) && index.isNew(second), 'both downloads have flags');
  check(!index.discover([first]), 'duplicate MediaStore discovery is a no-op');
  index.played(first);
  check(
    !index.isNew(first) && index.watchedPercent(first) == 0,
    'opening clears NEW and marks watched',
  );
  index.played(first, percent: 26);
  check(index.watchedPercent(first) == 26, 'progress persists as percent');
  index.clearNew([first, second]);
  check(
    index.watchedPercent(first) == 26 && index.watchedPercent(second) == null,
    'folder clear neither changes nor invents playback',
  );
  check(
    !index.isNew(second) && index.isNew(elsewhere),
    'folder clear is scoped',
  );
  final renamed = v('/folder/renamed.mp4', 2);
  index.relocate(first, renamed);
  check(
    index.watchedPercent(renamed) == 26 && !index.isNew(renamed),
    'in-app rename keeps progress',
  );
  final external = v('/folder/external.mp4', 2);
  index.discover([external]);
  check(index.isNew(external), 'incremental discovery does not guess a rename');
  index.discover([old, second, elsewhere, external], full: true);
  check(
    index.watchedPercent(external) == 26,
    'unique external rename found on rescan',
  );
  final next = VideoWatchIndex()..read(jsonDecode(jsonEncode(index.toJson())));
  check(
    next.watchedPercent(external) == 26 && next.isNew(elsewhere),
    'survives app restart',
  );
  final replacement = v(external.path, 7);
  next.discover([replacement]);
  check(
    next.isNew(replacement) && next.watchedPercent(replacement) == null,
    'replacement is new',
  );
  final copy = v('/copy.mp4', 7);
  next.discover([copy]);
  check(next.isNew(copy), 'a copy is independent while the original exists');
  next.played(replacement, percent: 100);
  next.played(replacement);
  check(
    next.watchedPercent(replacement) == 100,
    'opening does not erase completion',
  );
  final short = v('/short.mp4', 21);
  final last = VideoWatchIndex()..discover([short], full: true);
  check(last.lastPath == null, 'no resume before playback');
  last.played(short, percent: 11);
  last.remember(short, 371);
  check(last.resumePosition(short) == 371,
      'short playback resumes at exact milliseconds');
  final renamedShort = v('/short-rename.mp4', 21);
  last.relocate(short, renamedShort);
  check(last.resumePosition(renamedShort) == 371,
      'rename carries the resume point');
  final persisted = VideoWatchIndex()
    ..read(jsonDecode(jsonEncode(last.toJson())));
  check(
      persisted.resumePosition(renamedShort) == 371, 'resume survives restart');
  persisted.remember(renamedShort, 999, completed: true);
  check(persisted.resumePosition(renamedShort) == null,
      'finished video hides the button');
  last.discover([v(renamedShort.path, 25)]);
  check(last.lastPath == null, 'replacement does not inherit resume');
  last.played(short);
  last.remember(short, 100);
  last.forget([short.path]);
  check(last.lastPath == null, 'deleting the last video clears the button');
  print('23 video-watch cases passed');
}
