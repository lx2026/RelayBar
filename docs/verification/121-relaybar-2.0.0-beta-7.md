# RelayBar 2.0.0 Beta 7

Published on 2026-12-10 from `071d41901de86046da082c490f514b5b670e3b8b`; the annotated tag `v2.0.0-beta.7` resolves to that commit. It is the first beta that is one app, with the reader inside RelayBar.

| Public prerelease | Requirements | Archive bytes | SHA-256 |
| --- | --- | ---: | --- |
| [RelayBar 2.0.0 (48)](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.7) | Apple silicon or Intel, macOS 14+ | 11,714,004 | `4802cd28c0a1684d78ad3e5ee70b931761457733dd3442f46def011d3c1997f7` |

At the release commit all four packages' tests passed with warnings as errors (the shared package, RelayBar, the mobile app and the transport package), parity reported 36 of 36 cases with zero rows to fix, and the Mac release build and the mobile simulator build succeeded.

Apple accepted notarization submission `14fcffdc-35f8-4872-8d82-09f2bf84c970`. The stapled ZIP was extracted and checked for the Developer ID team, a strict deep signature with the hardened runtime and no entitlements, the stapled ticket, Gatekeeper acceptance, both architectures, the bundled notices, and executable UUIDs equal to the dSYM's. Its executable is byte for byte the one installed in Applications, where `--check-remote-files` passed all eight steps against a live host.

The installed interface check exited 1: of 190 rows 171 passed, 5 failed and 14 were skipped as unproven (the status-item popover, rows that need a host, a refused link, a file with no preview). The failures are two problems known before this beta's work, and the release notes list both: typing straight after ⌘F in the full-screen viewer keeps only the first letter (four rows), and opening RelayBar again took 5.0 s to report its window active (one row). The owner approved publication with them listed. The check's pictures do not show a PDF page's ink; its row counted two pages and two finds. After publication the owner opened a PDF in the installed build 48 and confirmed that its pages draw.

The public asset was downloaded without credentials and matched the verified ZIP byte for byte, then passed the same extraction checks. GitHub lists it as a prerelease and still names RelayBar 1.6.0 as the latest stable release. The update feed and the Homebrew cask were not changed. The mobile app was not installed on a device for this beta.
