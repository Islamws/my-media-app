/// The app's words, in English and Arabic.
///
/// Most screens still carry their English text inline; this catalog is the
/// foundation the rest migrates to, starting with the bottom bar. It is pure
/// Dart on purpose: resolving a language and looking a word up needs no
/// widget tree, so it can be tested on its own and used from anywhere.
///
/// Adding a word: add the key to BOTH maps below. A test keeps the two maps
/// in step, and a missing Arabic word falls back to English rather than
/// showing the user a raw key.
class AppStrings {
  /// 'en' or 'ar'. Anything else resolves to English in [resolve].
  final String languageCode;

  const AppStrings(this.languageCode);

  /// The words for a device language: Arabic devices get Arabic, every
  /// other device gets English. Accepts a bare code ('ar'), a full locale
  /// tag ('ar-EG', 'ar_EG') or nothing at all.
  static AppStrings resolve(String? deviceLanguage) {
    final code = (deviceLanguage ?? '')
        .trim()
        .toLowerCase()
        .split(RegExp(r'[-_]'))
        .first;
    return AppStrings(code == 'ar' ? 'ar' : 'en');
  }

  bool get isArabic => languageCode == 'ar';

  /// The word for [key] in this language, in English if Arabic has no word
  /// for it yet, and the key itself if neither map knows it (a bug a test
  /// or a glance at the screen will catch, never a crash).
  String t(String key) =>
      (_catalog[languageCode] ?? _english)[key] ?? _english[key] ?? key;

  /// The bottom-bar label for a tab id ('music', 'video', ...), or null for
  /// an id this catalog does not know, so the caller keeps its own label.
  String? tabLabel(String tabId) {
    final key = 'tab.$tabId';
    if (!_english.containsKey(key)) return null;
    return t(key);
  }

  /// Every key the catalog knows, for the parity test and for tooling that
  /// lists what still needs translating.
  static Set<String> get keys => _english.keys.toSet();

  /// The keys translated into [languageCode] ('en' or 'ar'); empty for a
  /// language the catalog does not carry.
  static Set<String> keysFor(String languageCode) =>
      _catalog[languageCode]?.keys.toSet() ?? const {};

  static const _catalog = {'en': _english, 'ar': _arabic};

  static const _english = {
    // Bottom bar
    'tab.music': 'Music',
    'tab.video': 'Video',
    'tab.photos': 'Photos',
    'tab.files': 'Files',
    'tab.yt': 'YT Music',
    'tab.profile': 'Profile',
    // Screens and places
    'fileManager': 'File Manager',
    'storage': 'Storage',
    'settings': 'Settings',
    'appearance': 'Appearance',
    'favourites': 'Favourites',
    'recent': 'Recent',
    'downloads': 'Downloads',
    'recycleBin': 'Recycle Bin',
    'privateVault': 'Private Vault',
    'documents': 'Documents',
    'converter': 'Converter',
    'playlists': 'Playlists',
    'albums': 'Albums',
    'artists': 'Artists',
    'folders': 'Folders',
    'podcasts': 'Podcasts',
    'radio': 'Radio',
    'lyrics': 'Lyrics',
    'equalizer': 'Equalizer',
    // Common actions
    'search': 'Search',
    'download': 'Download',
    'delete': 'Delete',
    'cancel': 'Cancel',
    'save': 'Save',
    'share': 'Share',
    'open': 'Open',
    'rename': 'Rename',
    'copy': 'Copy',
    'move': 'Move',
    'select': 'Select',
    'selectAll': 'Select all',
    'done': 'Done',
    'back': 'Back',
    'close': 'Close',
    'retry': 'Retry',
    'refresh': 'Refresh',
    'sort': 'Sort',
    'play': 'Play',
    'pause': 'Pause',
    'next': 'Next',
    'previous': 'Previous',
    'restore': 'Restore',
    'emptyTrash': 'Empty Recycle Bin',
    'reportProblem': 'Report a problem',
    'checkForUpdates': 'Check for updates',
    'about': 'About',
    // States
    'loading': 'Loading…',
    'nothingHere': 'Nothing here yet',
    'noResults': 'No results',
    'freeSpace': 'Free',
        'internalStorage': 'Internal storage',
    // YouTube Music redesign
    'yt.greetingMorning': 'Good morning',
    'yt.greetingAfternoon': 'Good afternoon',
    'yt.greetingEvening': 'Good evening',
    'yt.subtitle': 'What do you feel like hearing?',
    'yt.moodArabic': 'Arabic hits',
    'yt.moodMahraganat': 'Mahraganat',
    'yt.moodChill': 'Chill',
    'yt.moodWorkout': 'Workout',
    'yt.moodFocus': 'Focus',
    'yt.moodParty': 'Party',
    'yt.moodOldies': 'Oldies',
    'yt.moodSleep': 'Sleep',
    'yt.home': 'Home',
    'yt.explore': 'Explore',
    'yt.newReleases': 'New releases',
    'yt.charts': 'Charts',
    'yt.library': 'Library',
    'yt.loading': 'Tuning your music…',
    'yt.moods': 'Moods',
    'yt.search': 'Search',
    'yt.account': 'Account / sign in',
    'yt.openApp': 'Open YT Music app',
    'yt.hubLibrary': 'Library',
    'yt.hubRadio': 'Radio',
    'yt.hubPodcasts': 'Podcasts',
    'yt.hubYouTube': 'YouTube',
  };

