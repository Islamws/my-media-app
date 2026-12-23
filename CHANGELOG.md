# Changelog

All notable changes to Mediora are recorded here. The app is distributed
as numbered builds from GitHub Releases; this file groups changes by the
release they first shipped in, newest first.

## Unreleased

### Added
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
