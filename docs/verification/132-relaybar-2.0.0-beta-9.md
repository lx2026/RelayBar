# RelayBar 2.0.0 Beta 9

## Mac archive

Build 63 comes from `15394d1d43d20caec5a4a799e332d9b3f4645ea0`. The universal app requires macOS 14 or later and runs on Apple silicon and Intel. The manual download contains Keep Awake, the VNC viewer and reader improvements. No mobile app is distributed with this release.

| File | Bytes | SHA-256 |
|---|---:|---|
| RelayBar.zip | 11,973,922 | `0453fcf41a41ed35c064a1e47829b7d472aa62611a89ea6d80f12851e8f03e47` |

Apple accepted submission `0fb6bd71-7ef6-48bc-a6ad-82eafaa4a9c2`. The archive was rebuilt after stapling. A clean extraction passed metadata, architectures, Developer ID, timestamp, hardened runtime, strict deep signature, ticket and Gatekeeper checks. The main app has no entitlements. The dSYM identifiers match both executable slices. The renderer contains only the formatter, the selected two themes, Latin Modern font, metrics and licenses. The notices match the source.

## Privacy review

The new verification records use a generic host and omit a local forwarding port. Gitleaks 8.30.1 reported no findings in the release diff, the new commits, the extracted app or the main executable’s printable strings. The complete source scan flagged an in-memory signing-key type declaration and two standard WebSocket sample nonces in existing tests. Review confirmed all three were fixtures. No actual key material was present in those lines.

Local comparisons found no matches for the configured SSH hostnames, account name or home directory in the tagged tree or app. The checks covered the ZIP member names and metadata, release notes and staged paths. The release environment file, test captures, session data and local logs stayed outside the commit and archive. The release commit and tag use a GitHub no-reply address. The scan covers the source and release artifacts reviewed here. It cannot rule out every possible secret or cover all historical revisions.

## Tests and installation

- The full test script passed with two compiler jobs. It ran 22 script tests, 249 Swift Testing cases and 1,367 XCTest cases across transport, shared packages, Mac, reader and mobile. XCTest reported 62 skips, including optional captures, performance and live-host cases. All 11 WebKit fixture checks passed.
- All 30 focused Mac checks passed with the installed app supplied, including the built bundle’s naming test skipped by the default run. Parity covered 36 of 36 fixtures with no open rows. The source diff passed the whitespace check.
- Build 62 was backed up and quit normally. The new app launched in Applications. Its executable matches the archive and the saved profiles retained their checksum. Quitting stopped one idle tunnel. All eight broker checks passed on a live test host, including verified byte equality, deletion and confirmation of removal.
- Both architectures’ file-backed executable sections and the resource directory matched build 62. Its [brightness experiments](131-keep-awake.md) cover the Mac, iOS and visionOS. The beta has no automatic brightness control.

## Public download

Published on 2026-12-12 as [RelayBar 2.0.0 Beta 9](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.9). The annotated tag `v2.0.0-beta.9` resolves to the source commit above. GitHub lists one asset. An anonymous download matched the final ZIP byte for byte. The public copy passed the same clean extraction checks and its executable matched the installed app. GitHub still reports 1.6.0 as the latest stable release. Sparkle and Homebrew were left unchanged.

## Installed interface

Build 63’s installed interface check is pending. It requires five minutes without keyboard or pointer input on an unlocked, awake Mac. Build 62 passed 181 rows with 14 unproven in each of its two runs. Those results apply to build 62 only. See [the earlier report](131-keep-awake.md) for the individual rows.
