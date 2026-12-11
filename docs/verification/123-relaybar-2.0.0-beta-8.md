# RelayBar 2.0.0 Beta 8

Published on 2026-12-10 from `e25e6582ab5adaf68cb05ff40a61a2718dbe9dbb`; the annotated tag `v2.0.0-beta.8` resolves to that commit. It replaces Beta 7 because Beta 7's build could abort on macOS 14 and 15.

| Public prerelease | Requirements | Archive bytes | SHA-256 |
| --- | --- | ---: | --- |
| [RelayBar 2.0.0 (51)](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.8) | Apple silicon or Intel, macOS 14+ | 11,718,357 | `60f8c8703c05be06b6a68e2b2a39e2cdd75d65dbc266b1141c53d53f747edf5f` |

The release commit raises the build number on the merge of pull request 41. On that merge's last commit the build machine, which runs macOS 15 with Swift 6.2, passed all four packages' tests and built the Mac app without signing, and the same tests passed on the release machine with warnings as errors; parity reported 36 of 36 cases with zero rows to fix. The app's own code is that of build 50, which was installed and checked earlier the same day.

Apple accepted notarization submission `913f88e4-24ed-4aad-a85f-708c7e1b4372`. The stapled ZIP was extracted and checked for the Developer ID team, a strict deep signature with the hardened runtime and no entitlements, the stapled ticket, Gatekeeper acceptance, both architectures, version 2.0.0 (51) and executable UUIDs equal to the dSYM's. Its executable is byte for byte the one installed in Applications, where `--check-remote-files` passed all eight steps against a live host.

The installed interface check, started by its idle rule, exited 0: of 190 rows 176 passed, none failed and 14 were skipped as unproven (the status-item popover, rows that need a host, a refused link, a file with no preview). Its rows for ⌘F in the full-screen viewer and typing at once passed; that typing has not yet been done by a person. The abort on macOS 14 and 15 was seen in a test process on the build machine and never in the app; no Mac running macOS 14 or 15 was used to try the app itself.

The public asset was downloaded without credentials and matched the verified ZIP byte for byte, then passed the signature, ticket and Gatekeeper checks again. GitHub lists it as a prerelease and still names RelayBar 1.6.0 as the latest stable release. The update feed and the Homebrew cask were not changed. The mobile app is not part of this beta.
