# Changelog

All notable changes to Mediora are recorded here. The app is distributed
as numbered builds from GitHub Releases; this file groups changes by the
release they first shipped in, newest first.

## Unreleased

### Fixed

- Video player night mode did nothing: it used a filter the app's mpv is
  not built with. It is now made of equalizer bands (lower booms, clearer
  voices), the one audio filter the build has.

### Added

- Music, two more ideas from VLC Redesigned (written anew), both off at
  first, in Now playing › Player style:
  - Waveform seek bar: the bar is drawn as the song's loud and quiet parts.
  - Moving bars: bars that move with the music above the seek bar, bass on
    the left and treble on the right.
  The song is read once by the phone's own decoder and kept, so the next
  time it opens at once; no microphone permission. Streams keep the plain
  bar.
- Video player, six ideas from VLC Redesigned (written anew):
  - Repeat a part: ⋮ › Repeat a part marks the start, then the end, and
    that stretch plays round until it is stopped. The part shows on the
    seek line.
  - A loaded subtitle file puts a small mark under the seek line for every
    line, and dragging along it shows what is said there.
  - The subtitle line can be dragged up or down while the controls are up,
    and its size, place and colours are kept for the next video.
  - Start new videos in the subtitle language picked most (off at first,
    in the subtitle sheet): after three picks of one language.
  - Audio: a delay slider for sound that runs ahead of or behind the
    picture, a boost up to 200% (back to 100% next time), and night mode,
    which brings loud parts down and speech up (off at first).

### Fixed
- Video player: the seek line works again in the Capsules, Calm, Cinema and
  Side looks. It had shrunk to a dot that did not move; only Classic worked.

### Changed
- Settings: Report button moves from Files to Data & help.
- Settings: Bin, Favorites and Private were listed twice, under Photos and
  under Files, and opened the same places. They are now once each, under
  General. The two Show switches, which do different things, are now named
  Hidden albums and Hidden files.
- No more three-dot menus in the top bars: Photos shows Search, Collage
  and Settings as buttons, Video shows Search and Settings (and Folder
  inside a folder), Music shows Search and Settings, and Files adds a
  Settings button beside its own Search (the second Search is gone).
  Similar photos moved to Settings → Photos.
- Files: the three dots on a file or folder row open its menu beside the
  dots (under them near the top of the screen, above them near the
  bottom) instead of in the middle. A hold still brings up the centred
  card.
- Files and Video menus trimmed to Search and Settings. Settings → Files
  gains Test drive speed, Mediora Send, Sort, Bin, Show (hidden files),
  Favorites, Analyzer and Private; opened from Files, a "This folder"
  group adds New and View for the open folder. Settings → Video gains
  Play from a link and Editor.
- Photos menu trimmed to Search, Collage, Similar photos and Settings.
  Sort (album order), Bin, Show (hidden albums), Favorites and Private
  moved to Settings → Photos; Report left the menu (it is in the top bar
  and in Settings). One Rescan in Settings → General now looks for new
  songs, photos and videos at once, in place of one per part.
- Settings now holds the Photos, Video and Files settings too, with a
  General group (Appearance, Language) at the top and Data & help
  (Backup, Restore, About) at the end. Photos drops Appearance, View,
  Rescan, Backup, Restore and About from its menu; Video drops
  Appearance, View and Rescan; Files drops Appearance, Files look, the
  Report button switch, Language, Backup, Restore and About. Each menu
  gets a Settings line instead. The Files "View" stays in its menu,
  since grid or list is chosen per folder.
- Settings: a new Settings screen, laid out like Prism's (a search
  field, then rounded groups with a coloured sign, what is inside and an
  arrow). The Music menu now holds only Search and Settings; Tabs,
  Appearance, View and Rescan moved into Settings → Music, and the
  equalizer moved to a button in Now playing.

### Added
- Mediora Send: the Wi-Fi transfer screen is now a radar, in the spirit of
  Prism's phone app. This phone sits in the middle, the phones and
  computers on the same Wi-Fi appear around it, each in its own colour;
  a line of light runs to the one being sent to and a ring around it
  fills as the files go. It speaks the open LocalSend protocol (v2), so
  it sends to and receives from other Medioras, LocalSend and Prism.
  Every incoming transfer is asked first; files land in
  Download/All in One with a free name, never overwriting. The computer
  without an app still opens the address and code in its browser, as
  before. "Send nearby" in a file's menu and in the selection bar.

