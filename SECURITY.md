# Security policy

## Reporting a problem

If you find a security problem in Mediora — a way for another app or a
malicious file to reach the private vault, read files it should not, or
trick the updater into installing something it should not — please report
it privately first:

- Email: islamwsayed@gmail.com, with "Mediora security" in the subject, or
- WhatsApp: [01124433553](https://wa.me/201124433553)

Please include the app build number (shown in About), your Android
version, and the steps that reproduce it. You will get a reply as soon as
the report is read; a fix ships in a numbered build from GitHub Releases,
and the in-app updater only installs builds signed with the same key as
the copy on your phone.

Please do not open a public issue for an unpatched security problem.

## What Mediora promises, and what it does not

- No account, no ads, no analytics. Local media never leaves the phone.
- Network use is limited to features that need it (YouTube Music, radio,
  podcast feeds, lyrics lookups) and checking GitHub Releases for updates.
- Updates are verified before installation: package name, strictly newer
  version, and an identical signing certificate. A build that fails any
  check is deleted, not installed.
- The private vault is app-private storage behind a fingerprint/PIN check.
  It protects against casual snooping on an unlocked phone. It is **not**
  encryption and does not claim to resist forensic extraction.
- The recycle bin keeps deleted files for 30 days so mistakes can be
  undone; empty it manually for immediate removal.
- As a file manager, Mediora holds broad storage permission. Only install
  builds from this repository's releases.

## Supported versions

Only the latest numbered build is supported. If you are reporting a
problem on an older build, please update first and check whether it is
still there.
