/// Only match explicit app labels, package-owned paths, and known media names.
/// A custom folder nested in Downloads or Movies is not itself a Downloads/Movies tile.
String? videoFolderIconRole(String path) {
  final parts =
      path.toLowerCase().split('/').where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return null;
  final name = parts.last;
  if (name == 'camera' || name == 'dcim') return 'camera';
  if (name == 'download' || name == 'downloads') return 'downloads';
  if (name == 'movies' || name == 'movie') return 'movies';
  if (name == 'video' || name == 'videos' || name == 'videoeditor')
    return 'video';
  if (name == 'music' || name == 'audio') return 'music';
  if (name == 'pictures' || name == 'photos' || name == 'screenshots')
    return 'photos';
  if (name == 'whatsapp business' || parts.contains('com.whatsapp.w4b'))
    return 'whatsapp-business';
  if (name == 'whatsapp' ||
      name == 'whatsapp video' ||
      parts.contains('com.whatsapp')) return 'whatsapp';
  if (name == 'telegram' ||
      name == 'telegram video' ||
      parts.contains('org.telegram.messenger') ||
      parts.contains('org.telegram.messenger.web')) return 'telegram';
  if (name == 'instagram' || parts.contains('com.instagram.android'))
    return 'instagram';
  if (name == 'tiktok' ||
      name == 'tik tok' ||
      parts.contains('com.zhiliaoapp.musically') ||
      parts.contains('com.ss.android.ugc.trill')) return 'tiktok';
  if (name == 'snapchat' || parts.contains('com.snapchat.android'))
    return 'snapchat';
  if (name == 'snaptube' ||
      name == 'snaptube video' ||
      parts.contains('com.snaptube.premium')) return 'snaptube';
  return null;
}