### Fixed
- Flash-drive copies bursting then freezing (764 MB "moved" in under a
  second, then stuck at 52% and 0 B/s): the writer raced into page cache
  at RAM speed and the kernel then throttled it while the slow drive
  drained hundreds of megabytes of dirty pages. Writes to a drive are
  now paced: every 32 MB pending write-out is checked, and only if the
  kernel is holding over 96 MB and not draining does one sync flush it,
  so progress and speed follow the drive steadily and total time is the
  drive's own speed.
- Flash-drive copies crawling (171 KB/s, hours left for a 2 GB file): the
  direct-to-drive path created files as "application/octet-stream", so
  Android renamed them with a ".bin" suffix, the name check failed, and
  every copy silently fell back to the slow layer. It now creates with the
  file's real type and puts a provider-renamed name back. The progress
  count also subtracted the phone's whole pending write-out, pinning the
  speed near zero mid-copy; that is capped now. Copies from screens
  without a progress window (photos, videos, songs) use Android's copier
  instead of Dart's, which stalls on a drive, and a file over 4 GB on a
  FAT32 drive now says why it failed.
- YouTube Music ads and background/screen-off playback, which YouTube's
  stricter serving had broken: an ad guard now strips ad placements from
  player responses (and skips/mutes any ad that still appears), a pause
  the site forces when the app is left or the screen locks is resumed
  instead of tearing down the background service, the black-screen
  recovery no longer rebuilds the app while a song is playing, and the
  keep-alive service survives song changes with the screen off.

### Changed
- YouTube Music now uses the full height: the music hub tab row
  (Library/Radio/Podcasts/YouTube) and the site's own top bar (logo,
  "open app" button, search, avatar) no longer stay fixed on screen.
  Everything they offered lives in the floating "Moods" pill panel —
  hub section switching, opening the real app, search, and account /
  sign-in (the last two briefly bring the site's bar back, then it
  hides itself again).

### Fixed
- Intermittent black screen on opening the app: a visible loading screen
  is now drawn immediately while the bounded start-up steps run behind it
  (with a watchdog that shows the app regardless), tabs are built on first
  visit instead of all on the first frame, MediaKit start-up failure can
  no longer stop the app drawing, and returning to a surface that draws
  nothing rebuilds the app tree instead of staying black until force-close.

### Added
- Four new Now Playing designs, switchable anytime from the style icon in
  Now Playing and saved across restarts: Liquid Glass (violet gradient,
  frosted control bar), Halo (black, circular artwork in a glowing
  waveform ring), Editorial (warm paper, hero title typography), and
  Aurora (immersive gradient with the live synced lyric line). The
  original look remains as Classic. Liquid Glass is the default.
- Redesigned YouTube Music section: the site now fills the screen, with
  Mediora's greeting, mood chips (Arabic hits, mahraganat, chill,
  workout, focus, party, oldies, sleep), section shortcuts and refresh
  behind a small floating glass "Moods" pill that expands on tap and
  collapses when a chip is chosen or you tap outside, a glass stylesheet
  restyling the site inside the WebView (rounded artwork, frosted nav and
  player bars), a branded loading screen instead of a blank page, and a
  floating mini-player with play/pause and next. Labels follow the
  English/Arabic string catalog.
- Arabic bottom-bar labels on Arabic phones, backed by a new
  English/Arabic string catalog (`lib/app_strings.dart`) that the rest of
  the interface will migrate to screen by screen. Layout direction is
  unchanged for now.
- Duplicate-finder core (`lib/duplicate_finder.dart`): groups copies by
  size and optional content hash and reports reclaimable space. It does
  not delete anything; the storage-analyzer screen that presents it is
  still to come.
- `analysis_options.yaml` with conservative built-in analyzer/linter rules
  (no new dependency), Dependabot configuration, and this changelog plus
  `SECURITY.md` and `CONTRIBUTING.md`.
- CI: one build per branch at a time (main is never cancelled mid-publish),
  a job timeout, and test steps for the two new test files.

### Changed
- README now describes the whole app — podcasts, radio, lyrics, equalizer,
  video editor, documents and XLSX editing, converter, storage analyzer,
  private vault, backup, home widget — with an honest privacy section,
  build-from-source instructions, the Bab integration, and a roadmap.
- `.gitignore` now covers signing material, the generated `android/`
  project, and built packages.

### Fixed
- Nothing user-facing; this is a foundations release.
