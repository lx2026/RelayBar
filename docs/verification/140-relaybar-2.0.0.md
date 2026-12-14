# Task 140 — RelayBar 2.0.0 for Mac

## Source and archive

The Mac release comes from [fb7086d5](https://github.com/lx2026/RelayBar/commit/fb7086d5e25525da9cc1fd17652c3218a79ebfc5). The test and release trees matched `48d05cb5f5fea253a7c3049646b50c436c26386e`. The branch started in sync with its upstream, three commits ahead of the publishing branch. The working copy’s mobile changes and pending shared VNC changes stayed outside this release.

Apple accepted notarization `de7d6934-0b06-45bf-aed4-d5990a676097`. The stapled ZIP is 12,024,173 bytes. SHA-256 is `7d26ba5359c63191888e0546c72ccd7d4b059f26dd19ce612197d41f2ae66d2f`. The clean extraction passed identity, marketing version, internal version, macOS 14 minimum, strict Developer ID, timestamp, hardened runtime, empty entitlements, ticket, Gatekeeper, nested signing, bundled notices and renderer resource checks. The arm64 and x86_64 UUIDs matched their dSYM slices.

## Privacy

Gitleaks found no credentials in the release diff, commit, notes, extracted app or executable strings. The three source-tree findings were one in-memory signing-key type declaration and two WebSocket example nonces. A separate check found no matching configured hostnames, local account or home path in the source or extracted application. Compiler intermediates, debug symbols, local settings, test screenshots and logs stayed outside the archive.

## Development Mac

The complete suite on the development MacBook passed 22 script cases, 249 Swift Testing cases and 11 WebKit checks. XCTest reported 1,370 cases with 62 skipped and zero failures. All 36 parity fixtures passed. The owner had completed feature testing.

The previous private installation was backed up under `.build/app-backups/` and quit normally. The extracted app passed verification again in Applications. It launched in the background, its executable matched the archive and its saved profiles retained their checksum. All 27 focused tests passed with the installed app supplied, including Settings, copied diagnostics, product naming and Keep Awake. The installed reader passed all eight broker steps against isolated loopback OpenSSH, including byte comparisons, deletion and confirmed removal. The test daemon, temporary keys and alias were removed.

## Updates

The existing feed matched the repository and all four prior enclosures verified. A signed loopback feed upgraded an isolated official 1.6.0 app to 2.0.0 using Sparkle. Its executable matched the notarized release. Gatekeeper and strict signature verification passed.

## Installed interface

The owner chose to skip the on-screen check for this release. The development Mac was locked. The first check exited 3 before running any rows. No interface result is claimed.

```text
refused: the screen is locked; a run needs an unlocked screen and an awake display
```

## Public release

The annotated [v2.0.0 tag](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0) points to the verified Mac source. GitHub lists one stable ZIP. An anonymous download matched byte for byte and passed the same clean extraction checks.

Feed commit `22c001a1` retained all four earlier updates and set the new minimum to macOS 14. All five signed enclosures verified. The production HTTPS feed upgraded a separate official 1.6.0 copy on the development Mac using the Sparkle command-line updater. The result matched the release executable and passed strict signature, ticket and Gatekeeper checks.

Website commit `e6dcc718` and tap commit [90a73ed](https://github.com/lx2026/homebrew-tap/commit/90a73ed) followed the successful upgrade. Live checks compared both website downloads, the README, feed, cask, latest release and fresh public archive against the version and checksum above.

## Homebrew

Homebrew style, strict online audit and livecheck passed. This Homebrew version disables its former signing flag. The installed cask passed separate strict signature, stapled ticket, Gatekeeper and executable comparisons. Both the upgrade from a stopped 1.6.0 copy and the clean install and uninstall passed. The stopped app stayed stopped. The saved profile checksum and Application Support inventory were unchanged.

Automatic relaunch after a running-app upgrade is unproven. On the locked desktop, the isolated downloaded 1.6.0 process never finished launching. Homebrew reported it could not quit that process and installed the correct 2.0.0 files. Only the stalled test launch was cancelled. The isolated cask was uninstalled and the Applications copy was confirmed running with the expected executable. Quit RelayBar before upgrading and reopen it afterwards.
