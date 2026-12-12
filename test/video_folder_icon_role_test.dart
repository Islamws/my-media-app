import '../lib/video_folder_icon_role.dart';

void main() {
  const cases = <String, String?>{
    '/storage/emulated/0/DCIM/Camera': 'camera',
    '/storage/emulated/0/DCIM': 'camera',
    '/storage/emulated/0/Download': 'downloads',
    '/storage/emulated/0/Downloads/Custom show': null,
    '/storage/emulated/0/Movies': 'movies',
    '/storage/emulated/0/Movies/Episode archive': null,
    '/storage/emulated/0/Video': 'video',
    '/storage/emulated/0/VideoEditor': null,
    '/storage/emulated/0/Music': 'music',
    '/storage/emulated/0/Pictures/Screenshots': 'photos',
    '/storage/emulated/0/Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Video':
        'whatsapp',
    '/storage/emulated/0/Android/media/com.whatsapp.w4b/Business videos':
        'whatsapp-business',
    '/storage/emulated/0/Telegram/Telegram Video': 'telegram',
    '/storage/emulated/0/TikTok': 'tiktok',
    '/storage/emulated/0/Instagram': 'instagram',
    '/storage/emulated/0/Snapchat': 'snapchat',
    '/storage/emulated/0/SnapTube Video': 'snaptube',
    '/storage/emulated/0/WhatsApp exports backup': null,
  };
  for (final entry in cases.entries) {
    final role = videoFolderIconRole(entry.key);
    if (role != entry.value) {
      throw StateError('${entry.key}: expected ${entry.value}, got $role');
    }
  }
  print('${cases.length} folder icon cases passed');
}
