/// Finding files that are probably copies of each other.
///
/// This is the pure core only: it groups what it is given and says how much
/// space the extra copies take. It never touches the disk and never deletes
/// anything — showing the groups and asking the user is the screen's job,
/// and a caller that wants certainty hashes the candidates first (see
/// [DuplicateCandidate.hash]).
///
/// Grouping, in order of confidence:
///  * candidates with a [DuplicateCandidate.hash] group by size + hash and
///    are [DuplicateGroup.confirmed];
///  * without a hash, candidates group by size alone (and by file name too
///    when `matchByName` is set) and are only *possible* duplicates: two
///    different photos can weigh exactly the same.
class DuplicateCandidate {
  final String path;
  final int bytes;

  /// A content hash the caller computed, or null/empty if it did not.
  final String? hash;

  const DuplicateCandidate(this.path, this.bytes, {this.hash});
}

class DuplicateGroup {
  /// Size of each copy in the group.
  final int bytesEach;

  /// The copies, sorted by path so the same scan always reads the same.
  final List<String> paths;

  /// True when the copies matched by content hash, false when they only
  /// matched by size (and maybe name) and still need a look.
  final bool confirmed;

  const DuplicateGroup({
    required this.bytesEach,
    required this.paths,
    required this.confirmed,
  });

  int get copies => paths.length;

  /// What keeping one copy and removing the rest would give back.
  int get reclaimableBytes => bytesEach * (copies - 1);
}

/// Groups [candidates] into duplicates, biggest saving first.
///
/// Ignored: empty paths, files smaller than [minBytes] (zero-byte files by
/// default — a thousand of them are not a storage problem), the same path
/// listed twice, and, unless [includeHidden] is set, hidden files and
/// anything inside a trash folder: those are already on their way out and
/// must not be offered as "duplicates" of the real file.
///
/// Ordering is deterministic: reclaimable space descending, then copy size
/// descending, then first path ascending.
List<DuplicateGroup> findDuplicates(
  Iterable<DuplicateCandidate> candidates, {
  int minBytes = 1,
  bool matchByName = false,
  bool includeHidden = false,
}) {
  final seenPaths = <String>{};
  final buckets = <String, List<DuplicateCandidate>>{};
  final confirmedBucket = <String, bool>{};

  for (final candidate in candidates) {
    final path = candidate.path.trim();
    if (path.isEmpty || candidate.bytes < minBytes) continue;
    if (!seenPaths.add(path)) continue;
    if (!includeHidden && _isHiddenOrTrash(path)) continue;

    final hash = candidate.hash?.trim() ?? '';
    final String key;
    final bool confirmed;
    if (hash.isNotEmpty) {
      key = 'hash:${candidate.bytes}:$hash';
      confirmed = true;
    } else if (matchByName) {
      key = 'name:${candidate.bytes}:${_baseName(path).toLowerCase()}';
      confirmed = false;
    } else {
      key = 'size:${candidate.bytes}';
      confirmed = false;
    }
    buckets.putIfAbsent(key, () => []).add(candidate);
    confirmedBucket[key] = confirmed;
  }

  final groups = <DuplicateGroup>[
    for (final entry in buckets.entries)
      if (entry.value.length > 1)
        DuplicateGroup(
          bytesEach: entry.value.first.bytes,
          paths: [for (final c in entry.value) c.path.trim()]..sort(),
          confirmed: confirmedBucket[entry.key] ?? false,
        ),
  ];
  groups.sort((a, b) {
    final bySaving = b.reclaimableBytes.compareTo(a.reclaimableBytes);
    if (bySaving != 0) return bySaving;
    final bySize = b.bytesEach.compareTo(a.bytesEach);
    if (bySize != 0) return bySize;
    return a.paths.first.compareTo(b.paths.first);
  });
  return groups;
}

/// Total space [groups] would give back if one copy of each were kept.
int totalReclaimableBytes(Iterable<DuplicateGroup> groups) =>
    groups.fold(0, (sum, group) => sum + group.reclaimableBytes);

String _baseName(String path) {
  final slash = path.lastIndexOf('/');
  return slash < 0 ? path : path.substring(slash + 1);
}

bool _isHiddenOrTrash(String path) {
  if (_baseName(path).startsWith('.')) return true;
  for (final segment in path.split('/')) {
    if (segment == '.AllInOneTrash' ||
        segment == '.Trash' ||
        segment == '.trash') {
      return true;
    }
  }
  return false;
}