  static const _arabic = {
    // Bottom bar
    'tab.music': 'المزيكا',
    'tab.video': 'الفيديو',
    'tab.photos': 'الصور',
    'tab.files': 'الملفات',
    'tab.yt': 'يوتيوب ميوزك',
    'tab.profile': 'حسابي',
    // Screens and places
    'fileManager': 'مدير الملفات',
    'storage': 'التخزين',
    'settings': 'الإعدادات',
    'appearance': 'المظهر',
    'favourites': 'المفضلة',
    'recent': 'الأخيرة',
    'downloads': 'التنزيلات',
    'recycleBin': 'سلة المحذوفات',
    'privateVault': 'الخزنة الخاصة',
    'documents': 'المستندات',
    'converter': 'المحوّل',
    'playlists': 'قوائم التشغيل',
    'albums': 'الألبومات',
    'artists': 'الفنانين',
    'folders': 'الفولدرات',
    'podcasts': 'البودكاست',
    'radio': 'الراديو',
    'lyrics': 'كلمات الأغنية',
    'equalizer': 'الإيكولايزر',
    // Common actions
    'search': 'بحث',
    'download': 'تنزيل',
    'delete': 'حذف',
    'cancel': 'إلغاء',
    'save': 'حفظ',
    'share': 'مشاركة',
    'open': 'فتح',
    'rename': 'إعادة تسمية',
    'copy': 'نسخ',
    'move': 'نقل',
    'select': 'تحديد',
    'selectAll': 'تحديد الكل',
    'done': 'تمام',
    'back': 'رجوع',
    'close': 'إغلاق',
    'retry': 'حاول تاني',
    'refresh': 'تحديث',
    'sort': 'ترتيب',
    'play': 'تشغيل',
    'pause': 'إيقاف مؤقت',
    'next': 'التالي',
    'previous': 'السابق',
    'restore': 'استعادة',
    'emptyTrash': 'إفراغ سلة المحذوفات',
    'reportProblem': 'الإبلاغ عن مشكلة',
    'checkForUpdates': 'التحقق من التحديثات',
    'about': 'حول البرنامج',
    // States
    'loading': 'جارٍ التحميل…',
    'nothingHere': 'مفيش حاجة هنا لسه',
    'noResults': 'مفيش نتائج',
    'freeSpace': 'متاح',
        'internalStorage': 'التخزين الداخلي',
    // YouTube Music redesign
    'yt.greetingMorning': 'صباح الخير',
    'yt.greetingAfternoon': 'نهارك سعيد',
    'yt.greetingEvening': 'مساء الخير',
    'yt.subtitle': 'نفسك تسمع إيه النهاردة؟',
    'yt.moodArabic': 'أغاني عربية',
    'yt.moodMahraganat': 'مهرجانات',
    'yt.moodChill': 'روقان',
    'yt.moodWorkout': 'تمرين',
    'yt.moodFocus': 'تركيز',
    'yt.moodParty': 'حفلة',
    'yt.moodOldies': 'طرب قديم',
    'yt.moodSleep': 'نوم',
    'yt.home': 'الرئيسية',
    'yt.explore': 'اكتشف',
    'yt.newReleases': 'جديد',
    'yt.charts': 'الأكثر استماعًا',
    'yt.library': 'مكتبتي',
    'yt.loading': 'بنظبط لك المزيكا…',
    'yt.moods': 'المزاج',
    'yt.search': 'بحث',
    'yt.account': 'الحساب / تسجيل الدخول',
    'yt.openApp': 'فتح تطبيق يوتيوب ميوزك',
    'yt.hubLibrary': 'المكتبة',
    'yt.hubRadio': 'راديو',
    'yt.hubPodcasts': 'بودكاست',
    'yt.hubYouTube': 'يوتيوب',
  };
}
